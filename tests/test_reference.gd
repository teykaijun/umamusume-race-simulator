extends SceneTree
## V8 golden outputs versus native QuickJS, plus Godot trace playback integration.

const RaceEngine = preload("res://scripts/race_engine.gd")
var checks: int = 0
var failures: int = 0
var largest_error: float = 0.0


func _initialize() -> void:
	if not ClassDB.class_exists("UmaJsRuntime"):
		_expect(false, "Native reference runtime is required for parity validation")
		_finish()
		return
	var fixture_path: String = "res://tests/reference_golden.json"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--reference-fixture="):
			fixture_path = argument.trim_prefix("--reference-fixture=")
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(fixture_path))
	for item in fixture.cases:
		var request: Dictionary = item.request
		var engine: RefCounted = RaceEngine.new()
		var actual: Dictionary = engine._call_reference("run_once", request)
		_expect(engine.error.is_empty(), "%s: %s" % [item.name, engine.error])
		if actual.is_empty():
			continue
		_expect(actual.metadata.patches.has("opponent-base-wisdom-v1") and actual.metadata.patches.has("rushed-interval-timestep-v1"), "Native output identifies reviewed shared mechanics corrections")
		if request.course.region == "global":
			_expect(actual.metadata.patches.has("global-activation-flags-v1"), "Global native output identifies activation-data correction")
		_compare(item.once, actual, str(item.name))
		if item.has("batch"):
			var batch: Dictionary = engine._call_reference("run_batch", request)
			_expect(engine.error.is_empty(), engine.error)
			_compare(item.batch, batch, str(item.name) + "/batch")
		_test_playback(request, item.once)
		if str(item.name).ends_with("-skills"):
			_test_recovery_flash(request)
	_test_errors(fixture.cases[0].request)
	_test_finish_order()
	_finish()


func _test_playback(request: Dictionary, expected: Dictionary) -> void:
	var engine: RefCounted = RaceEngine.new()
	engine.preview(request.roster, request.course, request.condition, int(request.seed))
	_expect(engine._trace.is_empty() and engine.runners.size() == 2, "Preview does no native work")
	_expect(engine.runners[0].stats.speed == request.roster[0].speed, "Preview preserves raw build stats")
	engine.setup(request.roster, request.course, request.condition, int(request.seed))
	_expect(engine.error.is_empty(), engine.error)
	_expect(engine.get_results().is_empty(), "Results stay hidden until playback finishes")
	engine.step(0.0)
	engine.step(-5.0)
	_expect(engine.elapsed == 0.0, "Invalid playback time is ignored")
	engine.step(30.0)
	_expect(engine.runners.all(func(r: Dictionary) -> bool: return r.distance > 0.0 and r.energy >= 0.0 and r.energy <= 1.0), "Live position and HP map from actual trace")
	var before: Array = engine.runners.map(func(r: Dictionary) -> float: return float(r.distance))
	engine.step(0.021)
	_expect(engine.runners[0].distance >= before[0], "Playback interpolation advances monotonically")
	engine.step(1000.0)
	_expect(engine.finished and engine.get_results().size() == 2, "Both reference builds finish")
	_compare(expected.results, engine.get_results(), "playback/results")
	_expect(engine.get_order()[0].id == expected.results[0].id, "Visual order agrees with reference margin")
	_expect(engine.events.size() == expected.events.size(), "All actual skill and finish events are published")
	var final_time: float = engine.elapsed
	engine.step(500.0)
	_expect(engine.elapsed == final_time, "Finished playback stays frozen")
	engine.preview(request.roster, request.course, request.condition, int(request.seed))
	_expect(engine.events.is_empty() and engine.get_results().is_empty() and engine.metadata.is_empty(), "Editing resets stale metadata and events")


