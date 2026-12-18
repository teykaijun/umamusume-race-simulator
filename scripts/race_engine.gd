extends RefCounted
## Plays the pinned community Umalator model's trace. No physics are reimplemented here.

const FIXED_STEP: float = 1.0 / 30.0
const STAT_NAMES: Array[String] = ["speed", "stamina", "power", "guts", "wisdom"]
const STRATEGY_NAMES: Array[String] = ["Front Runner", "Pace Chaser", "Late Surger", "End Closer", "Runaway"]
const SkillDataStore = preload("res://scripts/skill_data_store.gd")
const CANCELLED_ERROR: String = "The calculation was cancelled."
# Seconds the native runtime may spend on one call. Paired batches scale with
# their sample count so 1,000 samples on a slower phone are not cut off.
const RACE_TIMEOUT_SECONDS: float = 180.0
const BATCH_BASE_TIMEOUT_SECONDS: float = 120.0
const BATCH_SECONDS_PER_SAMPLE: float = 2.0
const MAX_TIMEOUT_SECONDS: float = 3600.0
static var _stalls: Dictionary = {}
static var _stalls_mutex: Mutex = Mutex.new()

# A captured pack keeps a replay or batch on its original data revision.
# null means current installed data; an empty Dictionary means bundled data.
var skill_data_override: Variant = null

var runners: Array = []
var elapsed: float = 0.0
var finished: bool = false
var events: Array[Dictionary] = []
var course: Dictionary = {}
var condition: String = "Good"
var seed_value: int = 1
var error: String = ""
var metadata: Dictionary = {}
var batch_summary: Dictionary = {}
var margin: float = 0.0
var _trace: Dictionary = {}
var _results: Array = []
var _all_events: Array = []
var _event_index: int = 0
var _duration: float = 0.0
# cancel() may be called from the main thread while a worker thread calculates.
var _cancel_mutex: Mutex = Mutex.new()
var _cancelled: bool = false
var _runtime: Object = null


## Stops a calculation running on another thread. Safe to call at any time.
func cancel() -> void:
	_cancel_mutex.lock()
	_cancelled = true
	var runtime: Object = _runtime
	_cancel_mutex.unlock()
	if runtime != null and runtime.has_method("cancel"):
		runtime.call("cancel")


func is_cancelled() -> bool:
	_cancel_mutex.lock()
	var cancelled: bool = _cancelled
	_cancel_mutex.unlock()
	return cancelled


static func batch_timeout_seconds(count: int) -> float:
	return clampf(BATCH_BASE_TIMEOUT_SECONDS + float(maxi(count, 0)) * BATCH_SECONDS_PER_SAMPLE, RACE_TIMEOUT_SECONDS, MAX_TIMEOUT_SECONDS)


static func _load_stalls() -> String:
	_stalls_mutex.lock()
	var failure: String = ""
	if _stalls.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/starting-stalls.json"))
		if parsed is Dictionary and parsed.get("tracks") is Dictionary and parsed.get("default") is Dictionary and parsed.has("reference_width_m") and parsed.has("columns_per_width"):
			_stalls = parsed
		else:
			failure = "The starting-stall data is missing or damaged. Reinstall the app."
	_stalls_mutex.unlock()
	return failure


