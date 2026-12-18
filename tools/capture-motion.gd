extends SceneTree
## Record rendered app frames using its normal replay update at a fixed time step.
## Test mode prevents loading or saving the user's setup. No race outcomes are edited.

const Main = preload("res://scripts/main.gd")
var app
var destination: String = ""
var camera_name: String = "chase"
var frame_count: int = 96
var frame_rate: int = 24
var start_time: float = 35.0
var failed: bool = false
var models: PackedStringArray = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--motion-dir="): destination = argument.trim_prefix("--motion-dir=")
		elif argument.begins_with("--camera="): camera_name = argument.trim_prefix("--camera=")
		elif argument.begins_with("--frames="): frame_count = int(argument.trim_prefix("--frames="))
		elif argument.begins_with("--fps="): frame_rate = int(argument.trim_prefix("--fps="))
		elif argument.begins_with("--start-time="): start_time = float(argument.trim_prefix("--start-time="))
		elif argument.begins_with("--models="): models = argument.trim_prefix("--models=").split(",")
	if destination.is_empty() or DisplayServer.get_name() == "headless" or camera_name not in ["broadcast", "chase", "overview"]:
		push_error("Motion capture requires a renderer, --motion-dir, and a valid camera.")
		quit(1)
		return
	if frame_count < 2 or frame_count > 600 or frame_rate < 1 or frame_rate > 60 or start_time < 0.0:
		push_error("Invalid motion capture duration or frame rate.")
		quit(1)
		return
	var frames_directory: String = destination.path_join("frames")
	if DirAccess.make_dir_recursive_absolute(frames_directory) != OK:
		push_error("Cannot create motion capture directory.")
		quit(1)
		return
	root.size = Vector2i(1440, 900)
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
		build.skills = ["200332", "200352"]
	app.roster[1].speed = 1300
	# Optional character models by runner index, e.g. --models=sample,,sample
	for index in range(mini(models.size(), app.roster.size())):
		app.roster[index].model = models[index]
	app.roster[1].stamina = 1100
	app.world.set_roster(app.roster)
	app._load_runner_editor()
	for index in range(app.roster.size()):
		app.runner_picker.set_item_text(index, "%02d  %s" % [index + 1, app.roster[index].name])
	app._set_playback(0)
	app.speed_picker.select(0)
	await app._start_race()
	if not app.engine.error.is_empty():
		push_error(str(app.engine.error))
		quit(1)
		return
	app.engine.step(start_time)
	app.camera_mode = ["broadcast", "chase", "overview"].find(camera_name)
	app._sync_camera_safe_rect()
	app.world.set_focus(0)
	app.world.update_race(app.engine.runners, app.engine.elapsed, 0.0)
	app.world.set_camera_mode(app.camera_mode)
	app.camera_button.text = ["Broadcast  /  C", "Chase  /  C", "Overview  /  C"][app.camera_mode]
	app._refresh_hud()
	await _settle()
	var recorded_times: Array[float] = []
	var frame_files: Array[String] = []
	for index in range(frame_count):
		if app.engine.finished:
			push_error("Race ended before the requested motion capture finished.")
			failed = true
			break
		app._process(1.0 / float(frame_rate))
		await process_frame
		await RenderingServer.frame_post_draw
		var filename: String = "frame-%04d.png" % index
		if root.get_texture().get_image().save_png(frames_directory.path_join(filename)) != OK:
			push_error("Could not write motion frame " + filename)
			failed = true
			break
		recorded_times.append(float(app.engine.elapsed))
		frame_files.append(filename)
	var manifest: Dictionary = {
		"source": "Actual rendered Uma Race Studio application",
		"camera": camera_name, "viewport": [root.size.x, root.size.y],
		"frames": frame_files, "frame_rate": frame_rate, "playback_speed": app.playback,
		"duration_seconds": float(frame_files.size()) / float(frame_rate),
		"simulation_times": recorded_times, "seed": app.race_seed,
		"reference": app.engine.metadata, "example_inputs": app.roster,
		"captured_utc": Time.get_datetime_string_from_system(true),
		"note": "Real app rendering at 1x playback. GIF repeats with a cut at the end; it is not a seamless loop. No invented/interpolated video frames. No personal setup was loaded or saved."
	}
	var file = FileAccess.open(destination.path_join("motion-info.json"), FileAccess.WRITE)
	if file == null:
		push_error("Could not save motion capture metadata.")
		failed = true
	else:
		file.store_string(JSON.stringify(manifest, "\t"))
		file.close()
	app.queue_free()
	await _settle()
	print("FAIL: motion capture incomplete" if failed else "PASS: captured %d actual motion frames at %d fps" % [frame_files.size(), frame_rate])
	quit(1 if failed else 0)

func _settle() -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
