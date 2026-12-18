extends SceneTree
## Independent V8/QuickJS parity and field trace/playback invariants.
## Fixtures describe this community field model, not proprietary game parity.

const RaceEngine = preload("res://scripts/race_engine.gd")
const EPSILON: float = 0.00000001
var checks: int = 0
var failures: int = 0
var largest_error: float = 0.0


func _initialize() -> void:
	if not ClassDB.class_exists("UmaJsRuntime"):
		_expect(false, "Native runtime is required for field parity")
		_finish()
		return
	var fixture_path: String = "res://tests/field_golden.json"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--field-fixture="):
			fixture_path = argument.trim_prefix("--field-fixture=")
	if not FileAccess.file_exists(fixture_path):
		_expect(false, "Missing reviewed field fixture: " + fixture_path)
		_finish()
		return
	var fixture: Variant = JSON.parse_string(FileAccess.get_file_as_string(fixture_path))
	if not fixture is Dictionary or not fixture.get("cases") is Array or fixture.cases.is_empty():
		_expect(false, "Field fixture must contain nonempty cases")
		_finish()
		return
	var minimum_size: int = 100
	var maximum_size: int = 0
	for item in fixture.cases:
		if not item is Dictionary or not item.get("request") is Dictionary or not item.get("once") is Dictionary:
			_expect(false, "Malformed field fixture case")
			continue
		var request: Dictionary = item.request
		var label: String = str(item.get("name", "unnamed field case"))
		var actual: Dictionary = _native_call("run_field", request)
		if actual.is_empty():
			continue
		_compare(item.once, actual, label)
		_test_invariants(request, actual, label)
		var count: int = request.roster.size()
		if count < minimum_size or count > maximum_size:
			_test_playback(request, actual, label)
		minimum_size = mini(minimum_size, count)
		maximum_size = maxi(maximum_size, count)
		if item == fixture.cases[0]:
			_compare(actual, _native_call("run_field", request), label + "/repeat seed")
			var dispatch: Dictionary = request.duplicate(true)
			if not dispatch.course.has("race_options"):
				dispatch.course.race_options = {}
			dispatch.course.race_options.simulation_mode = "field"
			_compare(actual, _native_call("run_once", dispatch), label + "/run_once dispatch")
	_expect(minimum_size == 2, "Fixture includes the two-runner field boundary")
	_expect(maximum_size == 18, "Fixture includes the eighteen-runner field boundary")
	_finish()


func _native_call(method: String, request: Dictionary) -> Dictionary:
	var runtime: Object = ClassDB.instantiate("UmaJsRuntime")
	var region: String = str(request.course.get("region", "global"))
	var bundle: String = FileAccess.get_file_as_string("res://simulation/umalator_%s.js" % region)
	var initialized: bool = bool(runtime.call("initialize", bundle))
	_expect(initialized, "Field bundle initializes: " + str(runtime.call("get_last_error")))
	if not initialized:
		return {}
	var raw: String = str(runtime.call("evaluate", "JSON.stringify(UmalatorBridge.%s(%s))" % [method, JSON.stringify(request)]))
	_expect(str(runtime.call("get_last_error")).is_empty(), "Native field call: " + str(runtime.call("get_last_error")))
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary:
		_expect(false, "Native field call returns a JSON object")
		return {}
	_expect(not parsed.has("error"), "Native field error: " + str(parsed.get("error", "")))
	return {} if parsed.has("error") else parsed


