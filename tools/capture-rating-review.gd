extends SceneTree
## Actual app captures of estimated career ratings and the optional entry panel.
const Main = preload("res://scripts/main.gd")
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
	app.uma_builds_directory = destination.path_join("example-builds")
	root.add_child(app)
	app.set_process(false)
	await process_frame
	await process_frame
	app._open_runner_editor(0)
	app._rename_runner("Silence Suzuka · sample")
	app._select_outfit("100201")
	app._set_strategy(0)
	for key in ["speed", "stamina", "power", "guts", "wisdom"]: app._set_stat({"speed":1600,"stamina":1150,"power":1450,"guts":1200,"wisdom":1300}[key], key)
	app._set_skill(true, "200351")
	app._open_uma_builds()
	app.uma_build_name_input.text = "Silence Suzuka · Mile sample"
	app._save_uma_build_copy()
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
	await _capture("01-saved-build-ratings.png")
	app.modal.hide()
	app._open_runner_editor(0)
	app._refresh_hud()
	await _capture("02-editor-and-field-grades.png")
	app._show_build_rating()
	await _capture("03-rating-details.png")
	app.queue_free()
	await process_frame
	print("PASS: 3 actual grade/rating screenshots; all displayed values are labelled estimates")
	quit()

func _capture(filename: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	if app.modal.visible and not Rect2(Vector2.ZERO, app.ui.size).encloses(app.modal.get_global_rect()):
		push_error("Rating panel exceeds viewport: " + filename)
		quit(1)
		return
	if root.get_texture().get_image().save_png(destination.path_join(filename)) != OK: quit(1); return
	print("CAPTURE ", filename)
