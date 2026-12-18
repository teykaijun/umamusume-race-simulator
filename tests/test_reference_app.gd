extends SceneTree
## Exercises the new reference-engine UI using the real native runtime, without
## reading or writing personal setup files. Run with --touch-ui for Android layout.
const Main = preload("res://scripts/main.gd")
const RaceData = preload("res://scripts/race_data.gd")
const SetupStore = preload("res://scripts/setup_store.gd")
const SkillDataStore = preload("res://scripts/skill_data_store.gd")
var app
var checks: int = 0
var failures: int = 0
var captures: String = ""


func _initialize() -> void:
	call_deferred("_run")


func _expect(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)


func _run() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--test-size="):
			var dimensions: PackedStringArray = argument.trim_prefix("--test-size=").split("x")
			root.size = Vector2i(int(dimensions[0]), int(dimensions[1]))
		if argument.begins_with("--reference-capture-dir="):
			captures = argument.trim_prefix("--reference-capture-dir=")
	app = Main.new()
	SkillDataStore.initialize("user://app-update-tests-%d" % Time.get_ticks_usec())
	app.test_mode = true
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)
	await process_frame
	await process_frame
	_expect(ClassDB.class_exists("UmaJsRuntime"), "The reference engine must use a real native runtime")
	_expect(app.roster.size() == 9 and app.world._runners.size() == 9, "A fresh setup must show its nine editable field runners")
	# This suite exercises the original paired model; shared-field behavior has its own suite.
	app._set_field_size(2)
	_expect(app.roster.size() == 2 and app.world._runners.size() == 2, "Choosing two builds must keep the visible roster consistent")
	await _test_skill_updates()
	_test_star_switching()
	await _test_entry_values()
	await _test_assumptions()
	_test_raw_build_editor()
	await _test_catalogs()
	await _test_layout("catalog")
	app.modal.hide()
	await _test_real_race()
	await _test_layout("results")
	await _test_unsupported_inputs()
	await _test_batch_context()
	await _test_region_switch()
	app.queue_free()
	await process_frame
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	print("%s: %d reference application checks" % ["PASS" if failures == 0 else "FAIL", checks])
	quit(0 if failures == 0 else 1)

func _test_skill_updates() -> void:
	app._show_skill_updates()
	await _test_layout("skill updates")
	_expect("GLOBAL" in app.skill_updates_text.text, "Skill data details must identify their server")
	_expect("community" in app.skill_updates_text.text and "lag" in app.skill_updates_text.text, "Source freshness must not imply current official-game coverage")
	_expect(app.skill_updates.get_status("global").state == "idle", "Application tests must not start real network requests")
	var before: Dictionary = app._snapshot_setup()
	app.running = true
	app._on_skill_update_candidate("global", {"schema_version": 1, "region": "global", "source_revision": "f".repeat(40)})
	_expect(app.pending_skill_updates.has("global"), "An update arriving during a race must wait")
	_expect(app._snapshot_setup() == before, "Pending updates must not change the active setup or data")
	app.running = false
	app._apply_pending_skill_updates()
	_expect(app.pending_skill_updates.is_empty() and "not applied" in app.skill_update_notice.global, "An invalid candidate must be rejected after the comparison ends")
	_expect(app._snapshot_setup() == before, "Rejected updates must preserve the previous setup")
	app._restore_bundled_skill_data()
	app._on_skill_update_candidate("global", {"schema_version": 1, "region": "global", "source_revision": "f".repeat(40)})
	_expect(app.pending_skill_updates.is_empty() and "restored" in app.skill_update_notice.global, "A late download must not undo the user's rollback choice")
	app.skill_update_notice.clear()
	app._refresh_skill_update_ui()
	await _capture("skill-updates")
	app.modal.hide()


func _test_star_switching() -> void:
	var original: Dictionary = app._snapshot_setup()
	app.roster[0].outfit_id = "100201"
	app.roster[0].star_count = 3
	app.roster[1].outfit_id = "103201"
	app.roster[1].star_count = 1
	app._select_runner(0)
	app._select_runner(1)
	_expect(app.star_input.value == 1 and app.star_input.min_value == 1 and app.roster[1].star_count == 1, "Selecting a one-star build after a three-star outfit must display its actual stars")
	app._set_stars(2)
	_expect(app.roster[1].star_count == 2, "A lower-rarity outfit must remain editable after switching builds")
	app._restore_setup(original)
	app._select_runner(0)
	app._reset_race()