func _test_invariants(request: Dictionary, actual: Dictionary, label: String) -> void:
	var trace: Dictionary = actual.trace
	var metadata: Dictionary = actual.metadata
	var count: int = request.roster.size()
	var identifiers: Array = request.roster.map(func(runner: Dictionary) -> int: return int(runner.id))
	_expect(metadata.mode == "field" and int(metadata.num_umas) == count, label + "/identifies real field size")
	_expect(metadata.lane_units == "meters" and float(metadata.max_lane) > 0.0, label + "/physical lateral units")
	var expected_step: float = 0.066600002348423 if request.course.get("region", "global") == "global" else 1.0 / 15.0
	_expect(absf(float(metadata.step) - expected_step) <= EPSILON, label + "/regional field clock")
	_expect(trace.t is Array and trace.t.size() == count, label + "/runner-major race clocks")
	if not trace.t is Array or trace.t.size() != count:
		return
	var shared_frames: int = 2147483647
	for clock in trace.t:
		_expect(clock is Array and clock.size() > 1, label + "/nonempty runner clock")
		if not clock is Array or clock.size() <= 1:
			return
		shared_frames = mini(shared_frames, clock.size())
		_expect(float(clock[0]) >= 0.0 and float(clock[0]) <= float(metadata.step) + EPSILON, label + "/trace starts on the opening tick")
		for frame in range(clock.size()):
			_expect(_finite(clock[frame]) and float(clock[frame]) >= 0.0, label + "/finite race clock")
			if frame > 0:
				_expect(float(clock[frame]) > float(clock[frame - 1]), label + "/race clock increases")
	for key in ["p", "v", "hp", "lane", "rank", "pace", "blocked_by", "overtake_target"]:
		_expect(trace.has(key) and trace[key] is Array and trace[key].size() == count, label + "/" + key + " contains every runner")
		if not trace.has(key) or not trace[key] is Array or trace[key].size() != count:
			return
		for index in range(count):
			var row: Variant = trace[key][index]
			_expect(row is Array and row.size() == trace.t[index].size(), label + "/" + key + " aligns to runner clock")
			if not row is Array or row.size() != trace.t[index].size():
				return
	for index in range(count):
		for frame in range(trace.t[index].size()):
			for key in ["p", "v", "hp", "lane"]:
				_expect(_finite(trace[key][index][frame]), label + "/finite " + key)
			_expect(float(trace.p[index][frame]) >= 0.0 and float(trace.v[index][frame]) >= 0.0, label + "/nonnegative distance and speed")
			_expect(float(trace.lane[index][frame]) >= -EPSILON and float(trace.lane[index][frame]) <= float(metadata.max_lane) + EPSILON, label + "/lane inside course")
			if frame > 0:
				_expect(float(trace.p[index][frame]) + EPSILON >= float(trace.p[index][frame - 1]), label + "/distance does not reverse")
			_expect(trace.pace[index][frame] is String and not str(trace.pace[index][frame]).is_empty(), label + "/pace is explicit")
			for key in ["blocked_by", "overtake_target"]:
				var target: int = int(trace[key][index][frame])
				_expect(target == -1 or (identifiers.has(target) and target != identifiers[index]), label + "/" + key + " references another entrant")
	# Every still-running entrant is sampled at the same race tick. Shorter rows
	# may end at their finish, matching the established trace playback format.
	# The first finisher's last timestamp may be interpolated within its tick.
	for frame in range(maxi(0, shared_frames - 1)):
		var ranks: Array = []
		for index in range(count):
			_expect(absf(float(trace.t[index][frame]) - float(trace.t[0][frame])) <= EPSILON, label + "/field clocks agree")
			ranks.append(int(trace.rank[index][frame]))
		ranks.sort()
		for index in range(count):
			_expect(ranks[index] == index + 1, label + "/ranks partition the actual field")
	_expect(actual.results.size() == count, label + "/every entrant has a result")
	var result_ids: Array = []
	var previous_finish: float = 0.0
	for result in actual.results:
		_expect(identifiers.has(int(result.id)) and not result_ids.has(int(result.id)), label + "/unique result entrant")
		result_ids.append(int(result.id))
		_expect(_finite(result.finish_time) and float(result.finish_time) >= previous_finish and float(result.finish_time) > 0.0, label + "/results sorted by real finish time")
		previous_finish = float(result.finish_time)


func _test_playback(request: Dictionary, expected: Dictionary, label: String) -> void:
	var engine: RefCounted = RaceEngine.new()
	engine.skill_data_override = {}
	var selected_course: Dictionary = request.course.duplicate(true)
	if not selected_course.has("race_options"):
		selected_course.race_options = {}
	selected_course.race_options.simulation_mode = "field"
	engine.setup(request.roster, selected_course, request.condition, int(request.seed))
	_expect(engine.error.is_empty(), label + "/field playback: " + engine.error)
	if not engine.error.is_empty():
		return
	_expect(engine.runners.size() == request.roster.size(), label + "/playback retains the full roster")
	_expect(engine.get_results().is_empty(), label + "/results hidden until the race finishes")
	engine.step(5.0)
	var paused_runners: Array = engine.runners.duplicate(true)
	var paused_time: float = engine.elapsed
	engine.step(0.0)
	engine.step(-0.1)
	_expect(engine.elapsed == paused_time and engine.runners == paused_runners, label + "/pause freezes all field state")
	engine.step(1000.0)
	_expect(engine.finished, label + "/playback finishes")
	_compare(expected.results, engine.get_results(), label + "/playback results")
	_expect(engine.events.size() == expected.events.size(), label + "/all field events published")
	var finished_runners: Array = engine.runners.duplicate(true)
	var final_time: float = engine.elapsed
	engine.step(10.0)
	_expect(engine.elapsed == final_time and engine.runners == finished_runners, label + "/finished field remains frozen")


func _finite(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))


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
		_expect(_finite(expected) and _finite(actual), path + " finite number")
		if not _finite(expected) or not _finite(actual):
			return
		var difference: float = absf(float(expected) - float(actual))
		largest_error = maxf(largest_error, difference)
		_expect(difference <= EPSILON, "%s numerical difference %.12f" % [path, difference])
	else:
		_expect(expected == actual, path + " exact value")


func _expect(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		if failures <= 12:
			push_error(message)


func _finish() -> void:
	print("%s: %d field parity/invariant checks; %d failures; largest numerical error %.12f" % ["PASS" if failures == 0 else "FAIL", checks, failures, largest_error])
	quit(0 if failures == 0 else 1)