func preview(roster: Array, selected_course: Dictionary, selected_condition: String, selected_seed: int) -> void:
	runners.clear()
	events.clear()
	_results.clear()
	_all_events.clear()
	_trace.clear()
	metadata.clear()
	batch_summary.clear()
	error = ""
	elapsed = 0.0
	finished = false
	_event_index = 0
	_duration = 0.0
	margin = 0.0
	course = selected_course.duplicate(true)
	condition = selected_condition
	seed_value = selected_seed
	var mode: String = str(course.get("race_options",{}).get("simulation_mode","comparison"))
	var sorted_ids: Array[int] = []
	var lane_max: float = 11.25
	var rule: Dictionary = {}
	if mode == "field":
		var stalls_error: String = _load_stalls()
		if not stalls_error.is_empty():
			error = stalls_error
			return
		for entry in roster:
			if entry is Dictionary: sorted_ids.append(int(entry.get("id", sorted_ids.size())))
		sorted_ids.sort()
		rule = _stalls.tracks.get(str(int(course.get("track_id",0))), _stalls.default)
		lane_max = float(course.get("lane_max",10000)) / 10000.0 * float(_stalls.reference_width_m)
	for index in range(roster.size()):
		if not roster[index] is Dictionary:
			error = "Every runner must be a valid object."
			runners.clear()
			return
		var source: Dictionary = roster[index].duplicate(true)
		var state: Dictionary = source.duplicate(true)
		var stats: Dictionary = {}
		for stat in STAT_NAMES:
			var value: Variant = source.get(stat)
			if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floorf(float(value)) or float(value) < 1.0 or float(value) > 3000.0:
				error = "Invalid %s: choose a whole number from 1 to 3000." % stat
				runners.clear()
				return
			stats[stat] = int(value)
		var lane: float = (float(index) + 0.5) * 11.25 / float(roster.size())
		var gate: int = index + 1
		if mode == "field":
			gate = int(source.get("gate", sorted_ids.find(int(source.get("id",index))) + 1))
			var divider: float = float(rule.extra_columns) if gate >= int(rule.get("first_outer_gate",1)) and roster.size() >= int(rule.get("minimum_field",1)) else 0.0
			lane = (gate - 1 + divider) / float(_stalls.columns_per_width) * float(_stalls.reference_width_m)
		state.merge({"source": source, "stats": stats, "distance": 0.0, "speed": 0.0,
			"energy": 1.0, "raw_hp": 0.0, "lane": lane, "finish_time": -1.0,
			"active_skill": "", "active_skills": [], "skill_popup": "", "position": gate, "progress": 0.0, "index": index,
			"skill_activations": 0, "simulation_mode":mode, "lane_max":lane_max,
			"lateral_velocity":0.0,"pace":"steady","blocked_by":-1,"overtake_target":-1}, true)
		runners.append(state)


func setup(roster: Array, selected_course: Dictionary, selected_condition: String, selected_seed: int) -> void:
	preview(roster, selected_course, selected_condition, selected_seed)
	if not error.is_empty():
		return
	var response: Dictionary = _call_reference("run_once", _request(roster, selected_course, selected_condition, selected_seed))
	if not error.is_empty():
		return
	if not response.has("trace") or not response.has("results"):
		error = "The reference engine returned an incomplete trace."
		return
	_trace = response.trace
	_results = response.results
	_all_events = response.get("events", [])
	metadata = response.get("metadata", {})
	course["distance"] = float(metadata.course_distance)
	margin = float(response.get("bashin", 0.0))
	for result in _results:
		_duration = maxf(_duration, float(result.finish_time))
	_update_runners()
	_publish_events()


func _request(roster: Array, selected_course: Dictionary, selected_condition: String, selected_seed: int) -> Dictionary:
	return {"roster": roster, "course": selected_course, "condition": selected_condition, "seed": selected_seed}


func _call_reference(method: String, request: Dictionary) -> Dictionary:
	error = ""
	if method != "run_once" and method != "run_batch":
		error = "Unknown reference operation."
		return {}
	if not ClassDB.class_exists("UmaJsRuntime"):
		error = "The native Umalator engine is unavailable. Install a build that includes the reference runtime."
		return {}
	var region: String = str(request.course.get("region", "global"))
	if region != "global" and region != "jp":
		error = "Choose Global or JP for the reference data."
		return {}
	var bundle_path: String = "res://simulation/umalator_%s.js" % region
	if not FileAccess.file_exists(bundle_path):
		error = "The %s reference bundle is missing." % region
		return {}
	var runtime: Object = ClassDB.instantiate("UmaJsRuntime")
	if runtime == null:
		error = "The reference runtime could not be created."
		return {}
	var timeout: float = batch_timeout_seconds(int(request.get("count", 0))) if method == "run_batch" else RACE_TIMEOUT_SECONDS
	runtime.call("set_timeout_seconds", timeout)
	# Publish the runtime before checking the flag: cancel() either sees it or
	# this check sees the flag, so a cancel cannot slip between the two.
	_cancel_mutex.lock()
	_runtime = runtime
	var cancelled_early: bool = _cancelled
	_cancel_mutex.unlock()
	if cancelled_early:
		error = CANCELLED_ERROR
		_release_runtime()
		return {}
	var response: Dictionary = _evaluate_reference(runtime, method, region, bundle_path, request)
	_release_runtime()
	if is_cancelled():
		error = CANCELLED_ERROR
		return {}
	return response


