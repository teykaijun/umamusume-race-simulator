extends SceneTree
## Capture the real build library with isolated, explicitly named sample Umas.
const Main = preload("res://scripts/main.gd")
const Builds = preload("res://scripts/uma_build_store.gd")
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
	app.uma_builds_directory = destination.path_join("example-uma-builds")
	root.add_child(app)
	app.set_process(false)
	await process_frame
	await process_frame
	app._open_runner_editor(0)
	app._rename_runner("Silence Suzuka · sample")
	app._select_outfit("100201")
	app._set_strategy(0)
	app._set_stat(1600, "speed")
	app._set_stat(1150, "stamina")
	app._set_stat(1450, "power")
	app._set_stat(1200, "guts")
	app._set_stat(1300, "wisdom")
	app._set_skill(true, "200351")
	app._open_uma_builds()
	app.uma_build_name_input.text = "Silence Suzuka · Mile sample"
	app._save_uma_build_copy()
	var first: Dictionary = Builds.list_saved(app.uma_builds_directory).rows[0].data
	app.modal.hide()
	app._open_runner_editor(1)
	app._rename_runner("Oguri Cap · sample")
	app._select_outfit("100601")
	app._set_strategy(2)
	app._set_stat(1650, "speed")
	app._set_stat(1500, "power")
	app._open_uma_builds()
	app.uma_build_name_input.text = "Oguri Cap · Late surge sample"
	app._save_uma_build_copy()
	app.modal.hide()
	for index in range(app.courses.size()):
		if str(app.courses[index].id) == "10602":
			app.course_picker.select(index)
			app._change_course(index)
			break
	app._open_runner_editor(4)
	app._open_uma_builds()
	await _capture("01-uma-build-library.png")
	app._show_uma_build_preview(first)
	await _capture("02-load-uma-preview.png")
	if not app._load_uma_build_document(first, 4): push_error("Sample build failed to load"); quit(1); return
	await _capture("03-loaded-runner.png")
	app._open_uma_builds()
	await _capture("04-build-recovery-copy.png")
	app.queue_free()
	await process_frame
	print("PASS: 4 actual Uma library screenshots; sample and recovery JSON files kept beside captures")
	quit()

func _capture(filename: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	if app.modal.visible and not Rect2(Vector2.ZERO, app.ui.size).encloses(app.modal.get_global_rect()):
		push_error("Uma library modal exceeds viewport: " + filename)
		quit(1)
		return
	if root.get_texture().get_image().save_png(destination.path_join(filename)) != OK: quit(1); return
	print("CAPTURE ", filename)