func _test_entry_values() -> void:
	var original: Dictionary = app._snapshot_setup()
	var tabs: TabContainer = app.runner_picker.get_parent().get_parent().get_parent()
	tabs.current_tab = 1
	await process_frame
	await process_frame
	for field in [app.star_input,app.unique_input]:
		var entry: LineEdit = field.get_line_edit()
		var font: Font = entry.get_theme_font("font")
		var text_width: float = font.get_string_size(entry.text,HORIZONTAL_ALIGNMENT_LEFT,-1,entry.get_theme_font_size("font_size")).x
		var padding: float = entry.get_theme_stylebox("normal").get_minimum_size().x
		_expect(text_width <= entry.size.x - padding, "Star and unique-level inputs must show their full labels and values without clipping")
	_expect("Wit" in _text(app.left_panel), "The Global build editor must use the game's Wit stat label")
	tabs.current_tab = 0
	app.sample_input.value = 75
	_expect(app.sample_input.value == 75 and app.sample_count == 75, "Sample counts must retain exact supported integer values rather than rounding to tens")
	app.roster[0].name = "W".repeat(64)
	app._load_runner_editor()
	_expect(app.name_input.text == app.roster[0].name, "The name editor must display the complete supported saved name")
	app._restore_setup(original)
	app._reset_race()


func _test_assumptions() -> void:
	var original: Dictionary = app._snapshot_setup()
	app._show_assumptions()
	var field: OptionButton = app.assumption_controls.num_umas
	_expect(field.item_count == 3, "Only the three reference-supported field sizes may be selectable")
	field.select(2)
	field.item_selected.emit(2)
	_expect(app.race_options.num_umas == 18 and app.race_options.order_max == 18, "Expanding a full-field rank range must include the whole selected field")
	app.assumption_controls.order_min.value = 17
	app.assumption_controls.order_max.value = 3
	_expect(app.race_options.order_min == 3 and app.race_options.order_max == 3, "Changing a rank bound must keep the range ordered")
	app.assumption_controls.order_max.value = 18
	field.select(0)
	field.item_selected.emit(0)
	_expect(app.race_options.order_max == 9 and app.assumption_controls.order_max.max_value == 9, "Reducing field size must update both the model and visible rank limits")
	var seen_keys: Array = []
	for key in ["sync_rng","skill_wisdom_check","rushed","lane_movement","field_spot_struggle","lead_competition","dueling"]:
		var check: CheckBox = app.assumption_controls[key]
		var before: Dictionary = app.race_options.duplicate(true)
		check.button_pressed = not check.button_pressed
		for changed_key in app.race_options:
			if app.race_options[changed_key] != before[changed_key]: seen_keys.append(changed_key)
	_expect(seen_keys == ["sync_rng","skill_wisdom_check","rushed","lane_movement","field_spot_struggle","lead_competition","dueling"], "Each assumption checkbox must update its own option")
	app.assumption_controls.position_keep.select(1)
	app.assumption_controls.position_keep.item_selected.emit(1)
	_expect(app.race_options.position_keep == "off" and app.engine.course.race_options.position_keep == "off", "Assumption changes must update the next race preview")
	await _test_layout("assumptions")
	await _capture("assumptions")
	app._restore_setup(original)
	app._reset_race()
	app.modal.hide()