func _release_runtime() -> void:
	_cancel_mutex.lock()
	_runtime = null
	_cancel_mutex.unlock()


func _evaluate_reference(runtime: Object, method: String, region: String, bundle_path: String, request: Dictionary) -> Dictionary:
	var initialized: bool = bool(runtime.call("initialize", FileAccess.get_file_as_string(bundle_path)))
	if not initialized:
		error = "Reference initialization failed: " + str(runtime.call("get_last_error"))
		return {}
	var pack: Dictionary = SkillDataStore.pack_for(region) if skill_data_override == null else skill_data_override
	if not pack.is_empty():
		var installed: Variant = JSON.parse_string(str(runtime.call("evaluate", "JSON.stringify(UmalatorBridge.install_data_pack(%s))" % JSON.stringify(pack))))
		if not str(runtime.call("get_last_error")).is_empty() or not installed is Dictionary or not bool(installed.get("ok", false)):
			error = "The comparison's skill data could not be validated."
			return {}
	# Only a fixed bridge method and a JSON literal enter the native expression.
	var expression: String = "JSON.stringify(UmalatorBridge.%s(%s))" % [method, JSON.stringify(request)]
	var raw: String = str(runtime.call("evaluate", expression))
	var native_error: String = str(runtime.call("get_last_error"))
	if not native_error.is_empty():
		error = "Reference simulation failed: " + native_error
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary:
		error = "The reference engine returned invalid data."
		return {}
	if parsed.has("error"):
		error = str(parsed.error)
		metadata = parsed.get("metadata", {})
		return {}
	return parsed


func step(delta: float) -> void:
	if finished or _trace.is_empty() or not error.is_empty() or not is_finite(delta) or delta <= 0.0:
		return
	elapsed = minf(elapsed + delta, _duration)
	_update_runners()
	_publish_events()
	finished = elapsed >= _duration
	if finished:
		for result in _results:
			for state in runners:
				if int(state.id) == int(result.id):
					state.merge(result, true)
					state["active_skill"] = ""
					state["active_skills"] = []
					state["skill_popup"] = ""
					state["progress"] = 1.0


func _update_runners() -> void:
	if _trace.is_empty():
		return
	for index in range(runners.size()):
		var state: Dictionary = runners[index]
		var times: Array = _trace.t[index]
		if times.is_empty():
			continue
		var frame: int = clampi(int(floor(elapsed / maxf(float(metadata.get("step",1.0/15.0)),0.0001))) - 1, -1, times.size() - 1)
		while frame + 1 < times.size() and float(times[frame + 1]) <= elapsed:
			frame += 1
		while frame >= 0 and float(times[frame]) > elapsed:
			frame -= 1
		var next_frame: int = mini(frame + 1, times.size() - 1)
		var before_time: float = float(times[frame]) if frame >= 0 else 0.0
		var after_time: float = float(times[next_frame])
		var weight: float = clampf((elapsed - before_time) / maxf(after_time - before_time, 0.0000001), 0.0, 1.0)
		var max_hp: float = float(_trace.max_hp[index])
		state["distance"] = minf(float(course.distance), _sample(_trace.p[index], frame, next_frame, weight, 0.0))
		state["speed"] = _sample(_trace.v[index], frame, next_frame, weight, 0.0)
		state["raw_hp"] = _sample(_trace.hp[index], frame, next_frame, weight, max_hp)
		state["energy"] = clampf(float(state.raw_hp) / maxf(max_hp, 1.0), 0.0, 1.0)
		# Lane units map only to the illustrative track width; preserve reference values.
		state["reference_lane"] = _sample(_trace.lane[index], frame, next_frame, weight, float(_trace.lane[index][0]))
		var field_mode: bool = str(metadata.get("mode","comparison")) == "field"
		state["simulation_mode"] = "field" if field_mode else "comparison"
		state["lane_max"] = float(metadata.get("max_lane",11.25))
		state["lane"] = float(state.reference_lane) if field_mode else clampf(float(state.reference_lane) / 0.91, 0.0, 10.0)
		var prior_lane: float = float(_trace.lane[index][frame]) if frame >= 0 else float(_trace.lane[index][0])
		state["lateral_velocity"] = (float(_trace.lane[index][next_frame]) - prior_lane) / maxf(after_time - before_time,0.0000001) if field_mode else 0.0
		for status_key in ["pace","blocked_by","overtake_target","rank"]:
			if _trace.has(status_key) and index < _trace[status_key].size() and not _trace[status_key][index].is_empty():
				state[status_key] = _trace[status_key][index][clampi(frame,0,_trace[status_key][index].size()-1)]
		state["progress"] = clampf(float(state.distance) / float(course.distance), 0.0, 1.0)
		state["active_skill"] = ""
		var active_names: Array[String] = []
		var popup_names: Array[String] = []
		var activations: int = 0
		for skill in _trace.skills[index]:
			if elapsed >= float(skill.start):
				activations += 1
			if elapsed >= float(skill.start) and elapsed < float(skill.start) + 1.5:
				popup_names.append(str(skill.name))
			if elapsed >= float(skill.start) and elapsed < maxf(float(skill.end), float(skill.start) + 0.5):
				active_names.append(str(skill.name))
		state["active_skills"] = active_names
		state["active_skill"] = " · ".join(active_names)
		state["skill_popup"] = " · ".join(popup_names)
		state["skill_activations"] = activations
		for result in _results:
			if int(result.id) == int(state.id) and elapsed >= float(result.finish_time):
				state["finish_time"] = float(result.finish_time)
				state["speed"] = 0.0
				state["lateral_velocity"] = 0.0
				state["distance"] = float(course.distance)
				state["place"] = int(result.place)
				state["active_skill"] = ""
				state["active_skills"] = []
				state["skill_popup"] = ""
	var order: Array = get_order()
	for index in range(order.size()):
		order[index]["position"] = index + 1


