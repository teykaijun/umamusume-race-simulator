extends SceneTree

const Main = preload("res://scripts/main.gd")
const RaceEngine = preload("res://scripts/race_engine.gd")
const Data = preload("res://scripts/race_data.gd")
const Store = preload("res://scripts/setup_store.gd")
const Scenarios = preload("res://scripts/scenario_store.gd")
var checks: int = 0
var failures: int = 0
var app

func _initialize() -> void:
	_run.call_deferred()

func _expect(value: bool,message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _run() -> void:
	_test_storage()
	_test_starting_stalls()
	_test_trace_playback()
	root.size = Vector2i(1280,720) if "--touch-ui" in OS.get_cmdline_user_args() else Vector2i(1440,900)
	app = Main.new()
	app.test_mode = true
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)
	await process_frame
	await process_frame
	_expect(app.roster.size() == 9 and app.world._runners.size() == 9,"Fresh application has nine actual, editable example runners")
	_expect(app.field_size_picker.item_count == 4,"Field picker offers2,9,12,18 actual runners")
	app.roster[0].speed = 1234
	app.roster[0].skills = ["200352"]
	app.roster[8].name = "My ninth Uma"
	app.roster[8].power = 1467
	app._set_field_size(2)
	_expect(app.roster.size() == 2 and app.board_rows.size() == 2 and app.runner_picker.item_count == 2,"Shrinking field rebuilds editor, rankings and visible runners")
	app._set_field_size(18)
	_expect(app.roster.size() == 18 and app.world._runners.size() == 18 and app.board_rows.size() == 18,"Eighteen-runner field is represented consistently")
	_expect(app.right_panel.get_index() < app.modal_backdrop.get_index() and app.modal_backdrop.get_index() < app.modal.get_index(),"Rebuilt field rankings remain behind modal dialogs and their input-blocking backdrop")
	_expect(app.roster[0].speed == 1234 and app.roster[0].skills == ["200352"] and app.roster[8].name == "My ninth Uma" and app.roster[8].power == 1467,"Field resizing preserves edited entries during the session")
	app._select_runner(17)
	app._set_stat(1555,"speed")
	_expect(app.roster[17].speed == 1555,"Last runner is editable")
	app._copy_to_runner(3)
	_expect(app.roster[3].speed == 1555 and app.roster[3].id == 3,"Copy to an explicit field runner preserves identity")
	var field: Dictionary = app._snapshot_setup()
	var pair: Dictionary = app._snapshot_setup("comparison")
	_expect(field.roster.size() == 18 and field.course.race_options.simulation_mode == "field" and field.course.race_options.num_umas == 18,"Start race snapshots the actual edited field")
	_expect(pair.roster.size() == 2 and pair.course.race_options.simulation_mode == "comparison","Paired tests snapshot only the first two builds")
	_expect(app._runner_status({"pace":"pace_down","blocked_by":-1,"overtake_target":-1}) == "Pace Down","Pace status is displayed from solver state")
	_expect("#08" in app._runner_status({"blocked_by":7}) and "#06" in app._runner_status({"overtake_target":5}),"Interaction HUD identifies actual source runner IDs")
	var a: Dictionary = {"id":0,"simulation_mode":"field","lane":3.0,"lane_max":11.25}
	var b: Dictionary = a.duplicate(true)
	b.id = 1
	_expect(app.world._display_lane(a) == app.world._display_lane(b),"Shared-field lane coordinates never receive fixed A/B separation")
	_expect(app.world.geometry != null and is_equal_approx(app.world._runner_scale(a),app.world.CourseGeometry.WORLD_SCALE) and app.world._runner_scale(a) == app.world._runner_scale(b),"Shared-field rigs use one course compression scale without artificial separation")
	for progress in [0.0,0.25,0.5,0.75,1.0]:
		var meters: float=float(app.courses[app.course_index].distance)*progress
		_expect(is_equal_approx(app.world._race_position(meters,4.0).y,app.world.geometry.point(meters).y+0.055),"Runner ground origin follows the same sloped course surface as the turf")
	app._restore_setup(field)
	_expect(app.roster.size() == 18 and app.runner_picker.item_count == 18,"Frozen field replay restores all runners")
	app._set_field_size(9)
	if not "--ui-only" in OS.get_cmdline_user_args():
		await _test_real_field()
		await _test_cancellation()
		await _test_jp_field()
		await _test_grade_scenario()
	await process_frame
	_test_layout()
	app.queue_free()
	await process_frame
	print("%s: %d shared-field application checks" % ["PASS" if failures == 0 else "FAIL",checks])
	quit(0 if failures == 0 else 1)

