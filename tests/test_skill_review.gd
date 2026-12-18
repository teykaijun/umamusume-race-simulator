extends SceneTree
## Regression: overlapping effects must not look like repeated activations;
## activation evidence must remain attached to the completed race.
const RacePlayback = preload("res://scripts/race_engine.gd")
const Main = preload("res://scripts/main.gd")
const Data = preload("res://scripts/race_data.gd")
var failures: int = 0
var checks: int = 0

func _initialize() -> void: _run.call_deferred()

func _expect(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _text(node: Node) -> String:
	var result: String = str(node.text) if node is Label or node is Button else ""
	for child in node.get_children(): result += "\n" + _text(child)
	return result

func _run() -> void:
	var engine = RacePlayback.new()
	engine.preview(Data.default_roster(),Data.courses()[0],"Good",1)
	engine.metadata = {"step":1.0,"mode":"comparison"}
	engine._trace = {"t":[[0.0,40.0],[0.0,40.0]],"p":[[0.0,800.0],[0.0,800.0]],"v":[[20.0,20.0],[20.0,20.0]],"hp":[[100.0,80.0],[100.0,80.0]],"lane":[[0.0,0.0],[1.0,1.0]],"max_hp":[100.0,100.0],"skills":[[{"id":"a","name":"Long effect","start":10.0,"end":30.0},{"id":"b","name":"Short effect","start":15.0,"end":20.0}],[]]}
	engine._duration = 40.0
	engine.step(10.1)
	_expect(engine.runners[0].skill_popup == "Long effect","Initial popup uses the recorded activation time")
	engine.step(5.0)
	_expect(engine.runners[0].active_skills == ["Long effect","Short effect"],"Overlapping effects are both retained")
	_expect(engine.runners[0].skill_popup == "Short effect","Only the newly triggered effect is announced")
	engine.step(5.0)
	_expect(engine.runners[0].active_skills == ["Long effect"],"Earlier effect remains active after the short one ends")
	_expect(engine.runners[0].skill_popup.is_empty(),"The earlier effect does not falsely reactivate")
	_expect(engine.runners[0].skill_activations == 2,"Overlap cannot manufacture an extra activation")
	var frozen: Array = engine.runners.duplicate(true)
	engine.step(0.0)
	_expect(engine.runners == frozen,"Paused activation labels remain deterministic")
	var app = Main.new()
	app.test_mode = true
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)
	await process_frame
	app.results_context = {"metadata":{"mode":"field"},"roster":Data.default_roster(),"course":Data.courses()[0].duplicate(true),"skill_events":[{"time":80.25,"runner":"Build A","runner_id":0,"skill_id":"900011","text":"Shooting Star activated","activation_context":{"distance":1700.0,"rank":3,"order_change":-1,"condition":"phase>=2&order>=1&order_rate<=50&change_order_onetime<0","precondition":"","forced_by":null}}]}
	app.results_context.course.race_options = {"skill_wisdom_check":false}
	app.results_context.skill_events.append({"time":12.0,"runner":"Build A","runner_id":0,"skill_id":"201662","text":"See Ya Later! activated","activation_context":{"distance":185.0,"rank":2,"condition":"behind_near_lane_time>=3&accumulatetime>=10","proximity":{"condition":"behind_near_lane_time","gate":4,"seconds":3.06,"gap_m":1.8,"lateral_m":0.2}}})
	app._show_skill_activations()
	var text: String = _text(app.modal)
	_expect("01:20.25" in text and "1700.0 m" in text and "Position 3" in text,"Report shows the recorded time, position and distance")
	_expect("Gained 1 place" in text,"Report exposes the actual order change")
	_expect("Pressure from behind 3.06 s" in text and "Gate 4 at activation" in text and "Gap 1.80 m" in text,"Report distinguishes continuous pressure from the neighbor present at activation")
	_expect("lottery was OFF" in text,"Condition-only test races are clearly identified")
	_expect(not "Activated by another skill" in text,"A null forced-by value does not invent a forcing skill")
	_expect(app._activation_section(Data.courses()[0],1700.0) == "Final corner","Section label uses the selected course boundary")
	app.engine.events.clear()
	app._show_skill_activations(0)
	_expect("Shooting Star" in _text(app.modal),"Report uses frozen result events, not the current live race")
	app._show_skill_activations(1)
	_expect("No skills activated" in _text(app.modal),"Runner filtering cannot attribute another runner's skill")
	app.queue_free()
	await process_frame
	print("%s: %d activation review and overlap checks" % ["PASS" if failures == 0 else "FAIL",checks])
	quit(0 if failures == 0 else 1)