func _test_errors(request: Dictionary) -> void:
	var engine: RefCounted = RaceEngine.new()
	var bad: Dictionary = request.duplicate(true)
	bad.roster[0].skills = ["invalid-skill"]
	engine.setup(bad.roster, bad.course, bad.condition, int(bad.seed))
	_expect(not engine.error.is_empty() and engine._trace.is_empty(), "Unsupported requests never fall back to fabricated physics")
	engine.step(1000.0)
	_expect(not engine.finished and engine.elapsed == 0.0, "Failed simulation cannot advance")
	var rows: Array = engine.run_batch(request.roster, request.course, request.condition, int(request.seed), 8)
	_expect(engine.error.is_empty() and rows.size() == 2 and engine.batch_summary.sample_count == 8, "Batch API returns two rows and real summary")
	_expect(int(rows[0].wins) + int(rows[1].wins) + int(engine.batch_summary.ties) == 8, "Paired wins and ties partition samples")
	var invalid_roster: Array = ["not a build", request.roster[1]]
	engine.setup(invalid_roster, request.course, request.condition, int(request.seed))
	_expect(not engine.error.is_empty() and engine.runners.is_empty(), "Malformed builds fail before preview dictionary access")
	var bad_course: Dictionary = request.course.duplicate(true)
	bad_course.distance += 200
	engine.setup(request.roster, bad_course, request.condition, int(request.seed))
	_expect(not engine.error.is_empty() and engine._trace.is_empty(), "Rendering cannot use a distance inconsistent with reference physics")
	for invalid_stat in [[], {}, null, "1200", 1200.5, INF]:
		var invalid_stats: Array = request.roster.duplicate(true)
		invalid_stats[0].speed = invalid_stat
		engine.setup(invalid_stats, request.course, request.condition, int(request.seed))
		_expect(not engine.error.is_empty() and engine.runners.is_empty(), "Invalid stats report an error before preview conversion or native execution")
	var debuff_builds: Array = request.roster.duplicate(true)
	debuff_builds[0].skills = ["201011", "201012"]
	engine.setup(debuff_builds, request.course, request.condition, int(request.seed))
	_expect(engine.error.contains("mutually exclusive") and engine._trace.is_empty(), "Native validation rejects stacked debuff upgrade variants")
	debuff_builds[0].skills = ["201012", "201082"]
	engine.setup(debuff_builds, request.course, request.condition, int(request.seed))
	_expect(engine.error.is_empty() and not engine._trace.is_empty(), "Native validation preserves distinct debuff families")


func _test_recovery_flash(request: Dictionary) -> void:
	var roster: Array = request.roster.duplicate(true)
	roster[0].skills = ["200352"]
	var engine: RefCounted = RaceEngine.new()
	engine.setup(roster, request.course, request.condition, int(request.seed))
	_expect(engine.error.is_empty(), engine.error)
	var skills: Array = engine._trace.skills[0]
	_expect(skills.size() == 1, "Regression fixture activates exactly one recovery")
	if skills.is_empty():
		return
	var recovery: Dictionary = skills[0]
	_expect(recovery.end == recovery.start, "Recovery has no fabricated ongoing duration")
	engine.step(float(recovery.start) + 0.01)
	_expect(engine.runners[0].active_skill == recovery.name, "Recovery flashes at its real activation")
	engine.step(0.6)
	_expect(engine.runners[0].active_skill.is_empty(), "Recovery display clears promptly instead of lasting its absolute activation time")


func _test_finish_order() -> void:
	var engine: RefCounted = RaceEngine.new()
	# Interpolation can place an unfinished runner at course.distance just before its final reference frame.
	engine.runners = [{"id":0,"index":0,"distance":2400.0,"finish_time":-1.0,"position":1},
		{"id":1,"index":1,"distance":2400.0,"finish_time":120.0,"position":2,"place":1}]
	_expect(engine.get_order()[0].id == 1, "A finished runner ranks above an unfinished runner at the same displayed distance")


func _compare(expected: Variant, actual: Variant, path: String) -> void:
	if expected is Dictionary:
		_expect(actual is Dictionary, path + " dictionary")
		if not actual is Dictionary:
			return
		_expect(expected.size() == actual.size(), path + " key count")
		for key in expected:
			_expect(actual.has(key), path + "/" + str(key) + " present")
			if actual.has(key):
				_compare(expected[key], actual[key], path + "/" + str(key))
	elif expected is Array:
		_expect(actual is Array, path + " array")
		if not actual is Array:
			return
		_expect(expected.size() == actual.size(), path + " length")
		for index in range(mini(expected.size(), actual.size())):
			_compare(expected[index], actual[index], path + "/" + str(index))
	elif expected is float or expected is int:
		var difference: float = absf(float(expected) - float(actual))
		largest_error = maxf(largest_error, difference)
		_expect(difference <= 0.00000001, "%s numerical difference %.12f" % [path, difference])
	else:
		_expect(expected == actual, path + " exact value")


func _expect(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		if failures <= 12:
			push_error(message)


func _finish() -> void:
	print("%s: %d reference/parity checks, largest numerical error %.12f" % ["PASS" if failures == 0 else "FAIL", checks, largest_error])
	quit(0 if failures == 0 else 1)

