extends SceneTree
## Uses isolated explicit paths and fresh Godot processes, never personal saves.
const Main = preload("res://scripts/main.gd")
const Store = preload("res://scripts/setup_store.gd")
const Data = preload("res://scripts/race_data.gd")
var checks: int = 0
var failures: int = 0
var path: String = ""
var phase: String = ""
var app

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool,message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--setup-test-path="): path = arg.trim_prefix("--setup-test-path=")
		if arg.begins_with("--phase="): phase = arg.trim_prefix("--phase=")
	if phase.is_empty():
		path = ProjectSettings.globalize_path("res://builds/test-reports/autosave-%d/setup.json" % Time.get_ticks_usec())
		for child_phase in ["write","read"]:
			var output: Array = []
			var result: int = OS.execute(OS.get_executable_path(),PackedStringArray(["--headless","--path",ProjectSettings.globalize_path("res://"),"--script","res://tests/test_setup_autosave.gd","--","--setup-test-path="+path,"--phase="+child_phase]),output,true)
			_expect(result == 0,"Fresh-process " + child_phase + " succeeds: " + str(output))
		await _test_editor_review()
		print("%s: %d autosave/restart/review checks" % ["PASS" if failures == 0 else "FAIL",checks])
		quit(0 if failures == 0 else 1)
		return
	app = Main.new()
	app.test_mode = true
	app.allow_test_persistence = true
	app.setup_storage_path = path
	app.audio_enabled = false
	root.add_child(app)
	await process_frame
	if phase == "write":
		app._set_field_size(18)
		app._select_runner(17)
		app._rename_runner("Last reserved Uma")
		app.roster[17].skills = ["future-skill-999"]
		app._set_skill_detail(321000,"fan_count")
		app._set_skill_detail(2,"team_id")
		app._set_skill_detail(7,"popularity")
		_type_number(app.stat_inputs.speed,"1876")
		app._set_field_size(9)
		app._select_runner(8)
		app._set_race_option("weather",3)
		app._change_condition(3)
		app._change_seed(99551)
		app.setup_tabs.current_tab = 1
		_type_number(app.stat_inputs.wisdom,"1432")
		# Closing immediately after typing must commit and save, without Enter.
		app._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
		return
	_expect(app.roster.size() == 9 and app.selected_runner == 8 and app.runner_picker.selected == 8 and app.setup_tabs.current_tab == 1,"Restart restores actual field, selected runner, visible picker and editor tab")
	_expect(app.roster[8].wisdom == 1432 and app.race_seed == 99551 and app.condition == "Heavy" and app.race_options.weather == 3,"Immediate close saves the final typed value and all race settings")
	_expect(app.field_roster_cache.size() == 18 and app.field_roster_cache[17].speed == 1876,"Runner switching commits text and preserves inactive roster entries")
	app._set_field_size(18)
	_expect(app.roster[17].name == "Last reserved Uma" and app.roster[17].skills == ["future-skill-999"] and app.roster[17].fan_count == 321000 and app.roster[17].team_id == 2 and app.roster[17].popularity == 7,"Re-expanding after restart restores exact saved skills and skill details")
	app._set_sample_count(75)
	await create_timer(0.7).timeout
	var saved: Dictionary = Store.read_saved(path,Data.default_roster(),Data.courses())
	_expect(saved.ok and saved.data.roster.size() == 18 and saved.data.sample_count == 75 and not app.setup_dirty,"Debounced autosave writes without a Save button")
	_expect(app.save_status_label.text == "Saved on this device","Saved status appears only after successful disk verification")
	_type_number(app.seed_input,"88117")
	app._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_expect(Store.read_saved(path,Data.default_roster(),Data.courses()).data.seed == 88117,"Mobile background notification flushes pending numeric text")
	var backup_data: Dictionary = Store._read_valid(path + ".bak",Data.default_roster(),Data.courses())
	var broken = FileAccess.open(path,FileAccess.WRITE)
	broken.store_string("{interrupted")
	broken.close()
	app.queue_free()
	await process_frame
	app = Main.new()
	app.test_mode = true
	app.allow_test_persistence = true
	app.setup_storage_path = path
	app.audio_enabled = false
	root.add_child(app)
	await process_frame
	_expect(app.loaded_backup and app.race_seed == backup_data.seed and app.save_status_label.text == "Recovered backup","Opening a corrupt setup visibly restores its valid backup")
	var blocked_path: String = path.get_base_dir().path_join("blocked-save")
	DirAccess.make_dir_absolute(blocked_path)
	app.setup_storage_path = blocked_path
	app._set_sample_count(76)
	_expect(not app._flush_setup() and app.setup_dirty and "Not saved" in app.save_status_label.text,"Save failure retains dirty edits and never displays Saved")
	app.allow_test_persistence = false
	print("%s: %d fresh-process autosave checks" % ["PASS" if failures == 0 else "FAIL",checks])
	quit(0 if failures == 0 else 1)