func _test_storage() -> void:
	for count in Store.ACTUAL_FIELD_SIZES:
		var roster: Array = Data.default_field_roster(count)
		roster[count-1].speed = 1678
		var setup: Dictionary = {"version":3,"region":"global","roster":roster,"course":0,"course_id":"10606","condition":"Good","seed":2345,"sample_count":50,"race_options":Store.default_race_options()}
		var clean: Dictionary = Store.validate(JSON.parse_string(JSON.stringify(setup)),Data.default_roster(),Data.courses())
		_expect(not clean.is_empty() and clean.version == 3 and clean.roster == roster,"Version3 preserves every actual field entry and raw stat")
		_expect(clean.seed == 2345,"Field persistence preserves deterministic seed")
	var legacy: Dictionary = {"version":2,"region":"global","roster":Data.default_roster(),"course":0,"course_id":"10606","condition":"Good","seed":42,"race_options":Store.default_race_options()}
	legacy.roster[0].skills = ["200352"]
	var old: Dictionary = Store.validate(legacy,Data.default_field_roster(9),Data.courses())
	_expect(old.roster == legacy.roster and old.roster.size() == 2 and old.seed == 42,"Saved two-build setups remain two without silently adding opponents")
	legacy.version = 3
	legacy.roster.append(Data.default_field_roster(9)[2])
	_expect(Store.validate(legacy,Data.default_roster(),Data.courses()).is_empty(),"Unsupported actual field counts are rejected")

func _test_starting_stalls() -> void:
	var engine = RaceEngine.new()
	var lineup: Array = Data.default_field_roster(18)
	lineup.reverse()
	for sample in [[10006,10,6.0],[10101,10,5.625],[10105,9,5.375],[10201,15,9.9125]]:
		var course: Dictionary = {"track_id":sample[0],"lane_max":15000,"race_options":{"simulation_mode":"field"}}
		engine.preview(lineup,course,"Good",1)
		var runner: Dictionary = engine.runners[18 - int(sample[1])]
		_expect(is_equal_approx(runner.lane, float(sample[2])) and is_equal_approx(runner.lane_max,16.875),"Paddock uses the course stall layout and stable runner IDs")
	var pair: Array = Data.default_roster()
	pair[0].gate = 2
	pair[1].gate = 1
	engine.preview(pair,{"race_options":{"simulation_mode":"field"}},"Good",1)
	_expect(is_equal_approx(engine.runners[0].lane,0.625) and is_zero_approx(engine.runners[1].lane),"Paddock honors explicitly assigned gates")
	_expect(engine.get_order()[0].id == pair[1].id,"Paddock standings follow the assigned gates")

func _test_trace_playback() -> void:
	var engine = RaceEngine.new()
	var course: Dictionary = Data.courses()[0].duplicate(true)
	course.race_options = {"simulation_mode":"field"}
	engine.preview(Data.default_roster(),course,"Good",1)
	engine.metadata = {"mode":"field","step":1.0/30.0,"max_lane":11.25}
	engine._duration = 10.0
	engine._trace = {"t":[[0.0,0.1],[0.0,0.1]],"p":[[0.0,2.0],[0.0,1.0]],"v":[[10.0,20.0],[10.0,12.0]],"hp":[[100.0,90.0],[100.0,95.0]],"lane":[[2.0,3.0],[2.0,2.0]],"skills":[[],[]],"max_hp":[100.0,100.0],"pace":[["pace_up","steady"],["pace_down","steady"]],"blocked_by":[[-1,-1],[0,-1]],"overtake_target":[[1,-1],[-1,-1]],"rank":[[2,1],[1,2]]}
	engine.step(0.05)
	_expect(is_equal_approx(engine.runners[0].lane,2.5) and is_equal_approx(engine.runners[0].lateral_velocity,10.0),"Replay interpolates authoritative lateral positions and velocity")
	_expect(engine.runners[0].pace == "pace_up" and engine.runners[1].blocked_by == 0,"Discrete pace and blocker states are held until their recorded frame")
	_expect(engine.get_order()[0].id == 1,"HUD honors recorded field ranks instead of a second independent ranking")
	var frozen: Array = engine.runners.duplicate(true)
	engine.step(0.0)
	_expect(engine.runners == frozen,"Paused field replay cannot drift or invent movement")
	engine.step(0.05)
	_expect(engine.get_order()[0].id == 0 and engine.runners[0].pace == "steady","Field ranks and state update at recorded transitions")
	engine._results = [{"id":1,"place":1,"finish_time":0.12}]
	engine.step(0.021)
	_expect(engine.get_order()[0].position == 1 and engine.get_order()[1].position == 2,"Crossing between trace frames immediately gives each runner a distinct displayed position")