func _test_raw_build_editor() -> void:
	app.stat_inputs.speed.value = 1234
	app.stat_inputs.stamina.value = 1467
	app._set_aptitude(0, "distance_aptitude")
	app._set_aptitude(2, "surface_aptitude")
	app._set_aptitude(1, "strategy_aptitude")
	app._set_mood(1)
	_expect(app.roster[0].speed == 1234 and app.engine.runners[0].stats.speed == 1234, "Raw speed over1200 must reach the bridge without UI conversion")
	_expect(app.roster[0].stamina == 1467, "Raw stamina must not be pre-adjusted")
	_expect(app.roster[0].distance_aptitude == "S" and app.roster[0].surface_aptitude == "B" and app.roster[0].strategy_aptitude == "A", "All three independent aptitude grades must survive editing")
	_expect(app.roster[0].mood == 1, "Good mood must map to the reference integer+1")
	app._select_outfit("100201")
	_expect(app.roster[0].outfit_id == "100201" and "100021" in app.roster[0].skills, "Selecting Silence Suzuka must equip her native unique ID")
	app.star_input.value = 1
	_expect(app.roster[0].star_count >= 3 and "100021" in app.roster[0].skills, "A naturally three-star outfit cannot lose its unique via an impossible star count")
	app.unique_input.value = 5
	_expect(app.roster[0].unique_level == 5, "Unique level must be retained in the native build payload")
	app._set_skill(true,"100011")
	_expect(not "100011" in app.roster[0].skills, "Other outfits' native uniques must be rejected")
	app._set_skill(true,"200352")
	app._set_skill(true,"200351")
	_expect("200351" in app.roster[0].skills and not "200352" in app.roster[0].skills, "Gold upgrade selection must replace its white skill")
	app._set_skill(true,"201011")
	app._set_skill(true,"201012")
	_expect(not "201011" in app.roster[0].skills and "201012" in app.roster[0].skills, "A build can learn only one version from the same debuff upgrade group")
	app._set_skill(true,"201082")
	_expect("201012" in app.roster[0].skills and "201082" in app.roster[0].skills, "Debuffs from distinct skill families must remain selectable together")
	app._set_skill(false,"201011")
	app._set_skill(false,"201012")
	app._set_skill(false,"201082")
	app._copy_build()
	_expect(app.roster[1].speed == 1234 and app.roster[1].skills == app.roster[0].skills and app.roster[1].id == 1, "Copy builds must preserve game data and the other runner identity")
	var saved: Dictionary = SetupStore.validate({"version":2,"region":app.region,"roster":app.roster,"course":app.course_index,"course_id":app.courses[app.course_index].id,"condition":app.condition,"seed":app.race_seed,"race_options":app.race_options,"sample_count":75},RaceData.default_roster(),app.courses)
	_expect(saved.roster == app.roster and saved.sample_count == 75, "Current UI builds and comparison count must round-trip through persistence")


func _test_catalogs() -> void:
	app._show_skill_picker()
	await process_frame
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.keycode = KEY_ESCAPE
	app._input(escape)
	_expect(not app.modal.visible, "Escape must close a catalog even while the search input has focus")
	_expect(not app.modal_backdrop.visible, "Closing a dialog must restore access to the main UI")
	app._show_skill_picker()
	_expect(app.modal_backdrop.visible and app.modal_backdrop.mouse_filter == Control.MOUSE_FILTER_STOP, "Open dialogs must block clicks into the underlying editor")
	var tab := InputEventKey.new()
	tab.pressed = true
	tab.keycode = KEY_TAB
	var confined: bool = true
	for index in range(80):
		tab.shift_pressed = index >= 40
		app._input(tab)
		confined = confined and app.modal.is_ancestor_of(root.gui_get_focus_owner())
	_expect(confined, "Tab and Shift+Tab must keep keyboard focus inside the current dialog")
	var race_key := InputEventKey.new()
	race_key.pressed = true
	race_key.keycode = KEY_SPACE
	app._unhandled_key_input(race_key)
	_expect(not app.preparing and not app.running, "Race shortcuts must not start a race behind an open catalog")
	app.catalog_search.text = "200351"
	app._refresh_catalog()
	await process_frame
	await process_frame
	var maestro: CheckBox = _find_checkbox(app.catalog_list,"200351")
	_expect(maestro != null and not maestro.disabled and maestro.button_pressed, "A real learned skill must be searchable by stable ID")
	_expect(maestro != null and "Swinging Maestro" in maestro.text, "Catalog must show the actual Global skill name")
	app.catalog_search.text = "202051"
	app._refresh_catalog()
	await process_frame
	var runaway: CheckBox = _find_checkbox(app.catalog_list,"202051")
	_expect(runaway != null and not runaway.disabled and "SHARED RACE ONLY" in _text(app.catalog_list), "A field-only skill is selectable with its mode limitation visible")
	app.catalog_search.text = "100631"
	app._refresh_catalog()
	await process_frame
	var unreleased: CheckBox = _find_checkbox(app.catalog_list,"100631")
	_expect(unreleased != null and unreleased.disabled, "Unreleased Global skills must be visibly disabled")
	app.catalog_search.text = ""
	app._refresh_catalog()
	await process_frame
	await process_frame
	_expect(app.catalog_list.get_child_count() <= 60, "Large catalogs must keep the visible result count bounded")
	await _capture("skill-picker")


