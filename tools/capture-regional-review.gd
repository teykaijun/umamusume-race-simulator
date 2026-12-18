extends SceneTree
## Actual native review; test mode isolates this from personal saved setups.
const Main = preload("res://scripts/main.gd")
var app
var destination: String = ""
var captures: Array = []
var races: Array = []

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
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/field_golden.json"))
	var jp: Dictionary = fixture.cases.filter(func(c): return c.name == "jp-nine-stages-greens-allies")[0].request
	await _start(jp)
	if not app.engine.error.is_empty(): push_error(app.engine.error); quit(1); return
	_seek(15.0,0,7)
	await _capture("01-jp-field.png")
	_seek(app.engine._duration*0.7,1,8)
	await _capture("02-jp-chase.png")
	app.engine.step(1000)
	app.engine.finished = true
	app._finish_race()
	app.modal.hide()
	app._show_skill_activations()
	await _capture("03-jp-activation-review.png")
	app.modal.hide()
	app._reset_race()
	app._select_runner(6)
	app._show_skill_picker()
	app.catalog_search.text = "Connection"
	app._refresh_catalog()
	await _settle()
	await _capture("04-jp-skill.png")
	app.modal.hide()
	var global_race: Dictionary = fixture.cases[1].request.duplicate(true)
	for runner in global_race.roster:
		runner.skills = ["900011"] if int(runner.strategy)>=2 else []
	await _start(global_race)
	if not app.engine.error.is_empty(): push_error(app.engine.error); quit(1); return
	var chosen: bool = false
	for index in range(app.roster.size()):
		if int(app.roster[index].strategy)<2: continue
		var trace: Dictionary = app.engine._trace
		for frame in range(1,trace.t[index].size()):
			if float(trace.p[index][frame])>float(global_race.course.distance)*0.6 and int(trace.rank[index][frame])<int(trace.rank[index][frame-1]):
				_seek(float(trace.t[index][frame])+0.1,1,int(app.roster[index].id))
				chosen = true
				break
		if chosen: break
	if not chosen: push_error("Review needs an actual recorded backline pass"); quit(1); return
	await _capture("05-global-backline-pass.png")
	_seek(app.engine._duration*0.65,0,7)
	await _capture("06-global-field.png")
	var file = FileAccess.open(destination.path_join("capture-info.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"version":"0.7.0","viewport":[root.size.x,root.size.y],"captures":captures,"races":races,
		"notes":"Native source app, example inputs, normal Wit lottery. Touch layout is rendered on Windows. No personal save. A Connection-forced skill is a real simulated skill effect."},"\t"))
	file.close()
	app.queue_free()
	await _settle()
	print("PASS: %d regional review captures" % captures.size())
	quit()

func _start(request: Dictionary) -> void:
	var profile: String = str(request.course.region)
	var courses: Array = app.RaceData.courses(profile)
	var at: int = 0
	for i in range(courses.size()):
		if str(courses[i].id)==str(request.course.id): at=i
	var roster: Array = app.RaceData.default_field_roster(request.roster.size(),profile)
	for i in range(roster.size()):
		var colors: Dictionary = {"hair":roster[i].hair,"color":roster[i].color}
		roster[i].merge(request.roster[i],true)
		roster[i].merge(colors,true)
		roster[i].name = "Example %02d" % (i+1)
	var options: Dictionary = app.SetupStore.default_race_options()
	options.simulation_mode = "field"
	options.skill_wisdom_check = true
	app._restore_setup({"region":profile,"roster":roster,"course_index":at,"condition":"Good","seed":24680,"race_options":options,"sample_count":50})
	app._reset_race()
	await app._start_race()
	app.left_panel.hide()
	races.append({"profile":profile,"roster":app.roster.duplicate(true),"course":app.courses[at].duplicate(true),"options":options,"seed":24680,"metadata":app.engine.metadata.duplicate(true),"events":app.engine._all_events.duplicate(true)})

func _seek(time: float,camera: int,focus: int) -> void:
	app.modal.hide()
	app.engine.elapsed = minf(time,app.engine._duration)
	app.engine.finished = false
	app.engine._update_runners()
	app.engine._event_index = 0
	app.engine._publish_events()
	app.focused_runner = focus
	app.world.set_focus(focus)
	app.camera_mode = camera
	app.world.set_camera_mode(camera)
	app.camera_button.text = ["Broadcast  /  C","Chase  /  C","Overview  /  C"][camera]
	app._sync_camera_safe_rect()
	for i in range(60): app.world.update_race(app.engine.runners,app.engine.elapsed,1.0/60.0)
	app._refresh_hud()

func _capture(filename: String) -> void:
	await _settle()
	if root.get_texture().get_image().save_png(destination.path_join(filename))!=OK: quit(1); return
	captures.append({"file":filename,"region":app.region,"time":app.engine.elapsed,"focus":app.focused_runner})
	print("CAPTURE ",filename)

func _settle() -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
