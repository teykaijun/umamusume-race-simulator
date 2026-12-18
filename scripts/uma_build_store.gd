extends RefCounted
## A portable Uma has no gate ID or race/course settings.
const RaceData = preload("res://scripts/race_data.gd")
const SetupStore = preload("res://scripts/setup_store.gd")
const ScenarioStore = preload("res://scripts/scenario_store.gd")
const JsonFiles = preload("res://scripts/json_file_store.gd")
const FORMAT: String = "uma-race-studio-build"
const BUILD_KEYS: Array[String] = [
	"name", "speed", "stamina", "power", "guts", "wisdom", "strategy", "mood",
	"surface_aptitude", "distance_aptitude", "strategy_aptitude", "outfit_id", "star_count", "unique_level",
	"skills", "training_wins", "fan_count", "team_id", "popularity", "arc_potential", "legendary_inn", "team_rank_s", "performance_levels",
	"game_rating", "game_rating_region", "game_rating_signature", "model",
]

static func document(runner: Dictionary, region: String, title: String, kind: String = "saved") -> Dictionary:
	var name: String = title.replace("\n", " ").replace("\r", " ").replace("\t", " ").strip_edges().left(64)
	var uma: Dictionary = {}
	for key in BUILD_KEYS:
		if runner.has(key): uma[key] = runner[key]
	return {
		"format": FORMAT, "version": 1, "name": name if not name.is_empty() else str(runner.get("name", "Uma build")),
		"region": region, "uma": uma.duplicate(true), "kind": kind,
		"saved_at_utc": Time.get_datetime_string_from_system(true), "app_version": ScenarioStore.APP_VERSION,
		"data_revision": str(RaceData.metadata(region).get("revision", "")),
	}

static func validate_document(value: Variant) -> Dictionary:
	if not value is Dictionary or not value.get("format") is String or str(value.format) != FORMAT:
		return _failure("Choose an individual Uma build JSON file. Open Scenarios for a complete race setup.")
	var version: Variant = value.get("version")
	if not (version is int or version is float) or float(version) != 1.0:
		return _failure("This Uma build format is not supported by this app version.")
	if not value.get("region") is String or not str(value.region) in RaceData.REGIONS or not value.get("uma") is Dictionary:
		return _failure("The Uma build must contain a supported server profile and runner data.")
	for key in ["name", "saved_at_utc", "app_version", "data_revision", "kind"]:
		if value.has(key) and not value[key] is String: return _failure("The build's %s field must be text." % key)
	var region: String = str(value.region)
	# Reuse the editor's runner validation, including outfit ownership and unknown
	# learned IDs. The second default runner is only a validation adapter.
	var defaults: Array = RaceData.default_roster(region)
	var checked: Dictionary = SetupStore.validate({"version": 3, "region": region, "roster": [value.uma, defaults[1]]}, defaults, RaceData.courses(region))
	if checked.is_empty(): return _failure("The Uma's stats, aptitudes or learned skills could not be read. The current runner has been kept.")
	var clean: Dictionary = value.duplicate(true)
	clean.name = str(clean.get("name", value.uma.get("name", "Uma build"))).replace("\n", " ").replace("\r", " ").replace("\t", " ").strip_edges().left(64)
	if str(clean.name).is_empty(): clean.name = str(checked.roster[0].name)
	clean.uma = {}
	for key in BUILD_KEYS: clean.uma[key] = checked.roster[0][key]
	return {"ok": true, "data": clean, "warnings": checked.migration_warnings, "error": ""}

static func decode(text: String) -> Dictionary:
	return JsonFiles.decode(text, validate_document)

static func read_file(path: String) -> Dictionary:
	return JsonFiles.read_file(path, validate_document)

static func write_file(path: String, data: Dictionary) -> Dictionary:
	return JsonFiles.write_file(path, data, validate_document)

static func suggested_filename(data: Dictionary) -> String:
	return "uma-" + ScenarioStore.suggested_filename({"scenario": data}).trim_prefix("scenario-")

static func save_copy(directory: String, runner: Dictionary, region: String, title: String, kind: String = "saved") -> Dictionary:
	if directory.is_empty(): return _failure("The Uma builds folder is not available.")
	var data: Dictionary = document(runner, region, title, kind)
	var filename: String = suggested_filename(data)
	var path: String = directory.path_join(filename)
	var suffix: int = 2
	while FileAccess.file_exists(path):
		path = directory.path_join(filename.get_basename() + "-%d.json" % suffix)
		suffix += 1
	var saved: Dictionary = write_file(path, data)
	if not bool(saved.ok): return saved
	return {"ok": true, "data": data, "path": path, "error": ""}

static func list_saved(directory: String) -> Dictionary:
	var rows: Array[Dictionary] = []
	if FileAccess.file_exists(directory): return {"ok": false, "rows": rows, "error": "The Uma builds folder could not be opened because a file already uses that name."}
	if not DirAccess.dir_exists_absolute(directory): return {"ok": true, "rows": rows, "error": ""}
	var folder = DirAccess.open(directory)
	if folder == null: return {"ok": false, "rows": rows, "error": "The Uma builds folder could not be opened."}
	for filename in folder.get_files():
		if filename.get_extension().to_lower() != "json": continue
		var path: String = directory.path_join(filename)
		var loaded: Dictionary = read_file(path)
		loaded.path = path
		loaded.modified = FileAccess.get_modified_time(path)
		rows.append(loaded)
	rows.sort_custom(func(a: Dictionary, b: Dictionary):
		return int(a.modified) > int(b.modified) if a.modified != b.modified else str(a.path) > str(b.path)
	)
	return {"ok": true, "rows": rows, "error": ""}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "data": {}, "error": message}
