extends SceneTree
## Capture the real app at the recorded leader's section transitions.
const Main = preload("res://scripts/main.gd")
var app
var destination: String

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--review-dir="): destination = arg.trim_prefix("--review-dir=")
	if destination.is_empty() or DisplayServer.get_name()=="headless": quit(1); return
	DirAccess.make_dir_recursive_absolute(destination)
	root.size = Vector2i(1280,720) if "--touch-ui" in OS.get_cmdline_user_args() else Vector2i(1440,900)
	app = Main.new()
	app.test_mode = true
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)
	await process_frame
	await process_frame
	await app._start_race()
	if not app.engine.error.is_empty(): push_error(app.engine.error); quit(1); return
	app.left_panel.hide()
	app.setup_button.text = "Show setup"
	app._sync_camera_safe_rect()
	var records: Array = []
	var total: float = float(app.courses[app.course_index].distance)
	for phase in range(3):
		var target: float = [total*0.06,total/6.0,total*2.0/3.0][phase]
		var earliest: float = INF
		for index in range(app.engine._trace.p.size()):
			for frame in range(app.engine._trace.p[index].size()):
				if float(app.engine._trace.p[index][frame])>=target:
					earliest = minf(earliest,float(app.engine._trace.t[index][frame]))
					break
		app.engine.elapsed = earliest+0.1
		app.engine.finished = false
		app.engine._update_runners()
		app.engine.events.clear()
		app.engine._event_index = 0
		app.engine._publish_events()
		app._refresh_hud()
		for frame in range(60): app.world.update_race(app.engine.runners,app.engine.elapsed,1.0/60.0)
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var name: String = ["01-early-race.png","02-mid-race.png","03-late-race.png"][phase]
		if app.progress_bar.current_phase_index()!=phase: push_error("Wrong phase at recorded transition"); quit(1); return
		if root.get_texture().get_image().save_png(destination.path_join(name))!=OK: quit(1); return
		records.append({"file":name,"time":app.engine.elapsed,"leader_distance":app.progress_bar.leader_distance,"phase":app.phase_label.text})
		print("CAPTURE ",name," ",app.phase_label.text)
	var file = FileAccess.open(destination.path_join("capture-info.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"version":"0.7.1","course_distance":total,"mid_race_starts":total/6.0,"late_race_starts":total*2.0/3.0,"captures":records},"\t"))
	file.close()
	app.queue_free()
	await process_frame
	print("PASS: 3 race-phase captures at actual recorded progress")
	quit()
