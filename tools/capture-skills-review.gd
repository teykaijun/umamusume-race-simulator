extends SceneTree
## Render the actual application and native race trace using an isolated saved setup.
const Main = preload("res://scripts/main.gd")
var app
var destination: String = ""
var storage: String = ""
var captures: Array = []
var activations: Array = []
var failed: bool = false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--review-dir="): destination = arg.trim_prefix("--review-dir=")
	if destination.is_empty() or DisplayServer.get_name() == "headless": quit(1); return
	DirAccess.make_dir_recursive_absolute(destination)
	root.size = Vector2i(1280,720) if "--touch-ui" in OS.get_cmdline_user_args() else Vector2i(1440,900)
	storage = destination.path_join("isolated-skill-review-setup.json")
	_create_app()
	await _settle()
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/field_golden.json")).cases[1].request
	var selected_course: int = 0
	for i in range(app.courses.size()):
		if str(app.courses[i].id) == str(fixture.course.id): selected_course = i
	var roster: Array = app.RaceData.default_field_roster(fixture.roster.size(),"global")
	for i in range(roster.size()):
		var appearance: Dictionary = {"color":roster[i].color,"hair":roster[i].hair}
		roster[i].merge(fixture.roster[i],true)
		roster[i].merge(appearance,true)
		roster[i].skills = ["900011"]
		roster[i].name = "Test Uma %02d" % (i+1)
		roster[i].training_wins = 0
		roster[i].fan_count = 0
		roster[i].team_id = 0
		roster[i].popularity = 1
	var options: Dictionary = app.SetupStore.default_race_options()
	options.merge(fixture.course.race_options,true)
	app._restore_setup({"roster":roster,"region":"global","course_index":selected_course,"condition":fixture.condition,"seed":fixture.seed,"race_options":options,"sample_count":50})
	app._reset_race()
	app._open_runner_editor(0)
	app._save_setup()
	await _capture("10-saved-build.png")
	var saved_roster: Array = app.roster.duplicate(true)
	app.queue_free()
	await _settle()
	_create_app()
	await _settle()
	var restored: bool = app.roster.size() == saved_roster.size()
	for i in range(mini(app.roster.size(),saved_roster.size())):
		for key in saved_roster[i]:
			# JSON numbers return floats; compare each value rather than typed containers.
			if app.roster[i].get(key) != saved_roster[i][key]: restored = false
	if not restored or app.race_seed != int(fixture.seed) or app.condition != str(fixture.condition):
		push_error("Saved review setup did not survive application recreation")
		failed = true
	app._open_runner_editor(0)
	await create_timer(0.7).timeout
	await _capture("11-restored-build.png")
	app._show_skill_picker()
	app.catalog_search.text = "900011"
	app._refresh_catalog()
	await _capture("12-shooting-star-selected.png")
	app.modal.hide()
	app._show_setup_review()
	await _capture("13-all-skills-ready.png")
	app.modal.hide()
	await app._start_race()
	if not app.engine.error.is_empty():
		push_error(app.engine.error)
		quit(1)
		return
	for index in range(app.engine._trace.skills.size()):
		for skill in app.engine._trace.skills[index]:
			if str(skill.id) == "900011":
				activations.append({"runner_index":index,"id":str(skill.id),"name":str(skill.name),"start":float(skill.start),"end":float(skill.end)})
	activations.sort_custom(func(a: Dictionary,b: Dictionary): return float(a.start)<float(b.start))
	if activations.is_empty():
		push_error("The deterministic race did not activate Shooting Star")
		quit(1)
		return
	app.engine.step(0.1)
	_camera(0)
	await _capture("14-race-start.png")
	app.engine.step(30.0-app.engine.elapsed)
	_camera(0)
	await _capture("15-shared-field.png")
	var first: Dictionary = activations[0]
	app.engine.step(float(first.start)+0.1-app.engine.elapsed)
	app.focused_runner = int(app.roster[int(first.runner_index)].id)
	app.world.set_focus(app.focused_runner)
	_camera(0)
	await _capture("16-shooting-star-activation.png")
	_camera(1)
	await _capture("17-shooting-star-chase.png")
	_camera(2)
	await _capture("18-race-overview.png")
	app.engine.step(1000.0)
	app._process(0.0)
	await _capture("19-race-results.png")
	var report: Dictionary = {"utc":Time.get_datetime_string_from_system(true),"screenshots":captures,"viewport":[root.size.x,root.size.y],"actual_skill_activations":activations,"setup_survived_app_recreation":not failed,"seed":app.race_seed,"metadata":app.engine.metadata,"note":"Actual application rendering and native field trace. Isolated example builds only; no personal save was opened or modified. Touch layout was rendered on Windows, not a physical Android device."}
	var file = FileAccess.open(destination.path_join("skills-capture-info.json"),FileAccess.WRITE)
	if file == null: failed = true
	else:
		file.store_string(JSON.stringify(report,"\t"))
		file.close()
	app.queue_free()
	await _settle()
	print("%s: %d final UI captures; %d actual Shooting Star activations" % ["FAIL" if failed else "PASS",captures.size(),activations.size()])
	quit(1 if failed else 0)

func _create_app() -> void:
	app = Main.new()
	app.test_mode = true
	app.allow_test_persistence = true
	app.setup_storage_path = storage
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)

func _camera(mode: int) -> void:
	app.camera_mode = mode
	app.camera_button.text = ["Broadcast  /  C","Chase  /  C","Overview  /  C"][mode]
	app._sync_camera_safe_rect()
	app.world.update_race(app.engine.runners,app.engine.elapsed,0.0)
	app.world.set_camera_mode(mode)
	app._refresh_hud()

func _capture(filename: String) -> void:
	await _settle()
	if root.get_texture().get_image().save_png(destination.path_join(filename)) != OK: failed = true
	captures.append({"file":filename,"time":app.engine.elapsed,"selected_runner":app.selected_runner,"save_status":app.save_status_label.text})
	print("CAPTURE ",filename)
	if app.modal.visible and not Rect2(Vector2.ZERO,app.ui.size).encloses(app.modal.get_global_rect()):
		push_error("Review modal exceeds viewport: " + str(app.modal.get_global_rect()))
		failed = true

func _settle() -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
