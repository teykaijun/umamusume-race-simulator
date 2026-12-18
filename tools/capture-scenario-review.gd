extends SceneTree
## Capture the actual scenario UI with example builds and isolated JSON files.
const Main = preload("res://scripts/main.gd")
const Scenarios = preload("res://scripts/scenario_store.gd")
var app
var destination: String

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--review-dir="): destination = arg.trim_prefix("--review-dir=")
	if destination.is_empty() or DisplayServer.get_name() == "headless": quit(1); return
	DirAccess.make_dir_recursive_absolute(destination)
	root.size = Vector2i(1280, 720) if "--touch-ui" in OS.get_cmdline_user_args() else Vector2i(1440, 900)
	app = Main.new()
	app.test_mode = true
	app.audio_enabled = false
	app.scenarios_directory = destination.path_join("example-scenarios")
	root.add_child(app)
	app.set_process(false)
	await process_frame
	await process_frame
	app._show_scenarios()
	app.scenario_name_input.text = "Tokyo 2400 · End closers"
	app._save_scenario_copy()
	var first_path: String = str(Scenarios.list_saved(app.scenarios_directory).rows[0].path)
	for index in range(app.courses.size()):
		if str(app.courses[index].id) == "10501":
			app.course_picker.select(index)
			app._change_course(index)
			break
	app._change_seed(60242)
	app.seed_input.set_value_no_signal(60242)
	app.condition_picker.select(1)
	app._change_condition(1)
	app._show_scenarios()
	app.scenario_name_input.text = "Nakayama 1200 · Wet sprint"
	app._save_scenario_copy()
	app._change_seed(93751)
	app.seed_input.set_value_no_signal(93751)
	app._show_scenarios("Two example scenarios are saved. Your next edits stay in the working setup.")
	await _capture("01-saved-scenarios.png")
	app._preview_scenario_file(first_path)
	await _capture("02-load-preview.png")
	app._show_scenario_json()
	await _capture("03-portable-json.png")
	app.queue_free()
	await process_frame
	print("PASS: 3 actual scenario UI screenshots; example JSON files kept beside captures")
	quit()

func _capture(filename: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	if not Rect2(Vector2.ZERO, app.ui.size).encloses(app.modal.get_global_rect()):
		push_error("Scenario modal exceeds viewport: " + filename)
		quit(1)
		return
	if root.get_texture().get_image().save_png(destination.path_join(filename)) != OK:
		quit(1)
		return
	print("CAPTURE ", filename)