func _test_real_race() -> void:
	var original: Dictionary = app._snapshot_setup("comparison")
	app._start_race(original)
	_expect(app.preparing, "Preparation must lock editing before yielding")
	app._new_seed()
	app._change_seed(77)
	app._change_condition(3)
	app._change_course(1)
	app._set_stat(1999,"speed")
	app._set_mood(4)
	app._set_aptitude(7)
	app._set_strategy(4)
	app._rename_runner("Changed during preparation")
	app._set_skill(false,"200351")
	app._select_outfit("103201")
	app._set_race_option("weather",4)
	app._set_sample_count(100)
	_expect(app._snapshot_setup("comparison") == original, "Preparation must reject seed, build, outfit, course and assumption edits")
	while app.preparing: await process_frame
	_expect(app.engine.error.is_empty(), "A valid real build must calculate successfully: " + str(app.engine.error))
	_expect(app.last_race_setup == original and app.engine.seed_value == original.seed, "Computed input and replay snapshot must describe the same seed and setup")
	_expect(app.running and app.race_started, "Native calculation must begin visual trace playback")
	if not app.engine.error.is_empty():
		return
	_expect(not app.stat_inputs.speed.editable, "Raw stats must lock while a trace is playing")
	_expect(_find_button(app.left_panel,"New seed").disabled and _find_button(app.left_panel,"Position & simulation settings").disabled, "Controls that cannot change a running comparison must visibly disable")
	var small_frame_start: float = app.engine.elapsed
	app._process(1.0 / 120.0)
	_expect(is_equal_approx(app.engine.elapsed-small_frame_start, app.playback / 120.0), "Visual playback must advance at render time without a 30 Hz controller gate")
	app._process(0.15)
	_expect(app.engine.elapsed > 0.0, "Reference trace must advance through the controller")
	app._toggle_race()
	var paused_at: float = app.engine.elapsed
	var paused_camera: Transform3D = app.world.camera.transform
	app._process(0.15)
	_expect(app.engine.elapsed == paused_at, "Pause must freeze reference playback")
	_expect(app.world.camera.transform.is_equal_approx(paused_camera), "A paused camera must not drift on continued render frames")
	var race_view_width: float = app.world._camera_safe_rect.size.x
	app._toggle_setup()
	_expect(app.world._camera_safe_rect.size.x < race_view_width, "Showing setup must reserve its actual width in camera composition")
	app._toggle_setup()
	app._toggle_race()
	app.engine.step(35.0)
	var source_states: Array = app.engine.runners.duplicate(true)
	app._process(0.0)
	app._refresh_hud()
	_expect(app.engine.runners == source_states, "Illustrative lane separation must never change source trace state")
	app.engine.runners[0].distance = 100.0
	app.engine.runners[1].distance = 100.0
	app._refresh_hud()
	_expect("LEVEL" in app.board_rows[0].button.text and "LEVEL" in app.board_rows[1].button.text, "Equal live distances must display level runners instead of two leaders")
	app.engine.runners[1].distance = 98.7
	app._refresh_hud()
	_expect("LEAD" in app.board_rows[0].button.text and "+1.3m" in app.board_rows[1].button.text, "A distinct live leader must retain the measured gap")
	for index in range(source_states.size()): app.engine.runners[index].distance = source_states[index].distance
	app._refresh_hud()
	var visual_a: Node3D = app.world._runners[0]
	var visual_b: Node3D = app.world._runners[1]
	var body_scale: float = maxf(visual_a.scale.x,visual_b.scale.x)
	_expect(visual_a.position.distance_to(visual_b.position) > 2.0*body_scale, "Identical build traces retain at least two runner units of display separation")
	var center_a: Vector3 = visual_a.position+Vector3.UP*1.5*body_scale
	var center_b: Vector3 = visual_b.position+Vector3.UP*1.5*body_scale
	var screen_a: Vector2 = app.world.camera.unproject_position(center_a)
	var screen_b: Vector2 = app.world.camera.unproject_position(center_b)
	var body_pixel_width: float = 2.0*screen_a.distance_to(app.world.camera.unproject_position(center_a+app.world.camera.global_basis.x*0.65*body_scale))
	_expect(screen_a.distance_to(screen_b)>body_pixel_width,"Identical paired builds remain visibly separated by more than a body width on screen")
	await _capture("race")
	var saved_distance: float = float(app.engine.runners[0].distance)
	app.engine.runners[0].distance = float(app.courses[app.course_index].distance) * 0.90
	app._refresh_hud()
	_expect("LATE RACE" in app.phase_label.text and not "SPURT" in app.phase_label.text, "Late-race distance label must not claim an unobserved final spurt")
	app.engine.runners[0].distance = saved_distance
	var steps: int = 0
	while not app.engine.finished and steps < 2000:
		app.engine.step(1.0)
		steps += 1
	app._process(0.0)
	_expect(app.engine.finished and app.last_results.size() == 2, "Reference comparison must finish with exactly two results")
	_expect(app.results_context.roster[0].speed == 1234 and app.results_context.roster[0].unique_level == 5, "Results must retain the exact source build inputs")
	_expect(app.modal.visible and app.stat_inputs.speed.editable, "Results must show and unlock future edits")
	var first_results: Array = app.last_results.duplicate(true)
	await app._start_race(app._snapshot_setup("comparison"))
	if app.engine.error.is_empty():
		while not app.engine.finished:
			app.engine.step(1.0)
		app._process(0.0)
		_expect(app.last_results == first_results, "Identical saved input and seed must reproduce native results exactly")
	await _capture("results")


