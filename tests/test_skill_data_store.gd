extends SceneTree
## Uses the real native validator, catalog builder, solver and filesystem.
const Store = preload("res://scripts/skill_data_store.gd")
const RaceData = preload("res://scripts/race_data.gd")
const RaceEngine = preload("res://scripts/race_engine.gd")
var checks: int = 0
var failures: int = 0

func _initialize() -> void:
	call_deferred("_run")

func _expect(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _pack(region: String) -> Dictionary:
	var baseline: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/skill-update-baseline_%s.json" % region))
	var pack: Dictionary = {"schema_version": 1, "region": region, "source_revision": baseline.revision, "engine_revision": baseline.engine_revision}
	for key in ["skills", "names", "meta", "outfits", "unavailable"]: pack[key] = baseline[key].duplicate(true)
	return pack

func _run() -> void:
	var directory: String = "user://skill-store-tests-%d" % Time.get_ticks_usec()
	Store.initialize(directory)
	for region in ["global", "jp"]:
		var result: Dictionary = Store.validate(_pack(region), region)
		_expect(bool(result.get("ok", false)), "%s bundled tables must pass native pack validation: %s" % [region, result.get("error", "")])
		if not bool(result.get("ok", false)): continue
		_expect(result.catalog.skills.size() == RaceData.skill_catalog(region).size(), "Pack and bundled catalog must cover the same skill IDs")
	var pack: Dictionary = _pack("global")
	pack.source_revision = "b".repeat(40)
	pack.skills["299999"] = pack.skills["200012"].duplicate(true)
	pack.skills["299999"].alternatives[0].condition = "always==1"
	pack.skills["299999"].alternatives[0].effects[0].modifier = 4000000
	pack.names["299999"] = ["Update test", "Update test"]
	pack.meta["299999"] = pack.meta["200012"].duplicate(true)
	pack.meta["299999"].groupId = "299999"
	var installed: Dictionary = Store.install(pack, "global")
	_expect(bool(installed.get("ok", false)), "A compatible data-only update must install: " + str(installed.get("error", "")))
	if not bool(installed.get("ok", false)):
		_finish()
		return
	RaceData.invalidate("global")
	_expect(RaceData.skill_by_id("299999").get("name") == "Update test", "The picker must use the exact installed skill data")
	_expect("+400" in str(RaceData.skill_by_id("299999").get("description", "")), "The picker must show the installed effect value")
	var captured: Dictionary = Store.pack_for("global")
	var roster: Array = RaceData.default_roster()
	roster[0].skills = ["299999"]
	var course: Dictionary = RaceData.courses()[0].duplicate(true)
	course.region = "global"
	var first = RaceEngine.new()
	first.skill_data_override = captured
	first.setup(roster, course, "Good", 42)
	_expect(first.error.is_empty(), "The native solver must accept the same newly installed ID: " + first.error)
	_expect(first.metadata.get("data_revision") == pack.source_revision, "Results must identify their data revision")
	first.step(3600.0)
	var first_results: Array = first.get_results()
	var changed: Dictionary = pack.duplicate(true)
	changed.source_revision = "c".repeat(40)
	changed.skills["299999"].alternatives[0].effects[0].modifier = 8000000
	_expect(bool(Store.install(changed, "global").get("ok", false)), "A later compatible update must install atomically")
	var replay = RaceEngine.new()
	replay.skill_data_override = captured
	replay.setup(roster, course, "Good", 42)
	replay.step(3600.0)
	_expect(replay.error.is_empty() and replay.get_results() == first_results, "A saved replay must retain its exact original definitions after an update")
	var fresh = RaceEngine.new()
	fresh.setup(roster, course, "Good", 42)
	fresh.step(3600.0)
	_expect(fresh.error.is_empty() and fresh.get_results() != first_results, "A new comparison must use the changed effect instead of stale bundled data")
	var bad: Dictionary = changed.duplicate(true)
	bad["code"] = "throw new Error('never execute downloaded code');"
	_expect(not bool(Store.install(bad, "global").get("ok", false)), "Executable or unknown fields must be rejected")
	_expect(Store.pack_for("global").source_revision == changed.source_revision, "Rejected updates must preserve active definitions")
	Store.initialize(directory)
	_expect(Store.pack_for("global").source_revision == changed.source_revision, "Validated updates must work offline after restart")
	var cache: String = directory.path_join("global.json")
	var old_backup: String = cache + ".previous"
	if FileAccess.file_exists(old_backup): DirAccess.remove_absolute(old_backup)
	_expect(DirAccess.rename_absolute(cache, old_backup) == OK, "Test must stage an interrupted cache replacement")
	Store.initialize(directory)
	_expect(Store.pack_for("global").source_revision == changed.source_revision, "An interrupted replacement must recover its last complete cache")
	var broken = FileAccess.open(cache, FileAccess.WRITE)
	broken.store_string('{"schema_version":1,"payload":"{}","sha256":"wrong"}')
	broken.close()
	Store.initialize(directory)
	_expect(Store.pack_for("global").is_empty() and not Store.error_for("global").is_empty(), "Corrupt data must fall back to bundled definitions with a visible error")
	RaceData.invalidate("global")
	_expect(RaceData.skill_by_id("299999").is_empty(), "Fallback must clear dynamic lookup entries")
	_expect(bool(Store.use_bundled("global").get("ok", false)), "Explicit rollback must clean only the feature's cache")
	_expect(not FileAccess.file_exists(cache) and not FileAccess.file_exists(old_backup), "Rollback must not resurrect an old update after restart")
	_finish()

func _finish() -> void:
	print("%s: %d skill data store checks" % ["PASS" if failures == 0 else "FAIL", checks])
	quit(0 if failures == 0 else 1)