func _test_real_field() -> void:
	var grid: Array = app.engine.runners.duplicate(true)
	await app._start_race()
	_expect(app.engine.error.is_empty(),"Native shared-field race accepts an editable example field: " + app.engine.error)
	if not app.engine.error.is_empty(): return
	_expect(app.engine.metadata.mode == "field" and app.engine.runners.size() == 9,"Native response is explicitly a nine-runner shared race")
	for i in range(grid.size()):
		_expect(is_equal_approx(grid[i].lane,app.engine.runners[i].lane) and is_equal_approx(grid[i].lane_max,app.engine.runners[i].lane_max),"The 3D runners stay in their stalls when the gate opens")
	app._process(0.1)
	_expect(app.engine.elapsed > 0 and app.world._last_states.size() == 9,"Actual field trace reaches rendered world")
	app.engine.step(30.0)
	app._process(0.0)
	_expect("#" in app.board_rows[0].button.text,"Ranked rows identify runner numbers even when example names are shortened")
	_expect(app.focus_label.max_lines_visible >= 3,"Selected runner pace or traffic status is not clipped below speed and name")
	for runner in app.engine.runners:
		_expect(runner.has("pace") and runner.has("rank") and runner.lane >= 0 and runner.lane <= runner.lane_max,"Each runner exposes actual rank, pace and bounded shared lateral position")
	var count: int = app.roster.size()
	app._set_field_size(2)
	_expect(app.roster.size() == count,"Live field cannot be resized during a race")
	app.engine.step(1000)
	app._process(0.0)
	_expect(app.last_results.size() == 9 and app.results_context.metadata.mode == "field","Results preserve all field runners and frozen model context")
	_expect(not "finish level" in _text(app.modal) and "SHARED FIELD" in _text(app.modal),"Field results are not misclassified as a paired zero-margin tie")
	app.modal.hide()
	app.sample_count = 10
	app._start_batch()
	var start: int = Time.get_ticks_msec()
	while app.batch_running and Time.get_ticks_msec()-start < 90000:
		await process_frame
		app._process(0.0)
	_expect(not app.batch_running and app.batch_error.is_empty() and app.batch_results.size() == 2,"Compare builds still computes only the first two runners")
	_expect(app.batch_context.roster.size() == 2 and app.batch_context.simulation_mode == "comparison","Paired result context records its distinct mode")
	app.modal.hide()

func _test_cancellation() -> void:
	_expect(RaceEngine.batch_timeout_seconds(1000) > RaceEngine.batch_timeout_seconds(50) and RaceEngine.batch_timeout_seconds(1000) <= RaceEngine.MAX_TIMEOUT_SECONDS and RaceEngine.batch_timeout_seconds(10) >= RaceEngine.RACE_TIMEOUT_SECONDS,"Paired batch timeout grows with the sample count within the native limit")
	var early = RaceEngine.new()
	early.cancel()
	early.setup(app.roster,app._race_course(),app.condition,app.race_seed)
	_expect(early.error == RaceEngine.CANCELLED_ERROR,"A cancel issued before the engine starts is honoured")
	var previous_engine = app.engine
	app.modal.hide()
	app._start_race()
	_expect(app.preparing and app.race_thread != null,"A single race calculates on a worker thread")
	app._cancel_calculation()
	var start: int = Time.get_ticks_msec()
	while app.preparing and Time.get_ticks_msec()-start < 30000:
		await process_frame
	_expect(not app.preparing and app.race_thread == null,"Cancelling a race returns promptly and releases its worker")
	_expect(app.engine == previous_engine and not app.running,"A cancelled race leaves the previous race state in place")
	_expect("cancelled" in app.status_label.text.to_lower() and not app.modal.visible,"A cancelled race closes the progress dialog without an error")
	app.sample_count = 1000
	app._start_batch()
	_expect(app.batch_running and app.batch_engine != null,"A paired batch exposes its engine for cancellation")
	await process_frame
	app._cancel_calculation()
	start = Time.get_ticks_msec()
	while app.batch_running and Time.get_ticks_msec()-start < 30000:
		await process_frame
		app._process(0.0)
	_expect(not app.batch_running and app.batch_error.is_empty() and Time.get_ticks_msec()-start < 30000,"Cancelling a 1000-sample batch stops it promptly without an error")
	_expect("cancelled" in app.status_label.text.to_lower(),"The status line reports the cancelled comparison")
	app.sample_count = 50
	app.modal.hide()