func _type_number(input: SpinBox,value: String) -> void:
	input.get_line_edit().text = value
	input.get_line_edit().text_changed.emit(value)

func _test_editor_review() -> void:
	app = Main.new()
	app.test_mode = true
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)
	await process_frame
	app.roster[0].skills = ["future-skill-999","100011"]
	app.roster[8].skills = ["100631"]
	var before: Array = app.roster.duplicate(true)
	await app._start_race()
	await process_frame
	await process_frame
	_expect(Rect2(Vector2.ZERO,app.ui.size).encloses(app.modal.get_global_rect()),"Multi-runner setup review stays inside the viewport")
	_expect(not app.running and not app.preparing and app.last_race_setup.is_empty(),"Known skill eligibility stops before generating a new race or replay")
	var issues: Array[Dictionary] = Data.setup_issues(app.roster,"global","field")
	_expect(issues.size() >= 3 and issues.any(func(row:Dictionary):return row.runner_index==8),"Review collects issues across the entire field, not only the first bad skill")
	_expect(app.roster == before,"Preflight preserves every entered skill ID")
	app._edit_review_issue(issues[0])
	_expect(app.selected_runner == 0 and app.catalog_selected and app.catalog_search.text == "future-skill-999","Review links select the right runner and selected skill")
	var unknown: CheckBox = null
	for row in app.catalog_list.get_children():
		for child in row.get_children():
			if child is CheckBox and "future-skill-999" in child.text: unknown = child
	_expect(unknown != null and unknown.button_pressed and not unknown.disabled,"Unknown learned IDs remain visible and removable in the skill editor")
	app.modal.hide()
	app._change_region(1)
	app._change_region(0)
	_expect(app.roster == before,"Switching profiles does not silently delete unknown or unavailable learned skills")
	_type_number(app.stat_inputs.speed,"1666")
	app._navigate_runner(1)
	_expect(app.roster[0].speed == 1666 and app.selected_runner == 1 and app.setup_tabs.current_tab == 1,"Persistent runner navigation commits the previous runner's last typed stat")
	_expect(app.race_options.field_dueling and not app.race_options.dueling and app._race_course().race_options.dueling,"Fresh shared fields enable dueling while paired comparisons keep their previous default")
	var legacy_options: Dictionary = Store.validate_race_options({"dueling":false})
	_expect(not legacy_options.field_dueling,"Existing explicit disabled dueling is preserved on setup migration")
	app.roster[1].skills = []
	app._load_runner_editor()
	_expect(app.skill_detail_box.visible and app.skill_detail_rows.popularity.visible,"Every opponent exposes popularity even without a popularity skill")
	_type_number(app.skill_detail_inputs.popularity,"8")
	app._navigate_runner(1)
	_expect(app.roster[1].popularity == 8,"Opponent popularity commits when navigating to another runner")
	app._select_runner(1)
	var favorite_skill: Dictionary = Data.skill_catalog().filter(func(skill:Dictionary): return bool(skill.available) and "popularity" in Data.skill_required_inputs(str(skill.id)))[0]
	app.roster[1].skills = [str(favorite_skill.id)]
	_expect(Data.setup_issues(app.roster,"global","field",app.race_options).any(func(issue:Dictionary): return issue.get("severity","") == "info" and "whole field" in str(issue.reason)),"Popularity skill review explains that opponents' ranks matter too")
	app.roster[1].skills = ["210061","210071"]
	app._load_runner_editor()
	_expect(app.skill_detail_box.visible and app.skill_detail_rows.training_wins.visible and app.skill_detail_rows.fan_count.visible,"Skill-specific inputs appear when the selected learned skills need them")
	var field_notes: Array[Dictionary] = Data.setup_issues([app.roster[1]],"global","field",app.race_options)
	_expect(not app._has_blocking_issues(field_notes) and field_notes.size() == 2,"Unentered training wins and fans are informative, not mistaken for unsupported effects")
	_expect(app._has_blocking_issues(Data.setup_issues([app.roster[1]],"global","comparison")),"Field-only skills are blocked specifically in paired comparisons")
	app.roster[1].skills = ["900011"]
	_expect(Data.setup_issues([app.roster[1]],"global","field").is_empty(),"Shooting Star is eligible in the updated shared field catalog")
	app.queue_free()
	await process_frame