func _sample(values: Array, frame: int, next_frame: int, weight: float, initial: float) -> float:
	var before: float = float(values[frame]) if frame >= 0 else initial
	return lerpf(before, float(values[next_frame]), weight)


func _publish_events() -> void:
	while _event_index < _all_events.size() and float(_all_events[_event_index].time) <= elapsed:
		events.append(_all_events[_event_index])
		_event_index += 1


func get_order() -> Array:
	var order: Array = runners.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if (float(a.finish_time) >= 0.0) != (float(b.finish_time) >= 0.0):
			return float(a.finish_time) >= 0.0
		if float(a.finish_time) >= 0.0 and float(b.finish_time) >= 0.0:
			return int(a.get("place", a.position)) < int(b.get("place", b.position))
		if str(metadata.get("mode","")) == "field" and a.has("rank") and b.has("rank") and int(a.rank) != int(b.rank):
			return int(a.rank) < int(b.rank)
		if not is_equal_approx(float(a.distance), float(b.distance)):
			return float(a.distance) > float(b.distance)
		if _trace.is_empty():
			return int(a.position) < int(b.position)
		return int(a.index) < int(b.index))
	return order


func get_results() -> Array:
	return _results.duplicate(true) if finished else []


func run_batch(roster: Array, selected_course: Dictionary, selected_condition: String, selected_seed: int, count: int) -> Array:
	error = ""
	batch_summary.clear()
	metadata.clear()
	var pair_course: Dictionary = selected_course.duplicate(true)
	var options: Dictionary = pair_course.get("race_options",{}).duplicate(true)
	options.simulation_mode = "comparison"
	options.grade = 100
	options.num_umas = int(options.get("num_umas",9))
	if not int(options.num_umas) in [9,12,18]: options.num_umas = 9
	options.order_min = clampi(int(options.get("order_min",1)),1,int(options.num_umas))
	options.order_max = clampi(int(options.get("order_max",options.num_umas)),int(options.order_min),int(options.num_umas))
	pair_course.race_options = options
	var request: Dictionary = _request(roster.slice(0,2), pair_course, selected_condition, selected_seed)
	request["count"] = count
	var response: Dictionary = _call_reference("run_batch", request)
	if not error.is_empty():
		return []
	batch_summary = response.get("summary", {})
	metadata = response.get("metadata", {})
	return response.get("rows", [])