func _test_unsupported_inputs() -> void:
	app.modal.hide()
	var original: Array = app.roster[0].skills.duplicate()
	var replay_setup: Dictionary = app.last_race_setup.duplicate(true)
	app.roster[0].skills = ["202051"]
	await app._start_race(app._snapshot_setup("comparison"))
	_expect(not app.engine.error.is_empty() and not app.running, "Unsupported effect input must produce an error instead of invented results")
	_expect(app.modal.visible and "needs attention" in _text(app.modal_content), "The native validation error must be visible in the UI")
	app.roster[0].skills = ["100631"]
	await app._start_race(app._snapshot_setup("comparison"))
	_expect(not app.engine.error.is_empty() and not app.running, "Unavailable Global skills must be rejected by the bridge even if injected into a saved build")
	_expect(app.last_race_setup == replay_setup, "Failed comparison attempts must not replace the last valid replay setup")
	app.roster[0].skills = original
	app.modal.hide()
	app._reset_race()


func _test_batch_context() -> void:
	var original: Dictionary = app._snapshot_setup()
	# Persistence accepts 64-character labels; results must retain and fit them.
	app._rename_runner("W".repeat(64))
	var longest: int = 0
	for index in range(app.courses.size()):
		if str(app.courses[index].name).length() > str(app.courses[longest].name).length(): longest = index
	app.course_picker.select(longest)
	app.course_picker.item_selected.emit(longest)
	app._set_sample_count(10)
	app._start_batch()
	var pending: Dictionary = app.pending_batch_context.duplicate(true)
	app._set_stat(2999,"speed")
	app._set_race_option("weather",4)
	app._set_sample_count(100)
	_expect(app._snapshot_setup("comparison") == pending, "A running batch must lock all input callbacks")
	await _finish_batch()
	_expect(app.batch_error.is_empty() and app.batch_results.size() == 2, "Supported UI assumptions must produce an actual native batch")
	var completed_inputs: Dictionary = app.batch_context.duplicate(true)
	completed_inputs.erase("metadata")
	_expect(completed_inputs == pending and app.latest_result_kind == "batch", "A completed batch must retain its exact input context")
	_expect(app.batch_context.metadata.get("data_revision") == app.batch_context.metadata.get("commit"), "A bundled-data batch must preserve both engine and data revision")
	await _test_layout("batch")
	await _capture("batch-results")
	var completed_context: Dictionary = app.batch_context.duplicate(true)
	var completed_results: Array = app.batch_results.duplicate(true)
	app.modal.hide()
	app._change_seed(777)
	app._set_sample_count(20)
	# Skill eligibility now fails before a worker starts. Exercise a native input
	# failure here to retain the pending/failed-worker context regression.
	app.roster[0].speed = 0
	app._start_batch()
	app._show_latest_results()
	_expect(app.batch_context == completed_context and app.batch_results == completed_results, "Pending batches must not relabel the previous completed outcomes")
	_expect("10 SAMPLES" in _text(app.modal_content) and "seed %d" % int(completed_context.seed) in _text(app.modal_content), "Reopening results during a new worker must show the old batch's seed and count")
	await _finish_batch()
	_expect(not app.batch_error.is_empty() and "needs attention" in _text(app.modal_content), "A failed batch must report its error immediately")
	app._show_latest_results()
	_expect(app.batch_context == completed_context and app.batch_results == completed_results and "Compare the difference" in _text(app.modal_content), "A failed attempt must preserve and reopen the last completed batch")
	app._set_sample_count(30)
	app._show_latest_results()
	_expect("10 SAMPLES" in _text(app.modal_content), "Editing the next batch size must not change a completed batch's displayed count")
	app._restore_setup(original)
	app._reset_race()
	app.modal.hide()


