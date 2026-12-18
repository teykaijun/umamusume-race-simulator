extends SceneTree
## Render source application with normal skill lottery and isolated example builds.
## The manifest records actual events, settings and source-derived course sections.
const Main = preload("res://scripts/main.gd")
var app
var destination: String = ""
var captures: Array = []
var races: Array = []
var failed: bool = false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--review-dir="): destination = arg.trim_prefix("--review-dir=")
	if destination.is_empty() or DisplayServer.get_name() == "headless": quit(1); return
	DirAccess.make_dir_recursive_absolute(destination)
	root.size = Vector2i(1280,720) if "--touch-ui" in OS.get_cmdline_user_args() else Vector2i(1440,900)
	app = Main.new()
	app.test_mode = true
	app.allow_test_persistence = false
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)
	await _settle()
	await _start_course("10606")
	if failed: quit(1); return
	app.left_panel.hide()
	_seek(0.1,2)
	await _capture("01-tokyo-course.png")
	await _capture_skill("200351","02-corner-recovery.png")
	await _capture_skill("200362","03-straightaway-speed.png")
	await _capture_skill("900011","04-shooting-star.png")
	_seek(app.engine._duration,0)
	app.engine.finished = true
	app._finish_race()
	app.modal.hide()
	app._show_skill_activations()
	_expand_first_rule(app.modal_content)
	await _capture("05-activation-evidence.png")
	app.modal.hide()
	await _start_course("10301")
	if failed: quit(1); return
	app.left_panel.hide()
	_seek(0.1,2)
	await _capture("06-niigata-straight-course.png")
	_seek(20.0,0)
	await _capture("07-niigata-race.png")
	await _start_course("10506")
	if failed: quit(1); return
	app.left_panel.hide()
	_seek(0.1,2)
	await _capture("08-nakayama-course.png")
	await _capture_skill("200351","09-nakayama-corner.png")
	var manifest = {"utc":Time.get_datetime_string_from_system(true),"viewport":[root.size.x,root.size.y],"screenshots":captures,"races":races,
		"note":"Actual source application rendering. Wit-based activation lottery is enabled in every race; no trigger is forced. Isolated example builds, no personal save. Touch layout runs on Windows. Geometry reconstructs published course segments, not official 3D keyframes."}
	var file = FileAccess.open(destination.path_join("verification-capture-info.json"),FileAccess.WRITE)
	if file == null: failed = true
	else:
		file.store_string(JSON.stringify(manifest,"\t"))
		file.close()
	app.queue_free()
	await _settle()
	print("%s: %d verification captures with normal Wit lottery" % ["FAIL" if failed else "PASS",captures.size()])
	quit(1 if failed else 0)

func _start_course(id: String) -> void:
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/field_golden.json")).cases[1].request
	var course_index: int = -1
	for i in range(app.courses.size()):
		if str(app.courses[i].id) == id: course_index = i
	if course_index < 0:
		push_error("Review course not found: " + id)
		failed = true
		return
	var roster: Array = app.RaceData.default_field_roster(fixture.roster.size(),"global")
	for i in range(roster.size()):
		var appearance: Dictionary = {"color":roster[i].color,"hair":roster[i].hair}
		roster[i].merge(fixture.roster[i],true)
		roster[i].merge(appearance,true)
		roster[i].skills = ["200351","200362","900011"]
		roster[i].name = "Example %02d" % (i+1)
		roster[i].popularity = i+1
		roster[i].team_id = 0
	var options: Dictionary = app.SetupStore.default_race_options()
	options.skill_wisdom_check = true
	options.simulation_mode = "field"
	app._restore_setup({"roster":roster,"region":"global","course_index":course_index,"condition":"Good","seed":24680,"race_options":options,"sample_count":50})
	app._reset_race()
	await app._start_race()
	if not app.engine.error.is_empty():
		push_error(app.engine.error)
		failed = true
		return
	var skill_events: Array = []
	for event in app.engine._all_events:
		if event.has("skill_id"): skill_events.append(event.duplicate(true))
	races.append({"course":app.courses[course_index].duplicate(true),"race_options":app.race_options.duplicate(true),"seed":app.race_seed,"roster":app.roster.duplicate(true),"metadata":app.engine.metadata.duplicate(true),"skill_events":skill_events})

func _capture_skill(id: String,filename: String) -> void:
	var selected: Dictionary = {}
	for event in app.engine._all_events:
		if str(event.get("skill_id","")) == id:
			selected = event
			break
	if selected.is_empty():
		push_error("Expected illustrative skill had no natural activation: " + id)
		failed = true
		return
	app.focused_runner = int(selected.runner_id)
	app.world.set_focus(app.focused_runner)
	_seek(float(selected.time)+0.1,0 if id == "900011" else 1)
	await _capture(filename,selected)

func _seek(time: float,mode: int) -> void:
	app.modal.hide()
	app.engine.elapsed = clampf(time,0.0,app.engine._duration)
	app.engine.finished = false
	app.engine.events.clear()
	app.engine._event_index = 0
	app.engine._update_runners()
	app.engine._publish_events()
	app.last_event_count = -1
	app.camera_mode = mode
	app.camera_button.text = ["Broadcast  /  C","Chase  /  C","Overview  /  C"][mode]
	app._sync_camera_safe_rect()
	app.world.set_camera_mode(mode)
	for i in range(60): app.world.update_race(app.engine.runners,app.engine.elapsed,1.0/60.0)
	app._refresh_hud()

func _capture(filename: String,event: Dictionary = {}) -> void:
	await _settle()
	if root.get_texture().get_image().save_png(destination.path_join(filename)) != OK: failed = true
	captures.append({"file":filename,"time":app.engine.elapsed,"course_id":str(app.courses[app.course_index].id),"focused_runner_id":app.focused_runner,"activation":event})
	print("CAPTURE ",filename)

func _settle() -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw

func _expand_first_rule(node: Node) -> bool:
	if node is Button and node.text == "Show exact trigger rule":
		node.pressed.emit()
		return true
	for child in node.get_children():
		if _expand_first_rule(child): return true
	return false
