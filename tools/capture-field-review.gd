extends SceneTree
## Render genuine native shared-field traces; never edit recorded runner states.
const Main = preload("res://scripts/main.gd")
var app
var destination: String = ""
var capture_motion: bool = false
var captures: Array = []
var reports: Array = []
var failed: bool = false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--review-dir="): destination = argument.trim_prefix("--review-dir=")
		if argument == "--record-motion": capture_motion = true
	if destination.is_empty() or DisplayServer.get_name() == "headless":
		push_error("Field capture requires a renderer and --review-dir.")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(destination)
	root.size = Vector2i(1280,720) if "--touch-ui" in OS.get_cmdline_user_args() else Vector2i(1440,900)
	app = Main.new()
	app.test_mode = true
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)
	await _settle()
	app._set_playback(0)
	app.speed_picker.select(0)
	for count in [9,18]:
		app._set_field_size(count)
		app._reset_race()
		await _capture("%02d-setup.png" % count)
		await app._start_race()
		if not app.engine.error.is_empty():
			push_error(app.engine.error)
			quit(1)
			return
		var interesting: Dictionary = _find_traffic(app.engine._trace)
		reports.append({"count":count,"input":app.roster.duplicate(true),"metadata":app.engine.metadata.duplicate(true),"traffic":interesting,"seed":app.race_seed})
		app.engine.step(0.1)
		_camera(0)
		await _capture("%02d-start.png" % count)
		app.engine.step(6.0-app.engine.elapsed)
		_camera(0)
		await _capture("%02d-early-pack.png" % count)
		app.engine.step(float(interesting.time)-app.engine.elapsed)
		app.focused_runner = int(interesting.runner)
		app.world.set_focus(app.focused_runner)
		_camera(0)
		await _capture("%02d-traffic-broadcast.png" % count)
		_camera(1)
		await _capture("%02d-traffic-chase.png" % count)
		if capture_motion and count == 9:
			var frames_path: String = destination.path_join("motion-frames")
			DirAccess.make_dir_recursive_absolute(frames_path)
			for index in range(180):
				if index == 90: _camera(0)
				app._process(1.0/30.0)
				await process_frame
				await RenderingServer.frame_post_draw
				if root.get_texture().get_image().save_png(frames_path.path_join("frame-%04d.png" % index)) != OK: failed = true
		_camera(2)
		await _capture("%02d-track-overview.png" % count)
		app.engine.step(1000.0)
		app._process(0.0)
		await _capture("%02d-results.png" % count)
		app.modal.hide()
	var file = FileAccess.open(destination.path_join("capture-info.json"),FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"source":"Actual rendered shared-field application; example opponents only; no personal saves", "viewport":[root.size.x,root.size.y],"screenshots":captures,"races":reports,"motion_fps":30,"motion_frames":180 if capture_motion else 0,"utc":Time.get_datetime_string_from_system(true)},"\t"))
		file.close()
	else: failed = true
	app.queue_free()
	await _settle()
	print("%s: rendered %d field screenshots%s" % ["FAIL" if failed else "PASS",captures.size()," and 180 frames" if capture_motion else ""])
	quit(1 if failed else 0)

func _find_traffic(trace: Dictionary) -> Dictionary:
	var best: Dictionary = {"time":8.0,"runner":0,"interaction_count":0,"blocked_count":0,"passing_count":0}
	var totals: Dictionary = {"blocked_frames":0,"passing_frames":0,"moving_lane_frames":0,"pace_modes":{}}
	for frame in range(trace.t[0].size()):
		var at: float = float(trace.t[0][frame])
		var blocks: int = 0
		var passes: int = 0
		var focused: int = 0
		for index in range(trace.t.size()):
			if frame >= trace.t[index].size(): continue
			var pace: String = str(trace.pace[index][frame])
			totals.pace_modes[pace] = int(totals.pace_modes.get(pace,0))+1
			if int(trace.blocked_by[index][frame]) >= 0:
				blocks += 1
				focused = int(app.roster[index].id)
			if int(trace.overtake_target[index][frame]) >= 0:
				passes += 1
				focused = int(app.roster[index].id)
			if frame > 0 and absf(float(trace.lane[index][frame])-float(trace.lane[index][frame-1])) > 0.00001: totals.moving_lane_frames += 1
			totals.blocked_frames += 1 if int(trace.blocked_by[index][frame]) >= 0 else 0
			totals.passing_frames += 1 if int(trace.overtake_target[index][frame]) >= 0 else 0
		if at >= 8.0 and at <= 35.0 and blocks+passes > int(best.interaction_count):
			best = {"time":at,"runner":focused,"interaction_count":blocks+passes,"blocked_count":blocks,"passing_count":passes}
	best["totals"] = totals
	return best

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
	captures.append({"file":filename,"time":app.engine.elapsed,"runners":app.engine.runners.duplicate(true)})
	print("CAPTURE ",filename)

func _settle() -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
