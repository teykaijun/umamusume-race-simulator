extends SceneTree
## Capture actual rendered application screens with clearly labelled example
## inputs. No saved user setup is loaded or modified. Can run with the exported
## executable using --script <absolute-path-to-this-file>.

const Main = preload("res://scripts/main.gd")
var app
var destination: String = ""
var touch: bool = false
var captures: Array[String] = []
var capture_failed: bool = false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--review-dir="):
			destination = argument.trim_prefix("--review-dir=")
		if argument == "--touch-ui": touch = true
	if destination.is_empty() or DisplayServer.get_name() == "headless":
		push_error("Capture review needs a renderer and --review-dir=<absolute output directory>.")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(destination)
	root.size = Vector2i(1280,720) if touch else Vector2i(1440,900)
	app = Main.new()
	app.test_mode = true
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)
	await _settle()
	app.roster[0].name = "Example A"
	app.roster[1].name = "Example B"
	for build in app.roster:
		build.speed = 1350
		build.stamina = 1000
		build.power = 1100
		build.guts = 800
		build.wisdom = 1000
		build.skills = ["200332","200352"]
	app.roster[1].speed = 1300
	app.roster[1].stamina = 1100
	app.world.set_roster(app.roster)
	app._load_runner_editor()
	for index in range(app.roster.size()):
		app.runner_picker.set_item_text(index,"%02d  %s" % [index+1,app.roster[index].name])
	app._reset_race()
	await _capture("01-race-setup.png")
	var tabs: TabContainer = _find_tabs(app.ui)
	if tabs == null:
		push_error("Build tabs could not be found.")
		quit(1)
		return
	tabs.current_tab = 1
	await _settle()
	var build_scroll: ScrollContainer = tabs.get_child(1)
	_reveal_editor_control(build_scroll, app.outfit_button, 8)
	await _capture("02a-outfit-and-unique.png")
	_reveal_editor_control(build_scroll, app.stat_inputs.speed, 30)
	await _capture("02-build-editor.png")
	app._show_skill_picker()
	app.catalog_search.text = "corner"
	app._refresh_catalog()
	await _capture("03-skill-picker.png")
	app.modal.hide()
	await app._start_race()
	if not app.engine.error.is_empty():
		push_error(str(app.engine.error))
		quit(1)
		return
	app.engine.step(35.0)
	_set_camera(0)
	await _capture("04-broadcast-race.png")
	app.engine.step(15.0)
	_set_camera(1)
	await _capture("05-chase-race.png")
	_set_camera(2)
	await _capture("06-track-overview.png")
	app.engine.step(1000.0)
	app._process(0.0)
	await _capture("07-race-results.png")
	app.modal.hide()
	app.sample_count = 50
	app.sample_input.set_value_no_signal(50)
	app._start_batch()
	var started: int = Time.get_ticks_msec()
	while app.batch_running and Time.get_ticks_msec() - started < 90000:
		await process_frame
		app._process(0.0)
	if app.batch_running or not app.batch_error.is_empty():
		push_error("Batch review failed: " + str(app.batch_error))
		quit(1)
		return
	await _capture("08-build-comparison.png")
	app._show_accuracy("global")
	await _capture("09-accuracy-and-assumptions.png")
	var manifest: Dictionary = {
		"source":"Actual rendered Uma Race Studio application",
		"layout":"touch layout rendered on Windows" if touch else "Windows desktop",
		"viewport":[root.size.x,root.size.y],"seed":app.race_seed,
		"reference":app.engine.metadata,"captured_utc":Time.get_datetime_string_from_system(true),
		"example_inputs":app.roster,"screenshots":captures,
		"note":"Illustrative example builds, not the user's in-game Uma. No personal setup was loaded or saved."
	}
	var file = FileAccess.open(destination.path_join("capture-info.json"),FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(manifest,"\t"))
		file.close()
	else:
		push_error("Could not write screenshot capture metadata.")
		capture_failed = true
	app.queue_free()
	await _settle()
	print("FAIL: screenshot writing failed" if capture_failed else "PASS: captured %d actual application screenshots in %s" % [captures.size(),destination])
	quit(1 if capture_failed else 0)

func _reveal_editor_control(scroll: ScrollContainer, control: Control, padding: int) -> void:
	var offset: float = control.get_global_rect().position.y - scroll.get_global_rect().position.y
	scroll.scroll_vertical = maxi(0, scroll.scroll_vertical + int(offset) - padding)

func _find_tabs(node: Node) -> TabContainer:
	if node is TabContainer: return node
	for child in node.get_children():
		var found: TabContainer = _find_tabs(child)
		if found != null: return found
	return null

func _set_camera(mode: int) -> void:
	app.camera_mode = mode
	app._sync_camera_safe_rect()
	app.world.set_focus(0)
	app.world.update_race(app.engine.runners,app.engine.elapsed,0.0)
	app.world.set_camera_mode(mode)
	app.camera_button.text = ["Broadcast  /  C","Chase  /  C","Overview  /  C"][mode]
	app._refresh_hud()

func _settle() -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw

func _capture(filename: String) -> void:
	await _settle()
	app._sync_camera_safe_rect()
	await _settle()
	var result: Error = root.get_texture().get_image().save_png(destination.path_join(filename))
	if result != OK:
		push_error("Could not save " + filename)
		capture_failed = true
		return
	captures.append(filename)