func _test_layout() -> void:
	for control in [app.header_panel,app.footer_panel,app.left_panel,app.right_panel,app.main_button,app.field_size_picker]:
		var rect: Rect2 = control.get_global_rect()
		_expect(rect.position.x >= -1 and rect.end.x <= app.ui.size.x + 1,"Field controls fit the horizontal viewport")
	_expect(app.right_panel.get_global_rect().end.y < app.footer_panel.get_global_rect().position.y,"Scrollable field rankings remain above playback controls")

func _test_jp_field() -> void:
	app._change_region(1)
	app._set_field_size(2)
	app.roster[0].outfit_id = ""
	app.roster[1].outfit_id = ""
	app.roster[0].skills = ["201632"]
	app.roster[1].skills = ["201631"]
	app.roster[0].arc_potential = 20
	app._load_runner_editor()
	_expect(app.region == "jp" and not app._has_blocking_issues(Data.setup_issues(app.roster,"jp","field",app.race_options)),"Japanese field and field-only skill pass setup review")
	await app._start_race()
	_expect(app.engine.error.is_empty(),"JP native field starts from actual application controls: " + app.engine.error)
	if not app.engine.error.is_empty(): return
	_expect(app.engine.metadata.region == "jp" and app.engine.metadata.mode == "field","JP result keeps its regional shared-field context")
	var sympathy_forced: bool = false
	for event in app.engine._all_events:
		if str(event.get("skill_id","")) == "201631" and str(event.get("activation_context",{}).get("forced_by","")) == "201632": sympathy_forced = true
	_expect(sympathy_forced,"JP Connection records real forced Sympathy activation")
	app.engine.step(1000)
	app._process(0.0)
	app.modal.hide()
	var saved: Dictionary = Store.validate(app._setup_payload(),Data.default_roster("jp"),Data.courses("jp"))
	_expect(saved.roster[0].get("arc_potential",0) == 20,"JP Career input survives setup validation")

func _text(node: Node) -> String:
	var output: String = str(node.text) if node is Label or node is Button else ""
	for child in node.get_children(): output += "\n" + _text(child)
	return output

func _test_grade_scenario() -> void:
	app._change_region(0)
	app._set_field_size(2)
	app.roster[0].outfit_id = ""
	app.roster[0].skills = ["200311"] # G1 Averseness
	app.roster[1].outfit_id = ""
	app.roster[1].skills = []
	app._load_runner_editor()
	app._set_race_option("skill_wisdom_check", false)
	var grade_picker: OptionButton = app.race_option_controls.field_grade.control
	grade_picker.item_selected.emit(Store.RACE_GRADES.find(200))
	app.scenarios_directory = ProjectSettings.globalize_path("res://builds/test-reports/grade-%d" % Time.get_ticks_usec())
	var saved: Dictionary = Scenarios.save_copy(app.scenarios_directory,app._setup_payload(),"G2 field")
	_expect(saved.ok, "The G2 scenario saves to JSON")
	if not saved.ok: return
	grade_picker.item_selected.emit(Store.RACE_GRADES.find(100))
	await _check_grade_race(true)
	var read: Dictionary = Scenarios.read_file(saved.path)
	_expect(read.ok and int(read.data.race_options.field_grade) == 200, "The JSON carries the selected G2 grade")
	if not read.ok: return
	_expect(app._load_scenario_document(read.data), "The application loads the saved G2 scenario")
	_expect(grade_picker.selected == Store.RACE_GRADES.find(200), "Loading restores the visible grade selector")
	await _check_grade_race(false)

func _check_grade_race(g1: bool) -> void:
	await app._start_race()
	_expect(app.engine.error.is_empty() and app.running, "The field starts with a grade-conditioned runner")
	if not app.engine.error.is_empty() or not app.running: return
	var count: int = 0
	for event in app.engine._all_events:
		if event.get("skill_id", "") == "200311": count += 1
	_expect(count == (1 if g1 else 0), "G1 Averseness activates once in G1 and stays inactive after loading G2")
	_expect(app.engine.metadata.grade_assumption == ("G1" if g1 else "G2"), "Native metadata reports the grade used by the field")
	app.engine.step(1000)
	app._process(0)
	app.modal.hide()