func _finish_batch() -> void:
	var started: int = Time.get_ticks_msec()
	while app.batch_running and Time.get_ticks_msec() - started < 15000:
		await create_timer(0.01).timeout
		app._process(0.0)
	_expect(not app.batch_running, "The native batch worker must complete without leaving the editor locked")


func _test_region_switch() -> void:
	var raw_speed: int = int(app.roster[0].speed)
	app._change_region(1)
	_expect(app.region == "jp" and app.courses[app.course_index].region == "jp", "Region changes must switch the actual course and data profile")
	_expect(app.roster[0].speed == raw_speed and app.roster[0].mood == 1, "Region changes must preserve raw trained stats and mood")
	app._show_results()
	_expect("GLOBAL" in _text(app.modal_content), "Single-result course context must identify the original data profile")
	_find_button(app.modal_content,"Accuracy & assumptions").pressed.emit()
	await process_frame
	_expect("Region/data: GLOBAL" in _text(app.modal_content), "Single-result accuracy details must retain their frozen profile after editing another region")
	app._show_batch_results()
	_expect("GLOBAL" in _text(app.modal_content), "Batch course context must identify the original data profile")
	_find_button(app.modal_content,"Accuracy & assumptions").pressed.emit()
	await process_frame
	_expect("Region/data: GLOBAL" in _text(app.modal_content), "Batch accuracy details must retain their frozen profile after editing another region")
	app._show_accuracy()
	_expect("Region/data: JP" in _text(app.modal_content), "Help accuracy details must still describe the current editor profile")
	app.roster[0].skills.append("100631")
	# Native Ikuno Dictus is still unavailable in the December Global data.
	app.roster[0].outfit_id = "106301"
	app._change_region(0)
	_expect("100631" in app.roster[0].skills and "kept" in app.status_label.text, "Region migration must preserve learned skills and visibly explain the review requirement")
	_expect(app.roster[0].outfit_id == "106301", "Switching profiles preserves entered outfits for review instead of losing the build")
	app._select_outfit("106301")
	_expect(app.roster[0].outfit_id == "106301" and "unavailable" in app.status_label.text, "Rejected unavailable outfit callbacks preserve the previously entered build")


func _test_layout(label: String) -> void:
	await process_frame
	await process_frame
	var viewport: Rect2 = Rect2(Vector2.ZERO,app.ui.size)
	var modal: Rect2 = app.modal.get_global_rect()
	_expect(viewport.encloses(modal), "The " + label + " dialog must fit the viewport")
	var left: Rect2 = app.left_panel.get_global_rect()
	_expect(left.size.x <= 365.0, "Long course names must not widen the setup panel")
	_expect(app.course_picker.size.x <= left.size.x, "The course menu must fit the setup panel")
	if label == "catalog":
		for child in app.catalog_list.get_children():
			var control: Control = child
			_expect(control.size.x <= modal.size.x - 24.0, "Long game skill names must fit the catalog width")
	if label == "batch":
		for child in app.modal_content.get_children():
			if child is ScrollContainer:
				for row in child.get_child(0).get_children():
					if row is HBoxContainer:
						_expect(row.size.x <= modal.size.x - 24.0, "Saved long build names must not widen result rows beyond the dialog")
	var footer: Rect2 = app.main_button.get_parent().get_parent().get_global_rect()
	_expect(viewport.encloses(footer), "Playback controls must fit desktop and mobile viewports")
	_expect(app.speed_picker.size.x >= 100.0, "Playback speed selection must show its text")
	if app.touch_layout:
		_expect(app.main_button.size.y >= 64 and app.course_picker.size.y >= 60, "Mobile controls must retain usable touch targets")
	print("REFERENCE LAYOUT ",label,": viewport=",app.ui.size," left=",left," modal=",modal)


func _find_checkbox(node: Node, skill_id: String) -> CheckBox:
	if node is CheckBox and skill_id in node.text:
		return node
	for child in node.get_children():
		var result: CheckBox = _find_checkbox(child,skill_id)
		if result != null:
			return result
	return null


func _find_button(node: Node, label: String) -> Button:
	if node is Button and node.text == label: return node
	for child in node.get_children():
		var result: Button = _find_button(child,label)
		if result != null: return result
	return null


func _text(node: Node) -> String:
	var result: String = str(node.text) + "\n" if node is Label else ""
	for child in node.get_children():
		result += _text(child)
	return result


func _capture(label: String) -> void:
	if captures.is_empty() or DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(captures)
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(captures.path_join(label + ".png"))
