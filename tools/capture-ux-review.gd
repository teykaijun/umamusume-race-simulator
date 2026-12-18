extends SceneTree
## Isolated UX capture: edits only an explicitly chosen test setup in builds/.
const Main = preload("res://scripts/main.gd")
var app
var destination: String = ""
var screenshots: Array[String] = []
var failed: bool = false
var ui_only: bool = false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--review-dir="): destination = arg.trim_prefix("--review-dir=")
		if arg == "--ui-only": ui_only = true
	if destination.is_empty() or DisplayServer.get_name() == "headless": quit(1); return
	DirAccess.make_dir_recursive_absolute(destination)
	root.size = Vector2i(1280,720) if "--touch-ui" in OS.get_cmdline_user_args() else Vector2i(1440,900)
	app = Main.new()
	app.test_mode = true
	app.allow_test_persistence = true
	app.setup_storage_path = destination.path_join("isolated-setup-%d.json" % Time.get_ticks_usec())
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)
	await _settle()
	app._rename_runner("My trained Uma")
	app._set_stat(1486,"speed")
	app._save_setup()
	await _capture("01-autosaved-setup.png")
	app._open_runner_editor(0)
	await _settle()
	var scroll: ScrollContainer = app.setup_tabs.get_child(1)
	scroll.ensure_control_visible(app.stat_inputs.speed)
	await _capture("02-runner-stats.png")
	app._set_skill(true,"900011")
	app._show_skill_picker()
	app.catalog_search.text = "900011"
	app._refresh_catalog()
	await _capture("03-inherited-skill.png")
	app.modal.hide()
	app._show_setup_review()
	await _capture("03a-setup-ready.png")
	app.modal.hide()
	app.roster[0].skills.append("future-saved-skill")
	app.roster[1].skills = ["100431"]
	app._apply_runner_edit()
	app._show_setup_review()
	await _capture("04-setup-review.png")
	app._edit_review_issue(app.setup_issues.filter(func(issue:Dictionary): return issue.kind == "unknown")[0])
	await _capture("05-kept-unknown-skill.png")
	app.modal.hide()
	app.roster[0].skills = ["210061","210071"]
	app.roster[1].skills = []
	app._load_runner_editor()
	app._apply_runner_edit()
	await _settle()
	var top: float = app.skill_detail_inputs.training_wins.get_parent().get_global_rect().position.y-scroll.get_global_rect().position.y
	scroll.scroll_vertical = maxi(0,scroll.scroll_vertical+int(top)-2)
	await _capture("06-skill-details.png")
	scroll.ensure_control_visible(app.skill_detail_inputs.popularity.get_parent())
	await _capture("06a-field-popularity.png")
	app._show_assumptions()
	var options_scroll: ScrollContainer = app.modal_content.get_child(app.modal_content.get_child_count()-1)
	await _settle()
	options_scroll.ensure_control_visible(app.assumption_controls.field_dueling)
	await _capture("07-race-settings.png")
	app.modal.hide()
	app.roster[0].skills = ["900011"]
	app._apply_runner_edit()
	app._save_setup()
	if not ui_only:
		await app._start_race()
		if not app.engine.error.is_empty():
			push_error(app.engine.error)
			failed = true
		else:
			app.engine.step(27.0)
			app._process(0.0)
			await _capture("08-race.png")
	var file = FileAccess.open(destination.path_join("capture-info.json"),FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"utc":Time.get_datetime_string_from_system(true),"screenshots":screenshots,"viewport":[root.size.x,root.size.y],"note":"Actual application rendering; isolated test setup only; no personal saves loaded or changed."},"\t"))
		file.close()
	app.queue_free()
	await _settle()
	print("%s: %d UX screenshots" % ["FAIL" if failed else "PASS",screenshots.size()])
	quit(1 if failed else 0)

func _capture(filename: String) -> void:
	await _settle()
	if root.get_texture().get_image().save_png(destination.path_join(filename)) != OK: failed = true
	screenshots.append(filename)
	print("CAPTURE ",filename)
	if app.modal.visible and not Rect2(Vector2.ZERO,app.ui.size).encloses(app.modal.get_global_rect()):
		push_error("Review modal exceeds viewport: " + str(app.modal.get_global_rect()))
		failed = true

func _settle() -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
