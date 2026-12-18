extends Node

const RaceData = preload("res://scripts/race_data.gd")
const RaceEngine = preload("res://scripts/race_engine.gd")
const RaceProgress = preload("res://scripts/race_progress.gd")
const RaceWorld = preload("res://scripts/race_world.gd")
const SetupStore = preload("res://scripts/setup_store.gd")
const ScenarioStore = preload("res://scripts/scenario_store.gd")
const UmaBuildStore = preload("res://scripts/uma_build_store.gd")
const BuildRating = preload("res://scripts/build_rating.gd")
const SkillDataStore = preload("res://scripts/skill_data_store.gd")
const SkillUpdateService = preload("res://scripts/skill_update_service.gd")
const VrmLibrary = preload("res://scripts/vrm_library.gd")
const INK = Color("172e38")
const MUTED = Color("82969b")
const ACCENT = Color("c9ef76")
const PAPER = Color("f1f5e9")
const PANEL = Color("172e38f5")
const STRATEGIES = ["Front Runner", "Pace Chaser", "Late Surger", "End Closer", "Fugitive"]
const GRADES = ["S","A","B","C","D","E","F","G"]

var engine = RaceEngine.new()
var world: Node3D
var roster: Array = []
var courses: Array = []
var course_index: int = 0
var condition: String = "Good"
var region: String = "global"
var race_options: Dictionary = SetupStore.default_race_options()
var batch_summary: Dictionary = {}
var batch_error: String = ""
var migration_notice: String = ""
var sample_count: int = 50
var preparing: bool = false
var race_seed: int = 2026
var running: bool = false
var paused: bool = false
var race_started: bool = false
var playback: float = 2.0
var ui_clock: float = 0.0
var focused_runner: int = 0
var selected_runner: int = 0
var loading_editor: bool = false
var camera_mode: int = 0
var audio_enabled: bool = true
var last_event_count: int = 0
var last_results: Array = []
var results_context: Dictionary = {}
var last_race_setup: Dictionary = {}
var batch_thread: Thread
var batch_engine = null
# A single race calculates on this worker so the UI keeps drawing (and Android
# does not report the app as unresponsive) while the reference bundle loads.
var race_thread: Thread
var race_worker_engine = null
var batch_running: bool = false
var batch_results: Array = []
var batch_context: Dictionary = {}
var pending_batch_context: Dictionary = {}
var latest_result_kind: String = "single"
var assumption_controls: Dictionary = {}
var capture_dir: String = ""
var smoke_test: bool = false
var test_mode: bool = false
var smoke_stage: int = 0
var smoke_timer: float = 0.0
var touch_layout: bool = OS.get_name() == "Android" or "--touch-ui" in OS.get_cmdline_user_args()

var ui: Control
var header_panel: PanelContainer
var footer_panel: PanelContainer
var left_panel: PanelContainer
var right_panel: PanelContainer
var modal: PanelContainer
var modal_backdrop: ColorRect
var modal_content: VBoxContainer
var course_picker: OptionButton
var condition_picker: OptionButton
var runner_picker: OptionButton
var field_size_picker: OptionButton
var field_roster_cache: Array = []
var strategy_picker: OptionButton
var name_input: LineEdit
var aptitude_picker: OptionButton
var aptitude_pickers: Dictionary = {}
var race_option_controls: Dictionary = {}
var region_picker: OptionButton
var outfit_button: Button
var model_button: Button
var star_input: SpinBox
var unique_input: SpinBox
var skills_button: Button
var selected_skills_label: Label
var compare_note: Label
var course_hint: Label
var catalog_list: VBoxContainer
var catalog_search: LineEdit
var catalog_count: Label
var catalog_selected: bool = false
var catalog_kind: String = "skill"
var sample_input: SpinBox
var mood_picker: OptionButton
var seed_input: SpinBox
var stat_inputs: Dictionary = {}
var skill_inputs: Dictionary = {}
var title_label: Label
var course_detail: Label
var clock_label: Label
var phase_label: Label
var status_label: Label
var feed_label: Label
var focus_label: Label
var main_button: Button
var replay_button: Button
var setup_button: Button
var camera_button: Button
var speed_picker: OptionButton
var batch_button: Button
var progress_bar
var board_rows: Array = []
var editor_controls: Array = []
var progress_text: Label
var sound_player: AudioStreamPlayer
var skill_updates: Node
var skill_updates_button: Button
var skill_updates_text: Label
var skill_updates_check: Button
var skill_updates_auto: CheckBox
var pending_skill_updates: Dictionary = {}
var skill_update_notice: Dictionary = {}
var held_skill_updates: Dictionary = {}
var setup_storage_path: String = "user://setup.json"
var allow_test_persistence: bool = false
var save_status_label: Label
var editor_identity_label: Label
var setup_tabs: TabContainer
var setup_timer: Timer
var setup_dirty: bool = false
var setup_ready: bool = false
var setup_save_error: String = ""
var loaded_setup_tab: int = 0
var pending_number_inputs: Dictionary = {}
var committing_inputs: bool = false
var setup_issues: Array[Dictionary] = []
var check_setup_button: Button
var skill_detail_inputs: Dictionary = {}
var skill_detail_rows: Dictionary = {}
var skill_detail_box: VBoxContainer
var loaded_backup: bool = false
var scenarios_directory: String = "user://scenarios"
var scenarios_button: Button
var scenario_name_input: LineEdit
var scenario_message_label: Label
var scenario_list: VBoxContainer
var scenario_name: String = ""
var scenario_dialog: FileDialog
var scenario_dialog_busy: bool = false
var uma_builds_directory: String = "user://uma-builds"
var uma_builds_button: Button
var uma_build_name_input: LineEdit
var uma_build_message_label: Label
var uma_build_list: VBoxContainer
var uma_build_name: String = ""
var build_rating_button: Button
var rating_game_input: LineEdit
var rating_message_label: Label

func _ready() -> void:
	if touch_layout:
		get_window().content_scale_size = Vector2i(1280,720)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			capture_dir = arg.trim_prefix("--capture-dir=")
		if arg == "--smoke-test":
			smoke_test = true
	if not smoke_test and not test_mode:
		SkillDataStore.initialize()
		for profile in ["global", "jp"]: RaceData.invalidate(profile)
	courses = RaceData.courses(region)
	roster = RaceData.default_field_roster(9,region)
	if _persistence_enabled():
		_load_saved()
	if field_roster_cache.is_empty(): field_roster_cache = roster.duplicate(true)
	world = RaceWorld.new()
	add_child(world)
	world.build_world(courses[course_index])
	world.set_roster(roster)
	_build_ui()
	sound_player = AudioStreamPlayer.new()
	sound_player.volume_db = -17
	add_child(sound_player)
	_reset_race()
	_load_runner_editor()
	_setup_skill_updates()
	_setup_autosave()
	setup_tabs.current_tab = loaded_setup_tab
	setup_ready = true
	_refresh_setup_review()
	if _persistence_enabled(): get_tree().auto_accept_quit = false
	if not migration_notice.is_empty(): status_label.text = migration_notice
	if not capture_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(capture_dir)
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_capture("01-paddock.png")
	if smoke_test:
		await _start_race()
		if not engine.error.is_empty():
			push_error("SMOKE: " + engine.error)
			get_tree().quit(1)
			return
		playback = 8.0
		speed_picker.select(3)
		print("SMOKE: race started with ", roster.size(), " runners")

func _process(delta: float) -> void:
	if running and not paused:
		# The solver already produced its 15 Hz trace. Sample its interpolation
		# at render time so high-refresh displays do not repeat 30 Hz poses.
		engine.step(minf(delta, 0.15) * playback)
		if engine.finished:
			_finish_race()
	if is_instance_valid(world):
		_sync_camera_safe_rect()
		world.update_race(engine.runners, engine.elapsed, delta * playback if running and not paused else delta)
	ui_clock += delta
	if ui_clock >= 0.12:
		ui_clock = 0.0
		_refresh_hud()
	if batch_running and batch_thread != null and not batch_thread.is_alive():
		var batch_output: Dictionary = batch_thread.wait_to_finish()
		batch_error = str(batch_output.get("error",""))
		var batch_cancelled: bool = batch_engine != null and batch_engine.is_cancelled()
		batch_thread = null
		batch_engine = null
		batch_running = false
		_set_editable(true)
		main_button.disabled = false
		replay_button.disabled = last_race_setup.is_empty()
		if batch_error.is_empty():
			batch_results = batch_output.get("results",[])
			batch_summary = batch_output.get("summary",{})
			batch_context = pending_batch_context
			batch_context["metadata"] = batch_output.get("metadata", {}).duplicate(true)
			latest_result_kind = "batch"
			_show_batch_results()
		elif batch_cancelled:
			batch_error = ""
			modal.hide()
			status_label.text = "Comparison cancelled. Your setup is unchanged."
		else:
			_show_simulation_error(batch_error)
		pending_batch_context = {}
	if not _editing_locked() and not pending_skill_updates.is_empty():
		_apply_pending_skill_updates()
	if smoke_test:
		smoke_timer += delta
		if smoke_stage == 0 and engine.elapsed > 35:
			smoke_stage = 1
			_capture("02-race.png")
			_cycle_camera()
		if smoke_stage == 1 and engine.elapsed > 50:
			smoke_stage = 2
			_capture("04-chase.png")
			_cycle_camera()
		if smoke_stage == 2 and engine.elapsed > 65:
			smoke_stage = 3
			_capture("05-track.png")
			_cycle_camera()
		if smoke_stage == 3 and engine.finished:
			smoke_stage = 4
			smoke_timer = 0.0
		if smoke_stage == 4 and smoke_timer > 1.0:
			_capture("03-results.png")
			print("SMOKE: finished; results=", last_results.size(), " elapsed=", engine.elapsed)
			get_tree().quit(0)

func _exit_tree() -> void:
	_flush_setup()
	# Interrupt running calculations so closing the app does not wait for them.
	_cancel_calculation()
	if batch_thread != null and batch_thread.is_started():
		batch_thread.wait_to_finish()
	batch_thread = null
	if race_thread != null and race_thread.is_started():
		race_thread.wait_to_finish()
	race_thread = null

## Cancels a race or paired batch that is still being calculated.
func _cancel_calculation() -> void:
	if race_worker_engine != null: race_worker_engine.cancel()
	if batch_engine != null: batch_engine.cancel()

func _add_cancel_button() -> void:
	var cancel_button = _button("Cancel calculation", _cancel_calculation)
	cancel_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	modal_content.add_child(cancel_button)

func _notification(what: int) -> void:
	if not setup_ready: return
	if what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_CLOSE_REQUEST]:
		var saved: bool = _flush_setup()
		if what == NOTIFICATION_WM_CLOSE_REQUEST and _persistence_enabled():
			if saved: get_tree().quit()
			else:
				_modal_heading("SETUP NOT SAVED","Your changes are still open.")
				var message = _label(setup_save_error + "\nRetry saving, or close without saving these changes.",17,PAPER)
				message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				modal_content.add_child(message)
				modal_content.add_child(_button("Retry save",func():
					if _flush_setup(): get_tree().quit()
				))
				modal_content.add_child(_button("Close without saving",func(): get_tree().quit()))

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if modal.visible:
			if event.keycode == KEY_ESCAPE: modal.hide()
			return
		var focus: Control = get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is SpinBox:
			return
		match event.keycode:
			KEY_SPACE: _toggle_race()
			KEY_C: _cycle_camera()
			KEY_R: _replay()
			KEY_ESCAPE:
				if running: _toggle_race()

func _input(event: InputEvent) -> void:
	if not is_instance_valid(modal) or not modal.visible: return
	if not event is InputEventKey or not event.pressed or event.echo: return
	if event.keycode == KEY_ESCAPE:
		modal.hide()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_TAB:
		var controls: Array[Control] = []
		_collect_dialog_focus(modal,controls)
		if not controls.is_empty():
			var index: int = controls.find(get_viewport().gui_get_focus_owner())
			index = posmod(index + (-1 if event.shift_pressed else 1),controls.size())
			controls[index].grab_focus()
		get_viewport().set_input_as_handled()

func _collect_dialog_focus(parent: Node, controls: Array[Control]) -> void:
	for child in parent.get_children():
		if child is Control and child.is_visible_in_tree() and child.focus_mode == Control.FOCUS_ALL:
			if not child is BaseButton or not child.disabled:
				controls.append(child)
		_collect_dialog_focus(child,controls)

func _box(color: Color, radius: int = 16, border: Color = Color.TRANSPARENT) -> StyleBoxFlat:
	var style = StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(16)
	if border.a > 0:
		style.border_color = border
		style.set_border_width_all(1)
	return style

func _label(text: String, size: int = 16, color: Color = PAPER) -> Label:
	var label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", maxi(size,14) if touch_layout else size)
	label.add_theme_color_override("font_color", color)
	return label

func _compact_box(color: Color, radius: int = 9, vertical: int = 8) -> StyleBoxFlat:
	var style: StyleBoxFlat = _box(color,radius)
	style.content_margin_top = vertical
	style.content_margin_bottom = vertical
	style.content_margin_left = 12
	style.content_margin_right = 12
	return style

func _bar_box(color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = _box(color,3)
	style.set_content_margin_all(0)
	return style

func _button(text: String, action: Callable, primary: bool = false) -> Button:
	var button = Button.new()
	button.text = text
	button.custom_minimum_size.y = 64 if touch_layout else 44
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_stylebox_override("normal", _compact_box(ACCENT if primary else Color("29434c"), 10))
	button.add_theme_stylebox_override("hover", _compact_box(Color("ddffaa") if primary else Color("3a5660"), 10))
	button.add_theme_stylebox_override("pressed", _compact_box(Color("a9d451") if primary else Color("46636b"), 10))
	button.add_theme_color_override("font_color", INK if primary else PAPER)
	button.add_theme_color_override("font_hover_color", INK if primary else Color.WHITE)
	# A navigation action may rebuild the modal that owns this button.
	# Finish dispatching the touch release before removing its target.
	button.pressed.connect(action, CONNECT_DEFERRED)
	return button

func _option(options: Array, selected: int, action: Callable) -> OptionButton:
	var option = OptionButton.new()
	option.fit_to_longest_item = false
	option.clip_text = true
	option.custom_minimum_size.y = 60 if touch_layout else 43
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for value in options: option.add_item(str(value))
	option.select(selected)
	option.item_selected.connect(action)
	return option

func _section(parent: VBoxContainer, text: String) -> void:
	var l = _label(text.to_upper(), 12, MUTED)
	l.custom_minimum_size.y = 26
	parent.add_child(l)

func _spacer(parent: Control) -> Control:
	var space = Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(space)
	return space

func _build_ui() -> void:
	var layer = CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	var theme = Theme.new()
	theme.default_font_size = 18 if touch_layout else 16
	theme.set_color("font_color", "Label", PAPER)
	theme.set_color("font_color", "OptionButton", PAPER)
	theme.set_color("font_color", "LineEdit", PAPER)
	theme.set_stylebox("normal", "OptionButton", _compact_box(Color("29434c"), 9))
	theme.set_stylebox("hover", "OptionButton", _compact_box(Color("3a5660"), 9))
	theme.set_stylebox("normal", "LineEdit", _compact_box(Color("223c46"), 8))
	theme.set_stylebox("focus", "LineEdit", _box(Color("2c4751"), 8, ACCENT))
	theme.set_stylebox("panel", "PopupMenu", _box(INK, 10))
	theme.set_color("font_color", "PopupMenu", PAPER)
	theme.set_color("font_hover_color", "PopupMenu", ACCENT)
	theme.set_stylebox("panel", "TabContainer", _box(Color.TRANSPARENT, 0))
	theme.set_stylebox("tab_selected", "TabContainer", _compact_box(Color("36504e"), 8))
	theme.set_stylebox("tab_unselected", "TabContainer", _compact_box(Color("203942"), 8))
	theme.set_color("font_selected_color", "TabContainer", ACCENT)
	theme.set_color("font_unselected_color", "TabContainer", MUTED)
	ui.theme = theme
	_build_header()
	_build_setup()
	_build_board()
	_build_footer()
	modal_backdrop = ColorRect.new()
	modal_backdrop.color = Color(0.015,0.035,0.045,0.32)
	modal_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	modal_backdrop.hide()
	ui.add_child(modal_backdrop)
	modal = PanelContainer.new()
	modal.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	modal.offset_left = -425
	modal.offset_right = 425
	modal.offset_top = -300
	modal.offset_bottom = 300
	modal.add_theme_stylebox_override("panel", _box(Color("142c36fc"), 22, Color("58716a")))
	ui.add_child(modal)
	modal_content = VBoxContainer.new()
	modal_content.add_theme_constant_override("separation", 14)
	modal.add_child(modal_content)
	modal.hide()
	modal.visibility_changed.connect(func(): modal_backdrop.visible = modal.visible)

func _build_header() -> void:
	var header = PanelContainer.new()
	header_panel = header
	header.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	header.offset_left = 20
	header.offset_right = -20
	header.offset_top = 18
	header.offset_bottom = 114 if touch_layout else 88
	header.add_theme_stylebox_override("panel", _box(PANEL, 16))
	ui.add_child(header)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	header.add_child(row)
	var logo = TextureRect.new()
	logo.texture = preload("res://assets/icon.svg")
	logo.custom_minimum_size = Vector2(44,44)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(logo)
	var branding = VBoxContainer.new()
	branding.add_theme_constant_override("separation", 0)
	branding.add_child(_label("UMA / RACE STUDIO", 21, PAPER))
	branding.add_child(_label("BUILD LAB   /   UMALATOR ENGINE", 10, ACCENT))
	row.add_child(branding)
	_spacer(row)
	var details = VBoxContainer.new()
	details.add_theme_constant_override("separation", 1)
	title_label = _label("TOKYO RACECOURSE", 18)
	course_detail = _label("TURF  /  2400 M  /  GOOD", 12, MUTED)
	details.add_child(title_label)
	details.add_child(course_detail)
	row.add_child(details)
	_spacer(row)
	var badge = _label("v0.8.4", 12, ACCENT)
	row.add_child(badge)
	skill_updates_button = _button("Skill data", _show_skill_updates)
	row.add_child(skill_updates_button)
	row.add_child(_button("?", _show_help))

func _build_setup() -> void:
	left_panel = PanelContainer.new()
	left_panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	left_panel.offset_left = 20
	left_panel.offset_right = 350
	left_panel.offset_top = 130 if touch_layout else 104
	left_panel.offset_bottom = -150 if touch_layout else -118
	left_panel.add_theme_stylebox_override("panel", _box(PANEL, 16))
	ui.add_child(left_panel)
	var stack = VBoxContainer.new()
	stack.add_theme_constant_override("separation", 8)
	left_panel.add_child(stack)
	var navigation := HBoxContainer.new()
	var previous_runner = _button("‹",_navigate_runner.bind(-1))
	previous_runner.custom_minimum_size = Vector2(44,44)
	navigation.add_child(previous_runner)
	editor_identity_label = _label("",16,ACCENT)
	editor_identity_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editor_identity_label.clip_text = true
	navigation.add_child(editor_identity_label)
	var next_runner = _button("›",_navigate_runner.bind(1))
	next_runner.custom_minimum_size = Vector2(44,44)
	navigation.add_child(next_runner)
	stack.add_child(navigation)
	scenarios_button = _button("Scenarios · Save / load", _show_scenarios)
	scenarios_button.custom_minimum_size.y = 44
	stack.add_child(scenarios_button)
	editor_controls.append(scenarios_button)
	var tabs = TabContainer.new()
	setup_tabs = tabs
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(tabs)
	tabs.tab_changed.connect(func(_index:int): _mark_setup_dirty())
	var race_scroll = ScrollContainer.new()
	race_scroll.name = "RACE"
	race_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(race_scroll)
	var race = VBoxContainer.new()
	race.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	race.add_theme_constant_override("separation", 8)
	race_scroll.add_child(race)
	_section(race, "01 / Game profile")
	region_picker = _option(["Global / English", "Japanese"],0 if region == "global" else 1,_change_region)
	race.add_child(region_picker)
	editor_controls.append(region_picker)
	_section(race, "02 / Course")
	var names: Array = []
	for course in courses: names.append(str(course.name))
	course_picker = _option(names, course_index, _change_course)
	race.add_child(course_picker)
	editor_controls.append(course_picker)
	course_hint = _label("Course sections match the race data.\nBend shapes and venue are reconstructed.", 13, MUTED)
	course_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	race.add_child(course_hint)
	_section(race, "03 / Race conditions")
	condition_picker = _option(["Good", "Yielding", "Soft", "Heavy"], ["Good", "Yielding", "Soft", "Heavy"].find(condition), _change_condition)
	race.add_child(condition_picker)
	editor_controls.append(condition_picker)
	_add_race_option(race,"weather",["Sunny","Cloudy","Rainy","Snowy"],1)
	_add_race_option(race,"season",["Spring","Summer","Autumn","Winter","Cherry blossom"],1)
	_add_race_option(race,"time",["Time unspecified","Morning","Midday","Evening","Night"],0)
	var grade_picker = _option(["Field grade · G1","Field grade · G2","Field grade · G3","Field grade · Open","Field grade · Pre-Open","Field grade · Maiden","Field grade · Debut","Field grade · Daily"],SetupStore.RACE_GRADES.find(int(race_options.field_grade)),func(index:int): _set_race_option("field_grade",SetupStore.RACE_GRADES[index]))
	race.add_child(grade_picker)
	race_option_controls["field_grade"] = {"control": grade_picker}
	editor_controls.append(grade_picker)
	_section(race, "04 / Actual race field")
	var sizes: Array = []
	for size in SetupStore.ACTUAL_FIELD_SIZES: sizes.append("%d editable runners" % size)
	field_size_picker = _option(sizes,SetupStore.ACTUAL_FIELD_SIZES.find(roster.size()),func(index:int): _set_field_size(SetupStore.ACTUAL_FIELD_SIZES[index]))
	race.add_child(field_size_picker)
	editor_controls.append(field_size_picker)
	var field_note = _label("Start race runs the listed builds together on either server. Edit the example opponents to match the field you want to test.",12,MUTED)
	field_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	race.add_child(field_note)
	_section(race, "05 / Paired comparison settings")
	var assumptions_button = _button("Position & simulation settings",_show_assumptions)
	race.add_child(assumptions_button)
	editor_controls.append(assumptions_button)
	var assumption_note = _label("Compare builds tests runners 01 and 02 using the original paired model. Its rank conditions use an assumed range.",12,MUTED)
	assumption_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	race.add_child(assumption_note)
	_section(race, "06 / Random seed")
	seed_input = SpinBox.new()
	seed_input.min_value = 1
	seed_input.max_value = 999999999
	seed_input.value = race_seed
	seed_input.custom_minimum_size.y = 60 if touch_layout else 44
	seed_input.value_changed.connect(_change_seed)
	_track_number_input(seed_input)
	race.add_child(seed_input)
	editor_controls.append(seed_input)
	race.add_child(_label("Same seed + setup = the same race.", 12, MUTED))
	var seed_row = HBoxContainer.new()
	var new_seed_button = _button("New seed", _new_seed)
	seed_row.add_child(new_seed_button)
	editor_controls.append(new_seed_button)
	var save_now = _button("Save now", _save_setup)
	save_now.tooltip_text = "Save the current working setup. Open Scenarios to keep separate named JSON copies."
	seed_row.add_child(save_now)
	race.add_child(seed_row)
	_section(race, "07 / Compare runners 01 and 02")
	sample_input = SpinBox.new()
	sample_input.min_value = 10
	sample_input.max_value = 1000
	sample_input.step = 1
	sample_input.value = sample_count
	sample_input.custom_minimum_size.y = 60 if touch_layout else 44
	sample_input.value_changed.connect(_set_sample_count)
	_track_number_input(sample_input)
	race.add_child(sample_input)
	editor_controls.append(sample_input)
	batch_button = _button("Compare builds", _start_batch)
	race.add_child(batch_button)
	race.add_child(_label("Mean time, margins and sample outcomes.", 12, MUTED))
	var note = _label("Pinned community engine / GPL-3.0.\nSome activation conditions are estimated.\nSee Accuracy & assumptions in Help.", 12, MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	race.add_child(note)
	var runner_scroll = ScrollContainer.new()
	runner_scroll.name = "BUILDS"
	runner_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(runner_scroll)
	var runner_box = VBoxContainer.new()
	runner_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	runner_box.add_theme_constant_override("separation", 7)
	runner_scroll.add_child(runner_box)
	_section(runner_box, "01 / Select runner")
	var runner_names: Array = []
	for r in roster: runner_names.append("%02d  %s" % [int(r.id)+1, r.name])
	runner_picker = _option(runner_names, selected_runner, _select_runner)
	runner_box.add_child(runner_picker)
	uma_builds_button = _button("Saved Uma builds · Save / load", _open_uma_builds)
	uma_builds_button.custom_minimum_size.y = 44
	runner_box.add_child(uma_builds_button)
	editor_controls.append(uma_builds_button)
	build_rating_button = _button("Grade & rating", _show_build_rating)
	build_rating_button.custom_minimum_size.y = 44
	build_rating_button.add_theme_font_size_override("font_size", 16)
	runner_box.add_child(build_rating_button)
	editor_controls.append(build_rating_button)
	name_input = LineEdit.new()
	name_input.max_length = 64
	name_input.custom_minimum_size.y = 60 if touch_layout else 42
	name_input.text_changed.connect(_rename_runner)
	runner_box.add_child(name_input)
	editor_controls.append(name_input)
	outfit_button = _button("Choose character / outfit",_show_outfit_picker)
	runner_box.add_child(outfit_button)
	editor_controls.append(outfit_button)
	model_button = _button("Look · Built-in runner",_show_model_picker)
	model_button.tooltip_text = "Choose the 3D character model for this runner. Appearance never changes the race."
	runner_box.add_child(model_button)
	editor_controls.append(model_button)
	var identity_row = VBoxContainer.new()
	star_input = _number_input(1,5,3)
	star_input.prefix = "Stars "
	star_input.value_changed.connect(_set_stars)
	unique_input = _number_input(1,6,1)
	unique_input.prefix = "Unique lv "
	unique_input.value_changed.connect(_set_unique_level)
	identity_row.add_child(star_input)
	identity_row.add_child(unique_input)
	runner_box.add_child(identity_row)
	editor_controls.append(star_input)
	editor_controls.append(unique_input)
	strategy_picker = _option(STRATEGIES, 0, _set_strategy)
	runner_box.add_child(strategy_picker)
	editor_controls.append(strategy_picker)
	_section(runner_box, "02 / Stats shown in your game")
	for key in ["speed", "stamina", "power", "guts", "wisdom"]:
		var row = HBoxContainer.new()
		var label = _label("Wit" if key == "wisdom" else str(key).capitalize(), 14)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var input = SpinBox.new()
		input.min_value = 1
		input.max_value = 3000
		input.step = 1
		input.custom_minimum_size = Vector2(134, 56 if touch_layout else 38)
		input.value_changed.connect(_set_stat.bind(key))
		_track_number_input(input)
		row.add_child(input)
		stat_inputs[key] = input
		editor_controls.append(input)
		runner_box.add_child(row)
	_section(runner_box, "03 / Aptitude & mood")
	for field in ["surface_aptitude","distance_aptitude","strategy_aptitude"]:
		var grade_names: Array = []
		for grade in GRADES: grade_names.append(str(field).trim_suffix("_aptitude").capitalize() + "  " + grade)
		var picker = _option(grade_names,1,_set_aptitude.bind(field))
		aptitude_pickers[field] = picker
		runner_box.add_child(picker)
		editor_controls.append(picker)
	aptitude_picker = aptitude_pickers.distance_aptitude
	mood_picker = _option(["Great mood", "Good mood", "Normal mood", "Poor mood", "Awful mood"], 2, _set_mood)
	runner_box.add_child(mood_picker)
	editor_controls.append(mood_picker)
	_section(runner_box, "04 / Skills")
	skills_button = _button("Search game skills",_show_skill_picker)
	runner_box.add_child(skills_button)
	editor_controls.append(skills_button)
	selected_skills_label = _label("No skills selected",13,MUTED)
	selected_skills_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	runner_box.add_child(selected_skills_label)
	var team = _number_input(0,18,0)
	team.prefix = "Team "
	team.tooltip_text = "0 = free-for-all. Runners with the same positive team number are allies."
	team.value_changed.connect(_set_skill_detail.bind("team_id"))
	skill_detail_inputs.team_id = team
	editor_controls.append(team)
	runner_box.add_child(team)
	var team_hint = _label("Team 0: free-for-all; Unity uses your own stat. Matching positive numbers: allies.",12,MUTED)
	team_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	runner_box.add_child(team_hint)
	skill_detail_box = VBoxContainer.new()
	runner_box.add_child(skill_detail_box)
	_section(skill_detail_box,"Skill details")
	for key in ["training_wins","fan_count","popularity","arc_potential","legendary_inn","team_rank_s","performance_levels"]:
		var detail_row := VBoxContainer.new()
		detail_row.add_child(_label({"training_wins":"Training wins","fan_count":"Fan count","popularity":"Popularity","arc_potential":"L’Arc total Global Potential level","legendary_inn":"Legendary inn reached (0 = no, 1 = yes)","team_rank_s":"Career team rank S or higher (0 = no, 1 = yes)","performance_levels":"Total Career performance level"}[key],14))
		var detail = _number_input(1 if key == "popularity" else 0,{"training_wins":999,"fan_count":1000000000,"popularity":18,"arc_potential":100,"legendary_inn":1,"team_rank_s":1,"performance_levels":999}[key],1 if key == "popularity" else 0)
		detail.tooltip_text = "Popularity defaults to 1. Enter each runner's actual pre-race rank across the whole field; favorite-dependent skills can read opponents' ranks too." if key == "popularity" else "0 / not entered. Used only by selected skills that depend on this value."
		detail.value_changed.connect(_set_skill_detail.bind(key))
		detail_row.add_child(detail)
		if key == "popularity":
			var popularity_hint = _label("1 = favorite. Set each runner's rank across the whole field, including opponents without popularity skills.",12,MUTED)
			popularity_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			detail_row.add_child(popularity_hint)
		skill_detail_box.add_child(detail_row)
		skill_detail_inputs[key] = detail
		skill_detail_rows[key] = detail_row
		editor_controls.append(detail)
	var copy_button = _button("Copy build to another runner",_copy_build)
	runner_box.add_child(copy_button)
	editor_controls.append(copy_button)
	status_label = _label("Ready when you are.", 12, ACCENT)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.max_lines_visible = 1 if touch_layout else 2
	stack.add_child(status_label)
	var save_row := HBoxContainer.new()
	save_status_label = _label("Autosave ready",12,MUTED)
	save_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_status_label.clip_text = true
	save_row.add_child(save_status_label)
	check_setup_button = _button("Check setup",_show_setup_review)
	check_setup_button.custom_minimum_size.y = 44
	check_setup_button.add_theme_font_size_override("font_size",14)
	save_row.add_child(check_setup_button)
	stack.add_child(save_row)

func _build_board() -> void:
	right_panel = PanelContainer.new()
	right_panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	right_panel.offset_left = -288
	right_panel.offset_right = -20
	right_panel.offset_top = 130 if touch_layout else 104
	right_panel.offset_bottom = -150 if touch_layout else -118
	right_panel.add_theme_stylebox_override("panel", _box(PANEL, 16))
	ui.add_child(right_panel)
	var stack = VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 8)
	right_panel.add_child(stack)
	var live_row = HBoxContainer.new()
	live_row.add_child(_label("●  RACE FIELD", 13, ACCENT))
	_spacer(live_row)
	stack.add_child(live_row)
	clock_label = _label("00:00.00", 35)
	stack.add_child(clock_label)
	phase_label = _label("PADDOCK / READY", 12, MUTED)
	stack.add_child(phase_label)
	focus_label = _label("SELECTED / ", 12, ACCENT)
	focus_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	focus_label.max_lines_visible = 3
	stack.add_child(focus_label)
	var rank_scroll := ScrollContainer.new()
	rank_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rank_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rank_scroll.custom_minimum_size.y = 110
	stack.add_child(rank_scroll)
	var ranks := VBoxContainer.new()
	ranks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ranks.add_theme_constant_override("separation",6)
	rank_scroll.add_child(ranks)
	for i in range(roster.size()):
		var row = VBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		var button = Button.new()
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 60 if touch_layout else 50
		button.add_theme_font_size_override("font_size", 14)
		button.add_theme_stylebox_override("normal", _compact_box(Color("24414a"), 7, 6))
		button.add_theme_stylebox_override("hover", _compact_box(Color("36545c"), 7, 6))
		button.pressed.connect(_focus_position.bind(i))
		row.add_child(button)
		var energy = ProgressBar.new()
		energy.custom_minimum_size.y = 4
		energy.show_percentage = false
		energy.max_value = 1
		energy.add_theme_stylebox_override("background", _bar_box(Color("334b54")))
		energy.add_theme_stylebox_override("fill", _bar_box(ACCENT))
		row.add_child(energy)
		ranks.add_child(row)
		board_rows.append({"button": button, "energy": energy})
	if not touch_layout: _section(stack, "Race radio")
	feed_label = _label("The field is ready.\nTap any runner to follow their race.", 13, MUTED)
	feed_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feed_label.max_lines_visible = 2 if touch_layout else 4
	stack.add_child(feed_label)
	compare_note = _label("Shared field interaction model.\nThe 3D oval is illustrative.\nSee Accuracy & assumptions in Help.",12,MUTED)
	compare_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	compare_note.max_lines_visible = 1 if touch_layout else -1
	stack.add_child(compare_note)

func _build_footer() -> void:
	var footer = PanelContainer.new()
	footer_panel = footer
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_left = 20
	footer.offset_right = -20
	footer.offset_top = -134 if touch_layout else -102
	footer.offset_bottom = -18
	footer.add_theme_stylebox_override("panel", _box(PANEL, 16))
	ui.add_child(footer)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	footer.add_child(row)
	main_button = _button("START RACE  >", _toggle_race, true)
	main_button.custom_minimum_size.x = 164
	row.add_child(main_button)
	replay_button = _button("Replay", _replay)
	replay_button.disabled = true
	row.add_child(replay_button)
	speed_picker = _option(["1× speed", "2× speed", "4× speed", "8× speed"], 1, _set_playback)
	speed_picker.custom_minimum_size.x = 134 if touch_layout else 120
	speed_picker.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	row.add_child(speed_picker)
	camera_button = _button("Broadcast  /  C", _cycle_camera)
	row.add_child(camera_button)
	setup_button = _button("Hide setup", _toggle_setup)
	row.add_child(setup_button)
	var distance_box = VBoxContainer.new()
	distance_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	distance_box.add_theme_constant_override("separation", 4)
	progress_text = _label("0 / 2400 m", 13)
	distance_box.add_child(progress_text)
	progress_bar = RaceProgress.new()
	distance_box.add_child(progress_bar)
	row.add_child(distance_box)
	row.add_child(_button("Results", _show_latest_results))

func _reset_race() -> void:
	engine.preview(roster, _race_course(), condition, race_seed)
	running = false
	paused = false
	race_started = false
	last_event_count = 0
	main_button.text = "START RACE  >"
	_rebuild_track_info()
	_refresh_hud()
	if is_instance_valid(world): world.update_race(engine.runners,engine.elapsed,0.0)
	_mark_setup_dirty()
	_refresh_setup_review()

func _race_course() -> Dictionary:
	var result: Dictionary = courses[course_index].duplicate(true)
	result.region = region
	result.upstream_id = str(result.get("upstream_id",result.id))
	result.race_options = race_options.duplicate(true)
	result.race_options.simulation_mode = "field"
	result.race_options.grade = int(race_options.get("field_grade",100))
	result.race_options.dueling = bool(race_options.get("field_dueling",race_options.dueling))
	result.race_options.erase("field_dueling")
	result.race_options.num_umas = roster.size()
	result.race_options.order_min = 1
	result.race_options.order_max = roster.size()
	return result

func _rebuild_track_info() -> void:
	var course: Dictionary = courses[course_index]
	title_label.text = str(course.name).to_upper().left(40)
	title_label.tooltip_text = str(course.name)
	course_detail.text = "%s  /  %d M  /  %s" % [str(course.surface).to_upper(), course.distance, condition.to_upper()]
	var course_warnings: Array = course.get("warnings",[])
	course_hint.text = "Course sections match the race data.\nBend shapes and venue are reconstructed." if course_warnings.is_empty() else "\n".join(PackedStringArray(course_warnings))
	course_hint.add_theme_color_override("font_color",MUTED if course_warnings.is_empty() else Color("ffc275"))

func _toggle_race() -> void:
	if batch_running or preparing: return
	if not race_started or engine.finished:
		_start_race()
	else:
		paused = not paused
		main_button.text = "RESUME  >" if paused else "PAUSE  II"

func _start_race(replay_setup: Dictionary = {}) -> void:
	if batch_running or preparing: return
	_commit_pending_inputs()
	_flush_setup()
	var requested_region: String = str(replay_setup.get("region",region))
	var requested_mode: String = str(replay_setup.get("simulation_mode","field"))
	var review_roster: Array = replay_setup.get("roster",roster)
	var issues: Array[Dictionary] = RaceData.setup_issues(review_roster,requested_region,requested_mode,replay_setup.get("race_options",race_options))
	if replay_setup.is_empty() and _has_blocking_issues(issues):
		engine.error = "This setup needs attention before it can run."
		_show_setup_review(requested_mode,issues)
		return
	_reset_race()
	var setup: Dictionary = _snapshot_setup() if replay_setup.is_empty() else replay_setup.duplicate(true)
	preparing = true
	_set_editable(false)
	main_button.disabled = true
	_modal_heading("UMALATOR ENGINE", "Calculating the shared race…" if str(setup.get("simulation_mode","field")) == "field" else "Calculating your comparison…")
	modal_content.add_child(_label("Applying game stats, skill conditions and course data.",17,MUTED))
	_add_cancel_button()
	# Publish the worker before yielding so Cancel works from the first frame.
	var worker_engine = RaceEngine.new()
	worker_engine.skill_data_override = setup.get("skill_data", {}).duplicate(true)
	var roster_copy: Array = setup.roster.duplicate(true)
	var course_copy: Dictionary = setup.course.duplicate(true)
	var condition_copy: String = str(setup.condition)
	var seed_copy: int = int(setup.seed)
	var worker := Thread.new()
	race_worker_engine = worker_engine
	race_thread = worker
	await get_tree().process_frame
	if race_thread != worker: return
	if worker.start(func(): worker_engine.setup(roster_copy,course_copy,condition_copy,seed_copy)) != OK:
		worker_engine.error = "Could not start the race worker. Try again."
	else:
		while worker.is_alive():
			await get_tree().process_frame
		# _exit_tree may already have joined the worker while the app closed.
		if race_thread != worker: return
		worker.wait_to_finish()
	race_thread = null
	race_worker_engine = null
	preparing = false
	main_button.disabled = false
	if worker_engine.is_cancelled():
		_set_editable(true)
		modal.hide()
		status_label.text = "Race calculation cancelled. Your setup is unchanged."
		return
	engine = worker_engine
	if not engine.error.is_empty():
		_set_editable(true)
		_show_simulation_error(engine.error)
		return
	last_race_setup = setup
	modal.hide()
	running = true
	race_started = true
	main_button.text = "PAUSE  II"
	replay_button.disabled = false
	_set_editable(false)
	left_panel.hide()
	setup_button.text = "Show setup"
	status_label.text = "Shared field race. Replay uses the same seed and opponents." if str(engine.metadata.get("mode","comparison")) == "field" else "Paired comparison replay."
	_tone(660, 0.15)

func _finish_race() -> void:
	running = false
	paused = false
	last_results = engine.get_results()
	results_context = last_race_setup.duplicate(true)
	results_context["margin"] = engine.margin
	results_context["metadata"] = engine.metadata.duplicate(true)
	results_context["skill_events"] = []
	for event in engine._all_events:
		if event.has("skill_id"): results_context.skill_events.append(event.duplicate(true))
	latest_result_kind = "single"
	main_button.text = "RACE AGAIN  >"
	_set_editable(true)
	status_label.text = "Race complete. Adjust your field or replay."
	_tone(880, 0.32)
	_refresh_hud()
	_show_results()

func _replay() -> void:
	if batch_running or preparing: return
	if not last_race_setup.is_empty(): _restore_setup(last_race_setup)
	_start_race(last_race_setup)

func _snapshot_setup(mode: String = "field") -> Dictionary:
	var selected_course: Dictionary = _race_course()
	if mode == "comparison":
		selected_course.race_options = race_options.duplicate(true)
		selected_course.race_options.simulation_mode = "comparison"
		selected_course.race_options.erase("field_dueling")
		if not int(selected_course.race_options.num_umas) in SetupStore.FIELD_SIZES: selected_course.race_options.num_umas = 9
	return {"simulation_mode":mode,"roster":(roster.slice(0,2) if mode == "comparison" else roster).duplicate(true),"course":selected_course,"course_index":course_index,"seed":race_seed,"condition":condition,"region":region,"race_options":race_options.duplicate(true),"sample_count":sample_count,"skill_data":SkillDataStore.pack_for(region)}

func _editing_locked() -> bool:
	return running or batch_running or preparing or scenario_dialog_busy

func _replay_result() -> void:
	if batch_running or preparing or results_context.is_empty(): return
	_restore_setup(results_context)
	_start_race(results_context)

func _restore_setup(snapshot: Dictionary) -> void:
	_commit_pending_inputs()
	region = str(snapshot.get("region","global"))
	courses = RaceData.courses(region)
	_refresh_course_picker()
	region_picker.select(0 if region == "global" else 1)
	roster = snapshot.roster.duplicate(true)
	selected_runner = mini(selected_runner,roster.size()-1)
	focused_runner = int(roster[selected_runner].id)
	course_index = int(snapshot.course_index)
	race_options = snapshot.get("race_options",race_options).duplicate(true)
	condition = str(snapshot.condition)
	race_seed = int(snapshot.seed)
	sample_count = int(snapshot.get("sample_count",sample_count))
	course_picker.select(course_index)
	condition_picker.select(["Good","Yielding","Soft","Heavy"].find(condition))
	seed_input.set_value_no_signal(race_seed)
	sample_input.set_value_no_signal(sample_count)
	_sync_race_options()
	_refresh_roster_controls()
	_load_runner_editor()
	world.build_world(courses[course_index])
	world.set_roster(roster)
	world.set_camera_mode(camera_mode)
	world.set_focus(focused_runner)
	_mark_setup_dirty()
	_refresh_setup_review()

func _set_editable(enabled: bool) -> void:
	for control in editor_controls:
		if control is SpinBox or control is LineEdit: control.editable = enabled
		elif control is BaseButton: control.disabled = not enabled
	batch_button.disabled = not enabled or batch_running

func _refresh_hud() -> void:
	clock_label.text = _format_time(engine.elapsed)
	var order: Array = engine.get_order()
	var leading_distance: float = float(order[0].distance) if not order.is_empty() else 0.0
	var level_leaders: int = 0
	for runner in order:
		if float(runner.finish_time) < 0.0 and leading_distance - float(runner.distance) <= 0.1:
			level_leaders += 1
	var total: float = float(courses[course_index].distance)
	var field_mode: bool = str(engine.metadata.get("mode",engine.course.get("race_options",{}).get("simulation_mode","comparison"))) == "field"
	progress_bar.set_race_progress(leading_distance,total,race_started)
	progress_text.text = "%d / %d m" % [mini(int(leading_distance),int(total)), int(total)]
	var phase: String = progress_bar.current_phase_name()
	phase_label.text = "FINISH / CLASSIFIED" if engine.finished else ("PADDOCK / READY" if not race_started else ("PAUSED / " if paused else "LIVE / ") + phase)
	for i in range(mini(order.size(),board_rows.size())):
		var r: Dictionary = order[i]
		var gap: float = maxf(0.0, leading_distance - float(r.distance))
		var suffix: String = "  +%.1fm" % gap if gap > 0.1 else ("  LEVEL" if level_leaders > 1 else "  LEAD")
		if not race_started: suffix = ""
		if float(r.finish_time) >= 0: suffix = "  " + _format_time(float(r.finish_time))
		board_rows[i].button.text = "%d  #%02d %s%s" % [int(r.get("position",i+1)),int(r.id)+1,str(r.name).left(10),suffix]
		board_rows[i].button.tooltip_text = "#%02d %s" % [int(r.id)+1,r.name]
		var build_rating: Dictionary = BuildRating.calculate(roster[clampi(int(r.id), 0, roster.size() - 1)], region)
		board_rows[i].button.tooltip_text += "\n" + str(build_rating.text) + "\n" + str(build_rating.tooltip)
		if not race_started or engine.finished: board_rows[i].button.text += "\n" + str(build_rating.text)
		if field_mode and race_started and float(r.finish_time) < 0.0: board_rows[i].button.text += "\n" + _runner_status(r)
		board_rows[i].button.add_theme_color_override("font_color", Color(str(r.color)))
		board_rows[i].energy.value = float(r.energy)
		if int(r.id) == focused_runner:
			focus_label.text = "%s #%02d / %s\n%.1f km/h  •  %d%% energy" % ["FOLLOW" if camera_mode == 1 else "SELECTED",int(r.id)+1,str(r.name).left(12),0.0 if float(r.finish_time) >= 0 else float(r.speed)*3.6,int(float(r.energy)*100)]
			focus_label.tooltip_text = str(r.name)
			if field_mode and race_started and float(r.finish_time) < 0.0: focus_label.text += "\n" + _runner_status(r)
	compare_note.text = "Course sections follow race data.\nBend shapes and venue are reconstructed.\nSee Accuracy & assumptions in Help." if field_mode else "Paired reference comparison.\nRank and opponent triggers use assumptions.\nThe 3D lanes are illustrative."
	compare_note.tooltip_text = compare_note.text
	if touch_layout: compare_note.text = "Shared field · reconstructed course" if field_mode else "Paired comparison · illustrative lanes"
	if engine.events.size() != last_event_count:
		last_event_count = engine.events.size()
		var lines: PackedStringArray = []
		var visible_events: int = 1 if touch_layout else 3
		for index in range(maxi(0, engine.events.size()-visible_events), engine.events.size()):
			var e: Dictionary = engine.events[index]
			lines.append("%s  %s: %s" % [_format_time(float(e.get("time",0))).left(5), str(e.get("runner","")),str(e.get("text",""))])
		feed_label.text = "\n\n".join(lines)
		if running: _tone(520,0.045)
	elif not race_started:
		feed_label.text = "The field is ready.\nTap any runner to follow their race."

func _runner_status(runner: Dictionary) -> String:
	if int(runner.get("blocked_by",-1)) >= 0: return "Blocked by #%02d" % (int(runner.blocked_by)+1)
	if int(runner.get("overtake_target",-1)) >= 0: return "Passing #%02d" % (int(runner.overtake_target)+1)
	return str(runner.get("pace","steady")).replace("_"," ").capitalize()

func _focus_position(index: int) -> void:
	var order: Array = engine.get_order()
	if index >= order.size(): return
	focused_runner = int(order[index].id)
	world.set_focus(focused_runner)
	camera_mode = 1
	world.set_camera_mode(camera_mode)
	camera_button.text = "Chase  /  C"
	_refresh_hud()

func _cycle_camera() -> void:
	camera_mode = (camera_mode + 1) % 3
	world.set_camera_mode(camera_mode)
	camera_button.text = ["Broadcast  /  C","Chase  /  C","Overview  /  C"][camera_mode]
	status_label.text = ["Broadcast camera", "Chase camera", "Track overview"][camera_mode]

func _toggle_setup() -> void:
	left_panel.visible = not left_panel.visible
	setup_button.text = "Hide setup" if left_panel.visible else "Show setup"
	_sync_camera_safe_rect()

func _sync_camera_safe_rect() -> void:
	if not is_instance_valid(ui) or not is_instance_valid(footer_panel) or ui.size.x <= 0.0 or ui.size.y <= 0.0:
		return
	var left: float = left_panel.get_global_rect().end.x + 12.0 if left_panel.visible else 20.0
	var top: float = header_panel.get_global_rect().end.y + 12.0
	var right: float = right_panel.get_global_rect().position.x - 12.0
	var bottom: float = footer_panel.get_global_rect().position.y - 12.0
	var safe := Rect2(Vector2(left, top) / ui.size, Vector2(maxf(1.0, right-left), maxf(1.0, bottom-top)) / ui.size)
	world.set_camera_safe_rect(safe)

func _change_course(index: int) -> void:
	if _editing_locked(): return
	course_index = index
	world.build_world(courses[course_index])
	world.set_roster(roster)
	world.set_camera_mode(camera_mode)
	_reset_race()

func _change_condition(index: int) -> void:
	if _editing_locked(): return
	condition = ["Good", "Yielding", "Soft", "Heavy"][index]
	_reset_race()

func _change_seed(value: float) -> void:
	if _editing_locked(): return
	race_seed = int(value)
	_reset_race()

func _new_seed() -> void:
	if _editing_locked(): return
	seed_input.value = randi_range(1,999999999)
	status_label.text = "New seed ready."

func _set_sample_count(value: float) -> void:
	if _editing_locked(): return
	sample_count = int(value)
	_mark_setup_dirty()

func _set_playback(index: int) -> void:
	playback = [1.0,2.0,4.0,8.0][index]

func _select_runner(index: int) -> void:
	_commit_pending_inputs()
	selected_runner = index
	runner_picker.select(index)
	focused_runner = int(roster[index].id)
	world.set_focus(focused_runner)
	_load_runner_editor()
	_mark_setup_dirty()

func _navigate_runner(direction: int) -> void:
	_open_runner_editor(posmod(selected_runner+direction,roster.size()))

func _open_runner_editor(index: int) -> void:
	if index < 0 or index >= roster.size(): return
	modal.hide()
	_select_runner(index)
	runner_picker.select(index)
	setup_tabs.current_tab = 1
	left_panel.show()
	setup_button.text = "Hide setup"
	var scroll: ScrollContainer = setup_tabs.get_child(1)
	scroll.scroll_vertical = 0

func _load_runner_editor() -> void:
	loading_editor = true
	var r: Dictionary = roster[selected_runner]
	name_input.text = str(r.name)
	strategy_picker.select(int(r.strategy))
	for key in stat_inputs: stat_inputs[key].value = float(r[key])
	for key in aptitude_pickers: aptitude_pickers[key].select(maxi(0,GRADES.find(str(r.get(key,"A")))))
	mood_picker.select(2-int(r.get("mood",0)))
	var outfit: Dictionary = RaceData.outfit_by_id(str(r.get("outfit_id","")),region)
	star_input.min_value = maxi(1,int(outfit.get("rarity",1)))
	star_input.set_value_no_signal(int(r.get("star_count",3)))
	unique_input.set_value_no_signal(int(r.get("unique_level",1)))
	for key in skill_detail_inputs: skill_detail_inputs[key].set_value_no_signal(int(r.get(key,1 if key == "popularity" else 0)))
	outfit_button.text = str(outfit.get("name","Choose character / outfit")).left(28)
	outfit_button.tooltip_text = str(outfit.get("name","Choose character / outfit"))
	if is_instance_valid(model_button): model_button.text = ("Look · " + VrmLibrary.display_name(str(r.get("model","")))).left(30)
	_refresh_selected_skills()
	loading_editor = false
	_refresh_editor_rating()
	if is_instance_valid(editor_identity_label):
		editor_identity_label.text = "%02d / %02d · %s" % [selected_runner+1,roster.size(),r.name]
		editor_identity_label.tooltip_text = "Editing runner %02d: %s. Use the arrows to switch runners." % [selected_runner+1,r.name]

func _nearest_index(values: Array, value: float) -> int:
	var result: int = 0
	var difference: float = INF
	for i in range(values.size()):
		if absf(float(values[i])-value) < difference:
			difference = absf(float(values[i])-value)
			result = i
	return result

func _number_input(minimum: int, maximum: int, value: int) -> SpinBox:
	var input = SpinBox.new()
	input.min_value = minimum
	input.max_value = maximum
	input.value = value
	input.step = 1
	input.custom_minimum_size = Vector2(120,60 if touch_layout else 44)
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_track_number_input(input)
	return input

func _add_race_option(parent: VBoxContainer, key: String, names: Array, base: int) -> void:
	var picker = _option(names,int(race_options[key])-base,func(index:int):
		_set_race_option(key,index+base)
	)
	parent.add_child(picker)
	race_option_controls[key] = {"control":picker,"base":base}
	editor_controls.append(picker)

func _sync_race_options() -> void:
	for key in race_option_controls:
		var selected: int = SetupStore.RACE_GRADES.find(int(race_options[key])) if key == "field_grade" else int(race_options[key])-int(race_option_controls[key].base)
		race_option_controls[key].control.select(selected)

func _refresh_course_picker() -> void:
	course_picker.clear()
	for course in courses: course_picker.add_item(str(course.name))

func _change_region(index: int) -> void:
	if running or batch_running or preparing: return
	_commit_pending_inputs()
	var next_region: String = "global" if index == 0 else "jp"
	if next_region == region: return
	region = next_region
	var old_id: String = str(courses[course_index].id)
	courses = RaceData.courses(region)
	course_index = 0
	for i in range(courses.size()):
		if str(courses[i].id) == old_id: course_index = i
	_refresh_course_picker()
	course_picker.select(course_index)
	_change_course(course_index)
	_load_runner_editor()
	status_label.text = "%s profile selected. Builds and learned skill IDs were kept. Check setup for any profile differences." % ("Global" if region == "global" else "Japanese")
	_refresh_skill_update_ui()

func _set_stars(value: float) -> void:
	if loading_editor or running or batch_running or preparing: return
	var r: Dictionary = roster[selected_runner]
	var previous: String = RaceData.unique_skill_id(str(r.get("outfit_id","")),int(r.get("star_count",3)),region)
	var was_equipped: bool = previous in r.skills
	r.skills.erase(previous)
	r.star_count = int(value)
	var next: String = RaceData.unique_skill_id(str(r.get("outfit_id","")),int(value),region)
	if was_equipped and not next.is_empty() and not next in r.skills: r.skills.append(next)
	_apply_runner_edit()
	_refresh_selected_skills()

func _set_unique_level(value: float) -> void:
	if loading_editor or running or batch_running or preparing: return
	roster[selected_runner].unique_level = int(value)
	_apply_runner_edit()

func _show_model_picker(message: String = "", failed: bool = false) -> void:
	if _editing_locked(): return
	_commit_pending_inputs()
	_modal_heading("LOOK / RUNNER %02d" % (selected_runner+1),"Choose a character model.")
	if not message.is_empty():
		var notice = _label(message,15,Color("ff8a80") if failed else ACCENT)
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		modal_content.add_child(notice)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_content.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var current: String = str(roster[selected_runner].get("model",""))
	var choices: Array = [["", "Built-in anime runner"], [VrmLibrary.SAMPLE_ID, "VRoid sample runner (CC0)"]]
	for entry in VrmLibrary.list_imported():
		var title: String = str(entry.meta.get("title",""))
		var author: String = str(entry.meta.get("author",""))
		choices.append([entry.model, (title if not title.is_empty() else str(entry.model).get_file().get_basename()) + (" · " + author if not author.is_empty() else "")])
	for choice in choices:
		var button := _button(("✓ " if choice[0] == current else "") + str(choice[1]).left(60),_set_runner_model.bind(choice[0]))
		button.custom_minimum_size.y = 56 if touch_layout else 42
		list.add_child(button)
	list.add_child(_button("Import VRM file…",_import_vrm_file,true))
	var note = _label("Load VRM 0.x or 1.0 characters exported from VRoid Studio. Imported models stay on this device and keep their own licences, so only use models you are allowed to use. Models are animated by the app's own running gait; the look never changes race results. Each different model adds loading time and memory, so phones run best with one or two models in a field.",13,MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(note)

func _set_runner_model(model_id: String) -> void:
	if _editing_locked(): return
	var clean: String = VrmLibrary.clean_model_id(model_id)
	if not clean.is_empty() and not VrmLibrary.is_available(clean):
		_show_model_picker("That model file is no longer on this device.", true)
		return
	roster[selected_runner].model = clean
	modal.hide()
	_apply_runner_edit()
	# Ordinary edits keep the runner visuals; a new look rebuilds them.
	world.set_roster(roster)
	world.set_focus(focused_runner)
	_load_runner_editor()
	status_label.text = "Runner %02d now uses %s." % [selected_runner+1, VrmLibrary.display_name(clean)]

func _import_vrm_file() -> void:
	if _editing_locked(): return
	scenario_dialog = FileDialog.new()
	var private_picker: bool = OS.get_name() == "Android" and not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)
	scenario_dialog.access = FileDialog.ACCESS_USERDATA if private_picker else FileDialog.ACCESS_FILESYSTEM
	scenario_dialog.use_native_dialog = not test_mode and not private_picker
	scenario_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	scenario_dialog.filters = PackedStringArray(["*.vrm ; VRM character model"])
	scenario_dialog.title = "Import VRM character"
	scenario_dialog.mode_overrides_title = false
	if not private_picker:
		var documents: String = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
		if not documents.is_empty(): scenario_dialog.current_dir = documents
	scenario_dialog.canceled.connect(_close_scenario_file_dialog)
	scenario_dialog.file_selected.connect(func(path: String):
		_close_scenario_file_dialog()
		_import_vrm_path(path)
	)
	add_child(scenario_dialog)
	scenario_dialog_busy = true
	scenario_dialog.popup_centered_ratio(0.8)

func _import_vrm_path(path: String) -> void:
	var imported: Dictionary = VrmLibrary.import_file(path)
	if not bool(imported.ok):
		_show_model_picker(str(imported.error), true)
		return
	var credit: String = ""
	if bool(imported.meta.get("credit_required", false)):
		credit = " Its licence asks for credit: " + str(imported.meta.get("author","the author")) + "."
	_set_runner_model(str(imported.model))
	status_label.text += credit

func _copy_build() -> void:
	if running or batch_running or preparing: return
	if roster.size() == 2:
		_copy_to_runner(1-selected_runner)
		return
	_modal_heading("COPY BUILD", "Choose the destination runner.")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_content.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for index in range(roster.size()):
		if index != selected_runner:
			list.add_child(_button("%02d  %s" % [index+1,roster[index].name],_copy_to_runner.bind(index)))

func _copy_to_runner(other: int) -> void:
	if _editing_locked() or other < 0 or other >= roster.size() or other == selected_runner: return
	_commit_pending_inputs()
	var identity: Dictionary = roster[other]
	var copied: Dictionary = roster[selected_runner].duplicate(true)
	for key in ["id","name","color","hair","model"]: copied[key] = identity.get(key,"")
	roster[other] = copied
	modal.hide()
	_apply_runner_edit()
	status_label.text = "Copied stats, aptitudes and skills to runner %02d." % (other+1)

func _set_field_size(count: int) -> void:
	if _editing_locked() or not count in SetupStore.ACTUAL_FIELD_SIZES: return
	_commit_pending_inputs()
	for index in range(roster.size()):
		if index < field_roster_cache.size(): field_roster_cache[index] = roster[index].duplicate(true)
		else: field_roster_cache.append(roster[index].duplicate(true))
	var examples: Array = RaceData.default_field_roster(count,region)
	while field_roster_cache.size() < count:
		field_roster_cache.append(examples[field_roster_cache.size()])
	roster = field_roster_cache.slice(0,count).duplicate(true)
	selected_runner = mini(selected_runner,count-1)
	focused_runner = int(roster[selected_runner].id)
	_refresh_roster_controls()
	world.set_roster(roster)
	_load_runner_editor()
	_apply_runner_edit()
	status_label.text = "%d actual runners. Edit every sample opponent in BUILDS before interpreting results." % count

func _refresh_roster_controls() -> void:
	runner_picker.clear()
	for index in range(roster.size()): runner_picker.add_item("%02d  %s" % [int(roster[index].id)+1,roster[index].name])
	runner_picker.select(selected_runner)
	field_size_picker.select(SetupStore.ACTUAL_FIELD_SIZES.find(roster.size()))
	if is_instance_valid(right_panel):
		ui.remove_child(right_panel)
		right_panel.queue_free()
	board_rows.clear()
	_build_board()
	# Rebuilding a roster must not put its controls above an open modal/backdrop.
	if is_instance_valid(modal_backdrop): ui.move_child(right_panel,modal_backdrop.get_index())

func _refresh_selected_skills() -> void:
	if selected_skills_label == null: return
	var selected: Array = roster[selected_runner].skills
	skills_button.text = "Search / edit skills  (%d)" % selected.size()
	var names: PackedStringArray = []
	for id in selected:
		var info: Dictionary = RaceData.skill_by_id(str(id),region)
		var flag: String = _skill_badge(info)
		names.append("• " + str(info.get("name",id)) + flag)
	selected_skills_label.text = "No skills selected. Add the skills shown on your trained Uma." if names.is_empty() else "\n".join(names)
	if is_instance_valid(skill_detail_box):
		var required: Array = ["popularity"]
		for id in selected:
			for key in RaceData.skill_required_inputs(str(id),region):
				if not key in required: required.append(key)
		var visible_details: bool = false
		for key in skill_detail_rows:
			skill_detail_rows[key].visible = key in required
			visible_details = visible_details or key in required
		skill_detail_box.visible = visible_details

func _skill_badge(info: Dictionary) -> String:
	if info.is_empty(): return " [missing data — kept]"
	if not bool(info.get("available",true)): return " [not in this profile]"
	if not bool(info.get("supported",true)): return " [not implemented yet]"
	if not info.get("field_accuracy_notes",[]).is_empty(): return " [review accuracy notes]"
	if not bool(info.get("field_supported",false)): return " [comparison only]"
	if not bool(info.get("comparison_supported",true)): return " [shared race only]"
	return " [paired estimates]" if bool(info.get("sampled",false)) else ""

func _set_skill_detail(value: float, key: String) -> void:
	if loading_editor or _editing_locked(): return
	roster[selected_runner][key] = int(value)
	_apply_runner_edit()

func _show_skill_picker() -> void:
	if running or batch_running or preparing: return
	_commit_pending_inputs()
	catalog_kind = "skill"
	catalog_selected = false
	_open_catalog("SKILLS / RUNNER %02d / %s" % [selected_runner+1,region.to_upper()],"Match the skills on " + str(roster[selected_runner].name).left(24) + ".")

func _show_outfit_picker() -> void:
	if running or batch_running or preparing: return
	catalog_kind = "outfit"
	catalog_selected = false
	_open_catalog("CHARACTER & OUTFIT / " + region.to_upper(),"Choose your trained character.")

func _open_catalog(kicker: String, title: String) -> void:
	_modal_heading(kicker,title)
	catalog_search = LineEdit.new()
	catalog_search.placeholder_text = "Search by name or ID…"
	catalog_search.custom_minimum_size.y = 60 if touch_layout else 44
	catalog_search.text_changed.connect(func(_value:String): _refresh_catalog())
	modal_content.add_child(catalog_search)
	var row = HBoxContainer.new()
	catalog_count = _label("",13,MUTED)
	catalog_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(catalog_count)
	if catalog_kind == "skill": row.add_child(_button("Selected only",_toggle_catalog_selected))
	else: row.add_child(_button("Generic build",_select_outfit.bind("")))
	modal_content.add_child(row)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	modal_content.add_child(scroll)
	catalog_list = VBoxContainer.new()
	catalog_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	catalog_list.add_theme_constant_override("separation",8)
	scroll.add_child(catalog_list)
	_refresh_catalog()
	catalog_search.grab_focus()

func _toggle_catalog_selected() -> void:
	catalog_selected = not catalog_selected
	_refresh_catalog()

func _refresh_catalog() -> void:
	if not is_instance_valid(catalog_list) or not catalog_list.is_inside_tree(): return
	for child in catalog_list.get_children():
		catalog_list.remove_child(child)
		child.queue_free()
	var query: String = catalog_search.text.strip_edges().to_lower()
	var records: Array = RaceData.skill_catalog(region) if catalog_kind == "skill" else RaceData.outfits(region)
	if catalog_kind == "skill":
		for id in roster[selected_runner].skills:
			if RaceData.skill_by_id(str(id),region).is_empty(): records.append({"id":str(id),"name":"Unknown skill " + str(id),"available":false,"supported":false,"description":"Saved ID kept. Check for a skill-data update, or deselect it if incorrect.","rarity_name":"Missing data"})
	var total: int = 0
	var shown: int = 0
	for item in records:
		var selected: bool = str(item.id) in roster[selected_runner].skills if catalog_kind == "skill" else str(item.id) == str(roster[selected_runner].get("outfit_id",""))
		if catalog_selected and not selected: continue
		var searchable: String = str(item.get("search",str(item.get("name",""))+" "+str(item.id))).to_lower()
		if not query.is_empty() and not query in searchable: continue
		total += 1
		if shown >= 60: continue
		shown += 1
		var row = VBoxContainer.new()
		var available: bool = bool(item.get("available",true))
		var supported: bool = bool(item.get("supported",true))
		var status: String = ""
		if not available: status = "NOT IN THIS PROFILE"
		elif not supported: status = "NOT IMPLEMENTED YET"
		elif catalog_kind == "skill" and not bool(item.get("field_supported",false)): status = "COMPARISON ONLY"
		elif catalog_kind == "skill" and not bool(item.get("comparison_supported",supported)): status = "SHARED RACE ONLY"
		elif bool(item.get("sampled",false)): status = "PAIRED: SOME TRIGGERS ESTIMATED"
		if catalog_kind == "skill":
			var check = CheckBox.new()
			check.text = "%s  ·  %s" % [item.name,item.id]
			check.clip_text = true
			check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			check.button_pressed = selected
			var fits_outfit: bool = RaceData.skill_allowed_for_outfit(str(item.id),str(roster[selected_runner].get("outfit_id","")),int(roster[selected_runner].get("star_count",3)),region)
			check.disabled = (not available or not supported or not fits_outfit) and not selected
			if not fits_outfit and not RaceData.skill_by_id(str(item.id),region).is_empty(): status = "REQUIRES MATCHING OUTFIT / STARS"
			check.custom_minimum_size.y = 56 if touch_layout else 38
			check.tooltip_text = str(item.get("description","")) + "\n" + str(item.get("trigger","")) + "\nPaired engine details: " + str(item.get("comparison_support_note",item.get("support_note",""))) + "\nShared-race details: " + str(item.get("field_support_note",""))
			check.toggled.connect(_catalog_skill_toggled.bind(str(item.id)))
			row.add_child(check)
		else:
			var choose = _button(str(item.name),_select_outfit.bind(str(item.id)))
			choose.disabled = not available
			row.add_child(choose)
		var detail: String = str(item.get("rarity_name","")) + (" · " + status if not status.is_empty() else "")
		if catalog_kind == "skill":
			if item.has("evolution_parent_id"):
				var parent_id: String = str(item.evolution_parent_id)
				detail += " · Replaces " + str(RaceData.skill_by_id(parent_id,region).get("name",parent_id))
				if not str(item.evolution_outfit_id).is_empty():
					detail += " · " + str(RaceData.outfit_by_id(str(item.evolution_outfit_id),region).get("name",item.evolution_outfit_id))
			detail += "\n" + str(item.get("description",item.get("trigger",""))).left(200)
			if not bool(item.get("comparison_supported",supported)):
				detail += "\nPaired comparison: this skill is not implemented in that mode."
			elif not str(item.get("support_note","")).is_empty():
				detail += "\nPaired comparison: some activation conditions use estimates." if bool(item.get("sampled",false)) else "\nPaired comparison: " + str(item.support_note)
			if not bool(item.get("field_supported",false)):
				detail += "\nShared race: this definition is not implemented yet."
			for note in item.get("field_accuracy_notes",[]):
				detail += "\nShared race: " + str(note)
		var desc = _label(detail,12,MUTED if supported else Color("ffbd83"))
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(desc)
		catalog_list.add_child(row)
	catalog_count.text = "%d of %d matches%s" % [shown,total," • selected" if catalog_selected else " • search to narrow"]

func _catalog_skill_toggled(enabled: bool, id: String) -> void:
	_set_skill(enabled,id)
	# Refresh also shows when a gold skill replaces its white version.
	_refresh_catalog.call_deferred()

func _select_outfit(id: String) -> void:
	if _editing_locked(): return
	var outfit: Dictionary = RaceData.outfit_by_id(id,region)
	if not id.is_empty() and (outfit.is_empty() or not bool(outfit.get("available",true))):
		status_label.text = "That outfit is unavailable in this profile."
		return
	var r: Dictionary = roster[selected_runner]
	var previous: String = RaceData.unique_skill_id(str(r.get("outfit_id","")),int(r.get("star_count",3)),region)
	r.skills.erase(previous)
	r.outfit_id = id
	r.star_count = maxi(int(r.get("star_count",3)),int(outfit.get("rarity",1)))
	var unique: String = RaceData.unique_skill_id(id,int(r.get("star_count",3)),region)
	if not unique.is_empty() and not unique in r.skills: r.skills.append(unique)
	_load_runner_editor()
	_apply_runner_edit()
	modal.hide()
	status_label.text = "Outfit selected. Review its unique skill and level." if not id.is_empty() else "Generic build selected."

func _show_assumptions() -> void:
	if running or batch_running or preparing: return
	_modal_heading("SIMULATION SETTINGS", "Make the assumptions explicit.")
	assumption_controls.clear()
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_content.add_child(scroll)
	var box = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation",9)
	scroll.add_child(box)
	var explainer = _label("These rank and field-size assumptions apply to Compare builds (runners 01 and 02). Start race uses the actual edited field and live positions. Activation, Rushed and lane settings below also apply to shared races.",16,MUTED)
	explainer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(explainer)
	box.add_child(_label("Assumed field size",16))
	var field_picker = _option(["9 runners","12 runners","18 runners"],SetupStore.FIELD_SIZES.find(int(race_options.num_umas)),func(index:int): _set_race_option("num_umas",SetupStore.FIELD_SIZES[index]))
	box.add_child(field_picker)
	assumption_controls["num_umas"] = field_picker
	for key in ["order_min","order_max"]:
		var row = HBoxContainer.new()
		var title = _label({"num_umas":"Assumed field size","order_min":"Minimum placing","order_max":"Maximum placing","popularity":"Popularity"}[key],16)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(title)
		var number = _number_input(1,int(race_options.num_umas),int(race_options[key]))
		number.value_changed.connect(func(value:float): _set_race_option(key,int(value)))
		assumption_controls[key] = number
		row.add_child(number)
		box.add_child(row)
	box.add_child(_label("Reference assumptions: G1 race / popularity 1.",14,MUTED))
	var position_picker = _option(["Position keep: approximate pacer","Position keep: off"],0 if race_options.position_keep == "approximate" else 1,func(index:int): _set_race_option("position_keep","approximate" if index==0 else "off"))
	box.add_child(position_picker)
	assumption_controls["position_keep"] = position_picker
	var toggles := [["sync_rng","Match randomness between builds"],["skill_wisdom_check","Wit-based skill activation checks"],["rushed","Rushed / kakari"],["lane_movement","Reference lane movement"],["field_spot_struggle","Shared race: Spot Struggle"],["field_dueling","Shared race: dueling"],["lead_competition","Paired: estimated lead competition"],["dueling","Paired: estimated late-race dueling"]]
	if region == "jp":
		toggles.append(["jp_full_throttle_upper", "Full-Throttle upper estimate (JP)"])
	for pair in toggles:
		var check = CheckBox.new()
		check.text = str(pair[1])
		check.button_pressed = bool(race_options[pair[0]])
		check.custom_minimum_size.y = 56 if touch_layout else 40
		check.toggled.connect(func(enabled:bool): _set_race_option(str(pair[0]),enabled))
		box.add_child(check)
		assumption_controls[pair[0]] = check
	if region == "jp":
		var throttle_note := _label("Full Throttle can add speed after reaching maximum spurt speed. Its Speed-dependent ceiling is unknown. Turn this on to compare the uncapped estimate with the default of zero extra speed.",14,MUTED)
		throttle_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(throttle_note)
		box.add_child(_label("Stamina Contest power factor (JP)",16))
		var factors := ["low", "reference", "high"]
		var contest_picker := _option(["Low estimate • 0.95×","Reference • 1.00×","High estimate • 1.02×"], factors.find(race_options.get("jp_stamina_contest_factor","reference")),func(index:int): _set_race_option("jp_stamina_contest_factor",factors[index]))
		assumption_controls["jp_stamina_contest_factor"] = contest_picker
		box.add_child(contest_picker)

func _set_race_option(key: String, value: Variant) -> void:
	if _editing_locked(): return
	var changed: Dictionary = race_options.duplicate(true)
	changed[key] = value
	if key == "num_umas" and int(race_options.order_max) == int(race_options.num_umas):
		changed.order_max = value
	elif key == "order_min" and int(value) > int(changed.order_max):
		changed.order_max = value
	elif key == "order_max" and int(value) < int(changed.order_min):
		changed.order_min = value
	race_options = SetupStore.validate_race_options(changed)
	_sync_race_options()
	for rank_key in ["order_min","order_max"]:
		var control: Variant = assumption_controls.get(rank_key)
		if is_instance_valid(control) and control.is_inside_tree():
			control.set_block_signals(true)
			control.max_value = int(race_options.num_umas)
			control.set_value_no_signal(int(race_options[rank_key]))
			control.set_block_signals(false)
	_reset_race()
	status_label.text = "Race assumptions changed. Ready for a fresh comparison."

func _show_simulation_error(message: String) -> void:
	_modal_heading("COMPARISON NOT RUN", "This setup needs attention.")
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_content.add_child(scroll)
	var label = _label(message,17,Color("ffbd83"))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(label)
	status_label.text = "No result was generated. Review the reported input or skill."

func _describe_batch() -> String:
	var lines: PackedStringArray = []
	for key in ["mean_margin","median_margin","p05","p95","min_margin","max_margin"]:
		if batch_summary.has(key): lines.append("%s: %+.3f lengths" % [key.replace("_"," ").capitalize(),float(batch_summary[key])])
	if batch_summary.has("ties"): lines.append("Tied samples: %d" % int(batch_summary.ties))
	if lines.is_empty(): lines.append("Same course, selected skills and assumptions across every sample.")
	lines.append("1 length (bashin) = 2.5 m. Positive margin favors build B.")
	return "\n".join(lines)

func _model_warnings(parent: VBoxContainer, warnings: Array) -> void:
	if warnings.is_empty(): return
	var warning = _label("Assumptions affecting these skills\n" + "\n".join(PackedStringArray(warnings)),14,Color("ffbd83"))
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(warning)

func _show_accuracy(profile: String = "") -> void:
	if profile.is_empty(): profile = region
	_modal_heading("ACCURACY & PROVENANCE", "Know what the result measures.")
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_content.add_child(scroll)
	var text = _label("START RACE simulates the edited field together. Lateral movement, blocking, passing, pace changes and supported positional triggers use shared race state. These interactions are a local approximation built around the community Umalator model, not Cygames' complete proprietary race engine. Sample opponents are examples; enter their trained stats and learned skills for a meaningful field.\n\nCOMPARE BUILDS retains the original paired model for runners 01 and 02. Its rank range, opponent eligibility and some triggers are sampled or assumed. These paired outcomes are not full-field win probabilities.\n\nEnter raw in-game stats. The engine handles values above 1200, mood and aptitude. Outfit, stars and unique level affect the selected native unique; inherited skills have separate IDs.\n\nShared races cover both bundled Global and Japanese skill definitions, with explicit notes where metadata remains unverified, including live rank, traffic, target visibility and dueling conditions. Some skills use training wins, fans, popularity or team inputs. The catalog distinguishes shared-race and paired-comparison support. New or unknown definitions remain blocked until supported, and setup review keeps every selected skill for correction.\n\nLocal reference corrections: opponent-facing activation uses the originating runner's base Wit, including mood and above-1200 scaling before strategy aptitude; Global data determines the Wit-check flag; Rushed recovery checks follow the simulation time step.\n\nCourse distance, corner/straight boundaries, direction and slopes drive both the calculation and the reconstructed replay. Global field races use measured course widths and travel along inner and outer lanes. The 3D replay simplifies bends and venues. Results → Skill activations shows the race time, rank and trigger. For sustained pressure skills it also shows the neighboring gate, gap and contact time. The simulator uses independent random draws, so the same builds can take different routes and activate at different times.\n\nPinned source: TheCing/uma-tools\nCommit: "+ str(RaceData.metadata(profile).get("engine_revision", RaceData.metadata(profile).get("revision", "Unknown"))) + "\nRegion/data: " + profile.to_upper() + " (bundled or validated compatible data update)\nLicense: GPL-3.0-or-later. Source and notices accompany the builds.",17,PAPER)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.text += "\n\nPower builds up during eligible running time. Pace changes, rushing and contests interrupt it. A runner releases stored Power when her spurt starts. JP Stamina Contest also requires sufficient Stamina, course length and spurt speed. Its strength is estimated.\n\nShared races use your selected race grade and each runner’s popularity. Paired comparisons assume G1 and popularity 1."
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(text)

func _rename_runner(value: String) -> void:
	if loading_editor or _editing_locked(): return
	roster[selected_runner].name = value.strip_edges() if not value.strip_edges().is_empty() else "Runner %d" % (selected_runner+1)
	runner_picker.set_item_text(selected_runner, "%02d  %s" % [selected_runner+1,roster[selected_runner].name])
	_apply_runner_edit()

func _set_strategy(index: int) -> void:
	if loading_editor or _editing_locked(): return
	roster[selected_runner].strategy = index
	_apply_runner_edit()

func _set_stat(value: float, key: String) -> void:
	if loading_editor or _editing_locked(): return
	roster[selected_runner][key] = int(value)
	_apply_runner_edit()

func _set_aptitude(index: int, field: String = "distance_aptitude") -> void:
	if loading_editor or _editing_locked(): return
	roster[selected_runner][field] = GRADES[index]
	_apply_runner_edit()

func _set_mood(index: int) -> void:
	if loading_editor or _editing_locked(): return
	roster[selected_runner].mood = 2-index
	_apply_runner_edit()

func _set_skill(enabled: bool, id: String) -> void:
	if loading_editor or _editing_locked(): return
	var skills: Array = roster[selected_runner].skills
	if enabled and not id in skills:
		var info: Dictionary = RaceData.skill_by_id(id,region)
		if info.is_empty() or not bool(info.get("available",true)) or not bool(info.get("supported",true)) or not RaceData.skill_allowed_for_outfit(id,str(roster[selected_runner].get("outfit_id","")),int(roster[selected_runner].get("star_count",3)),region):
			status_label.text = "That skill is unavailable, unsupported or requires another outfit."
			return
		var group: String = str(info.get("group_id",id))
		for existing in skills.duplicate():
			if str(RaceData.skill_by_id(str(existing),region).get("group_id",existing)) == group:
				skills.erase(existing)
		skills.append(id)
	elif not enabled: skills.erase(id)
	_apply_runner_edit()
	_refresh_selected_skills()

func _apply_runner_edit() -> void:
	# Stats and names do not require rebuilding every runner mesh while typing.
	_refresh_editor_rating()
	world.roster = roster.duplicate(true)
	world.set_focus(focused_runner)
	_reset_race()
	if is_instance_valid(editor_identity_label): editor_identity_label.text = "%02d / %02d · %s" % [selected_runner+1,roster.size(),roster[selected_runner].name]
	status_label.text = "Setup changed. Ready for a fresh race."

func _save_setup() -> void:
	setup_dirty = true
	_flush_setup()

func _load_saved() -> void:
	var loaded: Dictionary = SetupStore.read_saved(setup_storage_path,roster,courses)
	if not bool(loaded.ok):
		if bool(loaded.exists):
			migration_notice = str(loaded.error)
			setup_save_error = str(loaded.error)
		return
	var clean: Dictionary = loaded.data
	loaded_backup = bool(loaded.recovered)
	_set_setup_values(clean)
	migration_notice = (str(loaded.get("notice","")) + " " + str(clean.get("migration_notice",""))).strip_edges()

func _set_setup_values(clean: Dictionary) -> void:
	region = str(clean.region)
	courses = RaceData.courses(region)
	roster = clean.roster
	course_index = int(clean.course)
	condition = str(clean.condition)
	race_seed = int(clean.seed)
	race_options = clean.get("race_options",race_options)
	field_roster_cache = clean.get("reserve_roster",roster).duplicate(true)
	selected_runner = int(clean.get("selected_runner",0))
	focused_runner = int(roster[selected_runner].id)
	loaded_setup_tab = int(clean.get("setup_tab",0))
	sample_count = clampi(int(clean.get("sample_count",50)),10,1000)

func _show_scenarios(message: String = "", failed: bool = false) -> void:
	if _editing_locked(): return
	_commit_pending_inputs()
	_modal_heading("RACE SCENARIOS", "Keep every setup.")
	var note = _label("Save a named JSON copy of the race settings and every build. Each copy stays separate while you edit your next scenario.", 16, MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_content.add_child(note)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	scenario_name_input = LineEdit.new()
	scenario_name_input.placeholder_text = "Scenario name, e.g. Tokyo 2400 closers"
	scenario_name_input.max_length = 64
	scenario_name_input.text = scenario_name
	scenario_name_input.text_changed.connect(func(value: String): scenario_name = value.strip_edges())
	scenario_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scenario_name_input.custom_minimum_size.y = 48
	name_row.add_child(scenario_name_input)
	name_row.add_child(_button("Save copy", _save_scenario_copy))
	scenario_name_input.text_submitted.connect(func(_text: String): _save_scenario_copy())
	modal_content.add_child(name_row)
	var files := HBoxContainer.new()
	files.add_theme_constant_override("separation", 10)
	for item in [["Export current JSON…", _export_scenario_current], ["Import JSON…", _import_scenario_file], ["JSON text…", _show_scenario_json]]:
		var button = _button(str(item[0]), item[1])
		button.add_theme_font_size_override("font_size", 16)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		files.add_child(button)
	modal_content.add_child(files)
	scenario_message_label = _label(message if not message.is_empty() else "Includes server, track, conditions, seed, simulation settings, skills and reserve runners.", 13, Color("ffbd83") if failed else ACCENT)
	scenario_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scenario_message_label.max_lines_visible = 3
	scenario_message_label.tooltip_text = message
	modal_content.add_child(scenario_message_label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	modal_content.add_child(scroll)
	scenario_list = VBoxContainer.new()
	scenario_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scenario_list.add_theme_constant_override("separation", 8)
	scroll.add_child(scenario_list)
	_refresh_scenarios()

func _scenario_title() -> String:
	if is_instance_valid(scenario_name_input): scenario_name = scenario_name_input.text.strip_edges()
	return scenario_name if not scenario_name.is_empty() else str(courses[course_index].name)

func _save_scenario_copy() -> void:
	if _editing_locked(): return
	_commit_pending_inputs()
	var saved: Dictionary = ScenarioStore.save_copy(scenarios_directory, _setup_payload(), _scenario_title())
	if not bool(saved.ok):
		_show_scenarios(str(saved.error), true)
		return
	scenario_name = str(saved.data.scenario.name)
	_flush_setup()
	_show_scenarios("Saved “%s” as a separate JSON file. Earlier copies are kept." % scenario_name)
	scenario_message_label.tooltip_text = ProjectSettings.globalize_path(str(saved.path))

func _refresh_scenarios() -> void:
	var saved: Dictionary = ScenarioStore.list_saved(scenarios_directory)
	if not bool(saved.ok):
		scenario_list.add_child(_label(str(saved.error), 15, Color("ffbd83")))
		return
	if saved.rows.is_empty():
		var empty = _label("No saved scenarios yet.\nName your current setup and choose Save copy.", 17, MUTED)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		scenario_list.add_child(empty)
		return
	for entry in saved.rows:
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", _compact_box(Color("203b45"), 9))
		scenario_list.add_child(panel)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		panel.add_child(row)
		var details := VBoxContainer.new()
		details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(details)
		if not bool(entry.ok):
			var broken = _label(str(entry.path).get_file(), 16, Color("ffbd83"))
			broken.clip_text = true
			details.add_child(broken)
			var error = _label("Could not read this file. It has been kept.", 13, MUTED)
			error.tooltip_text = str(entry.error)
			details.add_child(error)
			continue
		var data: Dictionary = entry.data
		var info: Dictionary = data.get("scenario", {})
		var name_label = _label(str(info.get("name", str(entry.path).get_file())), 17)
		name_label.clip_text = true
		name_label.tooltip_text = str(info.get("name", str(entry.path).get_file())) + "\n" + ProjectSettings.globalize_path(str(entry.path))
		details.add_child(name_label)
		var summary = _label(_scenario_summary(data), 13, MUTED)
		summary.clip_text = true
		summary.tooltip_text = summary.text + "\nSaved: " + str(info.get("saved_at_utc", "unknown")) + " UTC"
		details.add_child(summary)
		var saved_at: String = str(info.get("saved_at_utc", "unknown")).replace("T", " ")
		var date_label = _label(("Recovery · " if str(info.get("kind", "saved")) == "recovery" else "Saved · ") + saved_at + " UTC", 12, MUTED)
		date_label.clip_text = true
		details.add_child(date_label)
		var load_button = _button("Load", _preview_scenario_file.bind(str(entry.path)))
		load_button.custom_minimum_size.y = 44
		row.add_child(load_button)
		var export_button = _button("Export…", _export_saved_scenario.bind(str(entry.path)))
		export_button.custom_minimum_size.y = 44
		row.add_child(export_button)

func _scenario_summary(data: Dictionary) -> String:
	var course: Dictionary = RaceData.course_by_id(str(data.course_id), str(data.region))
	return "%s · %s · %s · %d runners · seed %d" % [str(data.region).to_upper(), str(course.get("name", data.course_id)), str(data.condition), data.roster.size(), int(data.seed)]

func _export_scenario_current() -> void:
	if _editing_locked(): return
	_commit_pending_inputs()
	_open_scenario_file_dialog(true, ScenarioStore.document(_setup_payload(), _scenario_title()))

func _export_saved_scenario(path: String) -> void:
	var loaded: Dictionary = ScenarioStore.read_file(path)
	if not bool(loaded.ok): _show_scenarios(str(loaded.error), true); return
	_open_scenario_file_dialog(true, loaded.data)

func _import_scenario_file() -> void:
	_open_scenario_file_dialog(false)

func _open_scenario_file_dialog(saving: bool, data: Dictionary = {}, document_kind: String = "scenario") -> void:
	if _editing_locked(): return
	_commit_pending_inputs()
	var is_build: bool = document_kind == "build"
	var store = UmaBuildStore if is_build else ScenarioStore
	scenario_dialog = FileDialog.new()
	# Godot 4.5 provides Android's system picker from Android 10 onward.
	# Older devices can still use the on-device library and copy/paste JSON.
	var private_picker: bool = OS.get_name() == "Android" and not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)
	scenario_dialog.access = FileDialog.ACCESS_USERDATA if private_picker else FileDialog.ACCESS_FILESYSTEM
	scenario_dialog.use_native_dialog = not test_mode and not private_picker
	scenario_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if saving else FileDialog.FILE_MODE_OPEN_FILE
	scenario_dialog.filters = PackedStringArray(["*.json ; Uma build JSON" if is_build else "*.json ; Race scenario JSON"])
	scenario_dialog.title = ("Save Uma build" if saving else "Open Uma build") if is_build else ("Save race scenario" if saving else "Open race scenario")
	scenario_dialog.mode_overrides_title = false
	if private_picker: scenario_dialog.current_dir = uma_builds_directory if is_build else scenarios_directory
	else:
		var documents: String = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
		if not documents.is_empty(): scenario_dialog.current_dir = documents
	if saving: scenario_dialog.current_file = store.suggested_filename(data)
	scenario_dialog.canceled.connect(_close_scenario_file_dialog)
	scenario_dialog.file_selected.connect(func(path: String):
		_close_scenario_file_dialog()
		if saving:
			var saved: Dictionary = store.write_file(path, data)
			var title: String = str(data.get("name", "Uma build")) if is_build else str(data.get("scenario", {}).get("name", "Race scenario"))
			var message: String = "Exported “%s”.\n%s" % [title, path] if bool(saved.ok) else str(saved.error) + " Use JSON text to copy the JSON if this folder is inaccessible."
			if is_build: _show_uma_builds(message, not bool(saved.ok))
			else: _show_scenarios(message, not bool(saved.ok))
		elif is_build: _preview_uma_build_file(path)
		else: _preview_scenario_file(path)
	)
	add_child(scenario_dialog)
	scenario_dialog_busy = true
	scenario_dialog.popup_centered_ratio(0.8)

func _close_scenario_file_dialog() -> void:
	scenario_dialog_busy = false
	if is_instance_valid(scenario_dialog):
		scenario_dialog.hide()
		scenario_dialog.queue_free()
	scenario_dialog = null

func _preview_scenario_file(path: String) -> void:
	if _editing_locked(): return
	var loaded: Dictionary = ScenarioStore.read_file(path)
	if not bool(loaded.ok): _show_scenarios(str(loaded.error), true); return
	_show_scenario_preview(loaded.data)

func _show_scenario_preview(data: Dictionary) -> void:
	var title: String = str(data.get("scenario", {}).get("name", "Imported race setup"))
	_modal_heading("LOAD SCENARIO", title)
	var summary = _label(_scenario_summary(data), 16, ACCENT)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_content.add_child(summary)
	var note = _label("Loading replaces the working setup. A separate JSON recovery copy of your current setup will be saved first. Saved scenarios stay unchanged.", 16, MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_content.add_child(note)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	modal_content.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var notice: String = str(data.get("migration_notice", ""))
	var revision: String = str(data.get("scenario", {}).get("data_revision", ""))
	if not revision.is_empty() and revision != str(RaceData.metadata(str(data.region)).get("revision", "")):
		notice += " This scenario used a different skill-data revision. Loaded builds will use the currently installed data."
	if not notice.strip_edges().is_empty():
		var warning = _label(notice.strip_edges(), 15, Color("ffbd83"))
		warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(warning)
	for runner in data.roster:
		var rating: Dictionary = BuildRating.calculate(runner, str(data.region))
		var build = _label("%02d  %s · %s · %s\nSpeed %d / Stamina %d / Power %d / Guts %d / Wit %d · %d skills" % [int(runner.id) + 1, runner.name, STRATEGIES[int(runner.strategy)], rating.text, int(runner.speed), int(runner.stamina), int(runner.power), int(runner.guts), int(runner.wisdom), runner.skills.size()], 15)
		build.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(build)
	var reserve_count: int = data.get("reserve_roster", data.roster).size() - data.roster.size()
	if reserve_count > 0: list.add_child(_label("Also restores %d reserve runners." % reserve_count, 14, MUTED))
	var actions := HBoxContainer.new()
	actions.add_child(_button("Load scenario", _load_scenario_document.bind(data)))
	actions.add_child(_button("Back", _show_scenarios))
	modal_content.add_child(actions)

func _load_scenario_document(data: Dictionary) -> bool:
	if _editing_locked(): return false
	var checked: Dictionary = ScenarioStore.validate_document(data)
	if not bool(checked.ok): _show_scenarios(str(checked.error), true); return false
	_commit_pending_inputs()
	var recovery: Dictionary = ScenarioStore.save_copy(scenarios_directory, _setup_payload(), "Before loading · " + _scenario_title(), "recovery")
	if not bool(recovery.ok):
		_show_scenarios("The current setup could not be preserved, so loading was stopped. " + str(recovery.error), true)
		return false
	var clean: Dictionary = checked.data
	_set_setup_values(clean)
	scenario_name = str(clean.get("scenario", {}).get("name", "Imported race setup"))
	_refresh_course_picker()
	region_picker.select(0 if region == "global" else 1)
	course_picker.select(course_index)
	condition_picker.select(["Good", "Yielding", "Soft", "Heavy"].find(condition))
	seed_input.set_value_no_signal(race_seed)
	sample_input.set_value_no_signal(sample_count)
	_sync_race_options()
	_refresh_roster_controls()
	_load_runner_editor()
	setup_tabs.current_tab = loaded_setup_tab
	world.build_world(courses[course_index])
	world.set_roster(roster)
	world.set_camera_mode(camera_mode)
	world.set_focus(focused_runner)
	_reset_race()
	# Results and replays already carry their own frozen setup; leave them intact.
	modal.hide()
	left_panel.show()
	setup_button.text = "Hide setup"
	var saved: bool = _flush_setup()
	status_label.text = "Loaded “%s”. Your previous setup is in Scenarios." % scenario_name if saved else "Scenario loaded. " + setup_save_error
	status_label.tooltip_text = str(clean.get("migration_notice", ""))
	return true

func _show_scenario_json(document_kind: String = "scenario") -> void:
	if _editing_locked(): return
	_commit_pending_inputs()
	var is_build: bool = document_kind == "build"
	var store = UmaBuildStore if is_build else ScenarioStore
	var data: Dictionary = UmaBuildStore.document(roster[selected_runner], region, _uma_build_title()) if is_build else ScenarioStore.document(_setup_payload(), _scenario_title())
	_modal_heading("PORTABLE UMA JSON" if is_build else "PORTABLE JSON", "Copy or paste an Uma build." if is_build else "Copy or paste a scenario.")
	var note = _label("Copy the JSON into a .json file, or paste an individual Uma build below and choose Preview import. Loading applies it to the selected runner." if is_build else "Copy the JSON into a .json file, or paste a saved scenario below and choose Preview import. Named copies are also saved on this device through Scenarios.", 16, MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_content.add_child(note)
	var text := TextEdit.new()
	text.text = JSON.stringify(data, "\t")
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("font_size", 14)
	modal_content.add_child(text)
	var error = _label("", 14, Color("ffbd83"))
	error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_content.add_child(error)
	var actions := HBoxContainer.new()
	actions.add_child(_button("Copy JSON", func(): DisplayServer.clipboard_set(text.text); error.text = "JSON copied."))
	actions.add_child(_button("Paste JSON", func(): text.text = DisplayServer.clipboard_get(); error.text = ""))
	actions.add_child(_button("Preview import", func():
		var loaded: Dictionary = store.decode(text.text)
		if bool(loaded.ok):
			if is_build: _show_uma_build_preview(loaded.data)
			else: _show_scenario_preview(loaded.data)
		else: error.text = str(loaded.error)
	))
	modal_content.add_child(actions)

func _open_uma_builds() -> void:
	if _editing_locked(): return
	_commit_pending_inputs()
	uma_build_name = str(roster[selected_runner].name)
	_show_uma_builds()

func _show_uma_builds(message: String = "", failed: bool = false) -> void:
	if _editing_locked(): return
	_commit_pending_inputs()
	_modal_heading("SAVED UMA BUILDS", "Your Uma, ready to reuse.")
	var note = _label("Save this runner once and reuse her in any race scenario. Load targets runner %02d · %s." % [selected_runner + 1, roster[selected_runner].name], 16, MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_content.add_child(note)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	uma_build_name_input = LineEdit.new()
	uma_build_name_input.placeholder_text = "Build name, e.g. Oguri Cap · Mile"
	uma_build_name_input.max_length = 64
	uma_build_name_input.text = uma_build_name
	uma_build_name_input.text_changed.connect(func(value: String): uma_build_name = value.strip_edges())
	uma_build_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	uma_build_name_input.custom_minimum_size.y = 48
	name_row.add_child(uma_build_name_input)
	name_row.add_child(_button("Save copy", _save_uma_build_copy))
	uma_build_name_input.text_submitted.connect(func(_text: String): _save_uma_build_copy())
	modal_content.add_child(name_row)
	var files := HBoxContainer.new()
	files.add_theme_constant_override("separation", 10)
	for item in [["Export runner JSON…", _export_uma_build_current], ["Import Uma JSON…", _import_uma_build_file], ["JSON text…", _show_scenario_json.bind("build")]]:
		var button = _button(str(item[0]), item[1])
		button.add_theme_font_size_override("font_size", 16)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		files.add_child(button)
	modal_content.add_child(files)
	uma_build_message_label = _label(message if not message.is_empty() else "Includes stats, outfit, aptitudes, strategy, mood, learned skills and skill details.", 13, Color("ffbd83") if failed else ACCENT)
	uma_build_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	uma_build_message_label.max_lines_visible = 3
	uma_build_message_label.tooltip_text = message
	modal_content.add_child(uma_build_message_label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	modal_content.add_child(scroll)
	uma_build_list = VBoxContainer.new()
	uma_build_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	uma_build_list.add_theme_constant_override("separation", 8)
	scroll.add_child(uma_build_list)
	_refresh_uma_builds()

func _uma_build_title() -> String:
	if is_instance_valid(uma_build_name_input): uma_build_name = uma_build_name_input.text.strip_edges()
	return uma_build_name if not uma_build_name.is_empty() else str(roster[selected_runner].name)

func _save_uma_build_copy() -> void:
	if _editing_locked(): return
	_commit_pending_inputs()
	var saved: Dictionary = UmaBuildStore.save_copy(uma_builds_directory, roster[selected_runner], region, _uma_build_title())
	if not bool(saved.ok): _show_uma_builds(str(saved.error), true); return
	uma_build_name = str(saved.data.name)
	_flush_setup()
	_show_uma_builds("Saved “%s”. This build is available in every race scenario." % uma_build_name)
	uma_build_message_label.tooltip_text = ProjectSettings.globalize_path(str(saved.path))

func _refresh_uma_builds() -> void:
	var saved: Dictionary = UmaBuildStore.list_saved(uma_builds_directory)
	if not bool(saved.ok): uma_build_list.add_child(_label(str(saved.error), 15, Color("ffbd83"))); return
	if saved.rows.is_empty():
		var empty = _label("No saved Uma builds yet.\nName this build and choose Save copy.", 17, MUTED)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		uma_build_list.add_child(empty)
		return
	for entry in saved.rows:
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", _compact_box(Color("203b45"), 9))
		uma_build_list.add_child(panel)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		panel.add_child(row)
		var details := VBoxContainer.new()
		details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(details)
		var title = _label(str(entry.data.name) if bool(entry.ok) else str(entry.path).get_file(), 17, PAPER if bool(entry.ok) else Color("ffbd83"))
		title.clip_text = true
		title.tooltip_text = ProjectSettings.globalize_path(str(entry.path))
		details.add_child(title)
		if not bool(entry.ok):
			var error = _label("Could not read this file. It has been kept.", 13, MUTED)
			error.tooltip_text = str(entry.error)
			details.add_child(error)
			continue
		var data: Dictionary = entry.data
		var rating: Dictionary = BuildRating.calculate(data.uma, str(data.region))
		var summary = _label("%s · %s · %d skills" % [rating.text, STRATEGIES[int(data.uma.strategy)], data.uma.skills.size()], 13, ACCENT)
		summary.clip_text = true
		summary.tooltip_text = str(data.region).to_upper() + "\n" + str(rating.tooltip)
		details.add_child(summary)
		var date_label = _label(("Recovery · " if str(data.get("kind", "saved")) == "recovery" else "Saved · ") + str(data.get("saved_at_utc", "unknown")).replace("T", " ") + " UTC", 12, MUTED)
		date_label.clip_text = true
		details.add_child(date_label)
		for item in [["Load", _preview_uma_build_file.bind(str(entry.path))], ["Export…", _export_saved_uma_build.bind(str(entry.path))]]:
			var button = _button(str(item[0]), item[1])
			button.custom_minimum_size.y = 44
			row.add_child(button)

func _export_uma_build_current() -> void:
	if _editing_locked(): return
	_commit_pending_inputs()
	_open_scenario_file_dialog(true, UmaBuildStore.document(roster[selected_runner], region, _uma_build_title()), "build")

func _export_saved_uma_build(path: String) -> void:
	var loaded: Dictionary = UmaBuildStore.read_file(path)
	if not bool(loaded.ok): _show_uma_builds(str(loaded.error), true); return
	_open_scenario_file_dialog(true, loaded.data, "build")

func _import_uma_build_file() -> void:
	_open_scenario_file_dialog(false, {}, "build")

func _preview_uma_build_file(path: String) -> void:
	if _editing_locked(): return
	var loaded: Dictionary = UmaBuildStore.read_file(path)
	if not bool(loaded.ok): _show_uma_builds(str(loaded.error), true); return
	_show_uma_build_preview(loaded.data)

func _show_uma_build_preview(data: Dictionary) -> void:
	if _editing_locked(): return
	var checked: Dictionary = UmaBuildStore.validate_document(data)
	if not bool(checked.ok): _show_uma_builds(str(checked.error), true); return
	var clean: Dictionary = checked.data
	var target: int = selected_runner
	_modal_heading("LOAD UMA BUILD / RUNNER %02d" % (target + 1), str(clean.name))
	var note = _label("Replace runner %02d · %s. A recovery copy of her current build will be saved first. The race keeps its course, settings and other entrants." % [target + 1, roster[target].name], 16, MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_content.add_child(note)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	modal_content.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)
	var uma: Dictionary = clean.uma
	var rating: Dictionary = BuildRating.calculate(uma, str(clean.region))
	var rating_label = _label("GRADE / RATING  ·  " + str(rating.text), 18, ACCENT)
	rating_label.tooltip_text = str(rating.tooltip)
	list.add_child(rating_label)
	if rating.kind == "estimate":
		var estimate_note = _label("Estimate uses the entered distance and strategy grades for restricted skills." + (" %d skill(s) lack rating data and are omitted." % rating.missing_skills.size() if not rating.missing_skills.is_empty() else ""), 14, MUTED)
		estimate_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(estimate_note)
	var outfit: Dictionary = RaceData.outfit_by_id(str(uma.outfit_id), str(clean.region))
	var description = _label("%s · %s\n%s · %d stars · unique Lv %d\nSpeed %d / Stamina %d / Power %d / Guts %d / Wit %d\n%s · %s mood · Surface %s / Distance %s / Strategy %s\nTraining wins %d · Fans %d · Team %d · Popularity %d · L’Arc potential %d" % [uma.name, str(clean.region).to_upper(), str(outfit.get("name", "Custom build")), int(uma.star_count), int(uma.unique_level), int(uma.speed), int(uma.stamina), int(uma.power), int(uma.guts), int(uma.wisdom), STRATEGIES[int(uma.strategy)], ["Awful", "Poor", "Normal", "Good", "Great"][int(uma.mood) + 2], uma.surface_aptitude, uma.distance_aptitude, uma.strategy_aptitude, int(uma.training_wins), int(uma.fan_count), int(uma.team_id), int(uma.popularity), int(uma.arc_potential)], 16, ACCENT)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(description)
	var field_details = _label("Team and popularity are restored from this build. Adjust them for the current field after loading.", 14, MUTED)
	field_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(field_details)
	var warnings: PackedStringArray = PackedStringArray(checked.get("warnings", []))
	if str(clean.region) != region:
		warnings.append("Saved with %s. This race keeps its %s profile. Learned skill IDs are preserved; review regional availability before starting." % [str(clean.region).to_upper(), region.to_upper()])
	var revision: String = str(clean.get("data_revision", ""))
	if not revision.is_empty() and revision != str(RaceData.metadata(str(clean.region)).get("revision", "")):
		warnings.append("This build was saved with a different skill-data revision. The race uses the currently installed data.")
	for issue in RaceData.setup_issues([uma], region, "field", race_options):
		if not warnings.has(str(issue.reason)): warnings.append(str(issue.reason))
	if not warnings.is_empty():
		var warning = _label("\n".join(warnings), 15, Color("ffbd83"))
		warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(warning)
	list.add_child(_label("LEARNED SKILLS / %d" % uma.skills.size(), 13, MUTED))
	for id in uma.skills:
		var skill: Dictionary = RaceData.skill_by_id(str(id), str(clean.region))
		var skill_name = _label("• %s [%s]" % [str(skill.get("name", "Unknown skill — kept for review")), str(id)], 15)
		skill_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(skill_name)
	var actions := HBoxContainer.new()
	actions.add_child(_button("Load into runner %02d" % (target + 1), _load_uma_build_document.bind(clean, target)))
	actions.add_child(_button("Back", _show_uma_builds))
	modal_content.add_child(actions)

func _load_uma_build_document(data: Dictionary, target: int = -1) -> bool:
	if _editing_locked(): return false
	if target == -1: target = selected_runner
	if target < 0 or target >= roster.size(): return false
	var checked: Dictionary = UmaBuildStore.validate_document(data)
	if not bool(checked.ok): _show_uma_builds(str(checked.error), true); return false
	_commit_pending_inputs()
	var recovery: Dictionary = UmaBuildStore.save_copy(uma_builds_directory, roster[target], region, "Before loading · " + str(roster[target].name), "recovery")
	if not bool(recovery.ok):
		_show_uma_builds("The current build could not be preserved, so loading was stopped. " + str(recovery.error), true)
		return false
	var loaded: Dictionary = roster[target].duplicate(true)
	for key in UmaBuildStore.BUILD_KEYS: loaded[key] = checked.data.uma[key]
	roster[target] = loaded.duplicate(true)
	if target < field_roster_cache.size(): field_roster_cache[target] = roster[target].duplicate(true)
	selected_runner = target
	focused_runner = int(roster[target].id)
	_refresh_roster_controls()
	_load_runner_editor()
	world.set_roster(roster)
	_apply_runner_edit()
	setup_tabs.current_tab = 1
	modal.hide()
	left_panel.show()
	setup_button.text = "Hide setup"
	var saved: bool = _flush_setup()
	status_label.text = "Loaded “%s” into runner %02d. Previous build kept in Uma builds." % [str(checked.data.name), target + 1] if saved else "Build loaded. " + setup_save_error
	status_label.tooltip_text = "The race keeps its %s profile. Check regional skill availability before starting." % region.to_upper() if str(checked.data.region) != region else "All stats, aptitudes, learned skills and skill details restored."
	return true

func _refresh_editor_rating() -> void:
	if roster.is_empty(): return
	var build: Dictionary = roster[selected_runner]
	if int(build.get("game_rating", 0)) > 0 and not BuildRating.entered_matches(build):
		BuildRating.clear_entered(build)
		_mark_setup_dirty()
	if is_instance_valid(build_rating_button):
		var rating: Dictionary = BuildRating.calculate(build, region)
		build_rating_button.text = str(rating.text) + "  ›"
		build_rating_button.tooltip_text = "Grade & rating details\n" + str(rating.tooltip)

func _show_build_rating(message: String = "", failed: bool = false) -> void:
	if _editing_locked(): return
	_commit_pending_inputs()
	_refresh_editor_rating()
	var rating: Dictionary = BuildRating.calculate(roster[selected_runner], region)
	_modal_heading("UMA GRADE & RATING / RUNNER %02d" % (selected_runner + 1), str(rating.text))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	modal_content.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	scroll.add_child(body)
	var scope = _label("In-game rating entered by you · " + str(rating.region).to_upper() if rating.kind == "in_game" else "Estimated career evaluation score. Enter the rating from your in-game Uma profile below to display that value.", 16, ACCENT)
	scope.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(scope)
	var breakdown = _label("Calculated estimate: %s\nStats %s  +  Native unique %s  +  Learned skills %s" % [BuildRating.number(int(rating.estimate)), BuildRating.number(int(rating.stat_points)), BuildRating.number(int(rating.unique_points)), BuildRating.number(int(rating.skill_points))], 17)
	breakdown.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(breakdown)
	if int(rating.next) >= 0:
		body.add_child(_label("Next grade %s at %s · %s points to go" % [rating.next_grade, BuildRating.number(int(rating.next)), BuildRating.number(int(rating.next) - int(rating.rating))], 15, MUTED))
	var notes = _label("\n\n".join(rating.notes) + "\n\nRating is the career evaluation score. Race outcomes use your stats, skills and course.", 15, MUTED)
	notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(notes)
	var field_title = _label("Rating shown in your game", 15)
	modal_content.add_child(field_title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	rating_game_input = LineEdit.new()
	rating_game_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	rating_game_input.placeholder_text = "Enter the number from Uma Details"
	rating_game_input.max_length = 6
	rating_game_input.text = str(roster[selected_runner].game_rating) if rating.kind == "in_game" else ""
	rating_game_input.custom_minimum_size.y = 48
	rating_game_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(rating_game_input)
	row.add_child(_button("Use rating", _apply_entered_rating))
	rating_game_input.text_submitted.connect(func(_value: String): _apply_entered_rating())
	modal_content.add_child(row)
	var clear = _button("Use calculated estimate", _clear_entered_rating)
	clear.disabled = rating.kind != "in_game"
	modal_content.add_child(clear)
	rating_message_label = _label(message if not message.is_empty() else "Saved with this Uma and your scenarios. Editing stats, skills, outfit or aptitudes clears an outdated in-game rating.", 13, Color("ffbd83") if failed else ACCENT)
	rating_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rating_message_label.max_lines_visible = 3
	modal_content.add_child(rating_message_label)

func _apply_entered_rating() -> void:
	if _editing_locked() or not is_instance_valid(rating_game_input): return
	var value: String = rating_game_input.text.strip_edges()
	if not value.is_valid_int() or value.to_int() < 1 or value.to_int() > 999999:
		rating_message_label.text = "Enter a whole-number rating from 1 to 999,999. The current rating has been kept."
		rating_message_label.add_theme_color_override("font_color", Color("ffbd83"))
		return
	BuildRating.set_entered(roster[selected_runner], value.to_int(), region)
	_mark_setup_dirty()
	_refresh_editor_rating()
	_refresh_hud()
	_flush_setup()
	_show_build_rating("In-game rating saved for this build.")

func _clear_entered_rating() -> void:
	if _editing_locked(): return
	BuildRating.clear_entered(roster[selected_runner])
	_mark_setup_dirty()
	_refresh_editor_rating()
	_refresh_hud()
	_flush_setup()
	_show_build_rating("Showing the calculated estimate.")

func _persistence_enabled() -> bool:
	return not smoke_test and (not test_mode or allow_test_persistence) and not setup_storage_path.is_empty()

func _setup_autosave() -> void:
	setup_timer = Timer.new()
	setup_timer.one_shot = true
	setup_timer.wait_time = 0.5
	setup_timer.timeout.connect(_flush_setup)
	add_child(setup_timer)
	if not setup_save_error.is_empty(): _set_save_status("Save needs attention",setup_save_error,true)
	elif loaded_backup: _set_save_status("Recovered backup",migration_notice)
	elif _persistence_enabled() and FileAccess.file_exists(setup_storage_path): _set_save_status("Saved on this device",migration_notice)
	else: _set_save_status("Autosave ready","Changes save automatically on this device.")

func _track_number_input(input: SpinBox) -> void:
	input.get_line_edit().text_changed.connect(func(_text:String):
		if loading_editor or committing_inputs or _editing_locked(): return
		pending_number_inputs[input.get_instance_id()] = input
		_mark_setup_dirty()
	)

func _commit_pending_inputs() -> void:
	if committing_inputs or _editing_locked(): return
	committing_inputs = true
	var pending: Array = pending_number_inputs.values()
	pending_number_inputs.clear()
	for input in pending:
		if is_instance_valid(input) and input.is_inside_tree() and input.editable: input.apply()
	committing_inputs = false

func _mark_setup_dirty() -> void:
	if not setup_ready or loading_editor: return
	setup_dirty = true
	if _persistence_enabled():
		_set_save_status("Saving…","Changes save automatically after you finish typing.")
		if is_instance_valid(setup_timer): setup_timer.start()

func _setup_payload() -> Dictionary:
	for index in range(roster.size()):
		if index < field_roster_cache.size(): field_roster_cache[index] = roster[index].duplicate(true)
		else: field_roster_cache.append(roster[index].duplicate(true))
	return {"version":3,"region":region,"roster":roster.duplicate(true),"reserve_roster":field_roster_cache.duplicate(true),"course":course_index,"course_id":str(courses[course_index].id),"condition":condition,"seed":race_seed,"race_options":race_options.duplicate(true),"sample_count":sample_count,"selected_runner":selected_runner,"setup_tab":setup_tabs.current_tab if is_instance_valid(setup_tabs) else loaded_setup_tab}

func _flush_setup() -> bool:
	if not setup_ready or not _persistence_enabled(): return true
	_commit_pending_inputs()
	if not setup_dirty: return setup_save_error.is_empty()
	if is_instance_valid(setup_timer): setup_timer.stop()
	var saved: Dictionary = SetupStore.save_atomic(setup_storage_path,_setup_payload(),RaceData.default_roster(region),courses)
	setup_save_error = str(saved.get("error",""))
	if not bool(saved.ok):
		_set_save_status("Not saved — retry",setup_save_error,true)
		if is_instance_valid(status_label): status_label.text = "Your edits are still open. " + setup_save_error
		return false
	setup_dirty = false
	_set_save_status("Saved on this device","Saved and verified. A previous valid setup is kept as a backup.")
	return true

func _set_save_status(text: String, detail: String = "", failed: bool = false) -> void:
	if not is_instance_valid(save_status_label): return
	save_status_label.text = text
	save_status_label.tooltip_text = detail
	save_status_label.add_theme_color_override("font_color",Color("ffbd83") if failed else ACCENT)

func _refresh_setup_review() -> void:
	if roster.is_empty(): return
	setup_issues = RaceData.setup_issues(roster,region,"field",race_options)
	if is_instance_valid(check_setup_button):
		check_setup_button.text = "Review (%d)" % setup_issues.size() if not setup_issues.is_empty() else "Check setup"
		check_setup_button.tooltip_text = "Review all runners before Start race. Compare builds checks runners 01 and 02 separately."

func _show_setup_review(mode: String = "field", issues: Array[Dictionary] = []) -> void:
	_commit_pending_inputs()
	if issues.is_empty(): issues = RaceData.setup_issues(roster,region,mode,race_options)
	_modal_heading("SETUP REVIEW / " + ("SHARED RACE" if mode == "field" else "COMPARE 01 & 02"),"This setup needs attention." if _has_blocking_issues(issues) else ("Check these skill details." if not issues.is_empty() else "Ready to run."))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	modal_content.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",12)
	# Give wrapping labels a usable width on their first layout pass so their
	# temporary narrow minimum does not stretch the modal beyond the viewport.
	list.custom_minimum_size.x = 770
	scroll.add_child(list)
	var note = _label("Your builds and selected skill IDs have been kept. Review every item below; nothing was removed." if not issues.is_empty() else "No known skill or outfit eligibility issues were found for this mode. The simulation still checks every input when you start.",16,MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(note)
	for issue in issues:
		var title: String = "%02d · %s — %s" % [int(issue.runner_index)+1,issue.runner_name,issue.skill_name] if int(issue.runner_index) >= 0 else str(issue.skill_name)
		var heading = _label(title,17,ACCENT)
		heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(heading)
		var detail = _label(str(issue.reason),16,PAPER)
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail.tooltip_text = str(issue.get("details",""))
		list.add_child(detail)
		if int(issue.runner_index) >= 0:
			list.add_child(_button("Edit runner %02d" % (int(issue.runner_index)+1),_edit_review_issue.bind(issue)))
	if mode == "field": modal_content.add_child(_button("Check paired comparison instead",func(): _show_setup_review("comparison")))

func _edit_review_issue(issue: Dictionary) -> void:
	_open_runner_editor(int(issue.runner_index))
	if str(issue.get("kind","")) == "feature":
		_show_assumptions()
		return
	if str(issue.get("kind","")) == "input":
		await get_tree().process_frame
		var required: Array = RaceData.skill_required_inputs(str(issue.skill_id),region)
		if not required.is_empty() and skill_detail_inputs.has(required[0]):
			var scroll: ScrollContainer = setup_tabs.get_child(1)
			scroll.ensure_control_visible(skill_detail_inputs[required[0]])
		return
	if not str(issue.get("skill_id","")).is_empty():
		_show_skill_picker()
		catalog_selected = true
		catalog_search.text = str(issue.skill_id)
		_refresh_catalog()

func _has_blocking_issues(issues: Array) -> bool:
	return issues.any(func(issue:Dictionary): return str(issue.get("severity","error")) != "info")

func _clear_modal() -> void:
	_commit_pending_inputs()
	scenario_name_input = null
	scenario_message_label = null
	scenario_list = null
	uma_build_name_input = null
	uma_build_message_label = null
	uma_build_list = null
	rating_game_input = null
	rating_message_label = null
	skill_updates_text = null
	skill_updates_check = null
	skill_updates_auto = null
	for child in modal_content.get_children():
		modal_content.remove_child(child)
		child.queue_free()

func _modal_heading(kicker: String, title: String) -> void:
	_clear_modal()
	modal.size = Vector2(850,600)
	var row = HBoxContainer.new()
	row.add_child(_label(kicker,12,ACCENT))
	_spacer(row)
	var close_button = _button("Close ×", modal.hide)
	row.add_child(close_button)
	modal_content.add_child(row)
	var heading = _label(title,32)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_content.add_child(heading)
	modal.show()
	close_button.grab_focus()

func _show_latest_results() -> void:
	if latest_result_kind == "batch" and not batch_results.is_empty():
		_show_batch_results()
	else:
		_show_results()

func _show_results() -> void:
	if last_results.is_empty():
		_modal_heading("RACE DESK", "Your finish line is waiting.")
		modal_content.add_child(_label("Complete a shared race or paired comparison to see results.\nEnter your Uma in the BUILDS tab.",18,MUTED))
		return
	var field_mode: bool = str(results_context.get("metadata",{}).get("mode",results_context.get("simulation_mode","comparison"))) == "field"
	var tied: bool = not field_mode and absf(float(results_context.get("margin",0.0))) < 0.0000000001
	var kicker: String = "SHARED FIELD  /  %d RUNNERS  /  SEED %d" % [last_results.size(),int(results_context.seed)] if field_mode else "SINGLE COMPARISON  /  SEED %d" % int(results_context.seed)
	_modal_heading(kicker, "The builds finish level." if tied else "%s finishes ahead." % str(last_results[0].name))
	var course_note = _label("%s · %s · %s" % [str(results_context.get("region","global")).to_upper(),results_context.course.name,results_context.condition],15,MUTED)
	course_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_content.add_child(course_note)
	var data_note = _label("Skill data: " + str(results_context.get("metadata", {}).get("data_revision", "bundled")).left(12), 12, MUTED)
	modal_content.add_child(data_note)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_content.add_child(scroll)
	var table = VBoxContainer.new()
	table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	table.add_theme_constant_override("separation",6)
	scroll.add_child(table)
	var winner_time: float = float(last_results[0].get("finish_time",0))
	for i in range(last_results.size()):
		var r: Dictionary = last_results[i]
		var row = HBoxContainer.new()
		var name_label = _label("%02d   %s" % [int(r.get("place",i+1)),r.name],18,Color(str(r.get("color","ffffff"))))
		name_label.custom_minimum_size.x = 275
		name_label.clip_text = true
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.tooltip_text = str(r.name)
		row.add_child(name_label)
		var timing = _label(_format_time(float(r.get("finish_time",0))),18)
		timing.custom_minimum_size.x = 125
		row.add_child(timing)
		row.add_child(_label("TIE" if tied else ("AHEAD" if i == 0 else "+%.2fs" % (float(r.get("finish_time",0))-winner_time)),16,ACCENT if i == 0 else MUTED))
		_spacer(row)
		row.add_child(_label(STRATEGIES[int(r.get("strategy",0))],14,MUTED))
		table.add_child(row)
	var margin_note = _label("Finish order comes from the shared field calculation. All listed opponents affect this race. The interaction model is an approximation, not the official game engine." if field_mode else "Margin: %+.3f lengths · positive favors build B\nFinish times use 1/15-second frames; the reference margin resolves close finishes." % float(results_context.get("margin",0.0)),15,MUTED)
	margin_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	table.add_child(margin_note)
	_model_warnings(table,results_context.get("metadata",{}).get("warnings",[]))
	var actions = HBoxContainer.new()
	actions.add_child(_button("Replay this race",_replay_result,true))
	actions.add_child(_button("Export CSV",_export_results))
	actions.add_child(_button("Edit field",_edit_after_results))
	modal_content.add_child(actions)
	modal_content.add_child(_button("Skill activations",_show_skill_activations))
	modal_content.add_child(_button("Accuracy & assumptions",_show_accuracy.bind(str(results_context.get("region","global")))))

func _activation_section(course: Dictionary, distance: float) -> String:
	var corners: Array = course.get("corners",[])
	for index in range(corners.size()):
		var corner: Dictionary = corners[index]
		if distance >= float(corner.start) and distance < float(corner.start) + float(corner.length):
			return "Final corner" if index == corners.size()-1 else "Corner section %d" % (index+1)
	var straights: Array = course.get("straights",[])
	if not straights.is_empty() and distance >= float(straights[-1].start): return "Final straight"
	return "Straight"

func _show_skill_activations(runner_filter: int = -1) -> void:
	_modal_heading("RACE REVIEW", "When skills activated")
	var field_mode: bool = str(results_context.get("metadata",{}).get("mode","comparison")) == "field"
	var lottery: bool = bool(results_context.get("course",{}).get("race_options",{}).get("skill_wisdom_check",true))
	var explanation: String = "Recorded at activation in this race. The ring shows an ongoing effect; Activated marks a new trigger."
	if not field_mode: explanation += " Paired comparison uses assumed opponent and rank conditions."
	if not lottery: explanation += " Wit activation lottery was OFF for this race; this is a condition test."
	var note = _label(explanation,14,MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_content.add_child(note)
	var filter = OptionButton.new()
	filter.custom_minimum_size.y = 42
	filter.add_item("All runners",-1)
	for runner in results_context.get("roster",[]):
		filter.add_item("#%02d  %s" % [int(runner.id)+1,runner.name],int(runner.id))
	filter.select(maxi(0,filter.get_item_index(runner_filter)))
	filter.item_selected.connect(func(index: int): _show_skill_activations.call_deferred(filter.get_item_id(index)))
	modal_content.add_child(filter)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_content.add_child(scroll)
	var list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",14)
	scroll.add_child(list)
	var shown: int = 0
	for event in results_context.get("skill_events",[]):
		if runner_filter >= 0 and int(event.get("runner_id",-1)) != runner_filter: continue
		shown += 1
		var title = _label("%s  ·  %s\n%s" % [_format_time(float(event.time)),str(event.runner),str(event.text).trim_suffix(" activated")],17,PAPER)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(title)
		var context: Dictionary = event.get("activation_context",{})
		if not context.is_empty():
			var distance: float = float(context.get("distance",0))
			var details: String = "%.1f m  ·  %s  ·  Position %d" % [distance,_activation_section(results_context.course,distance),int(context.get("rank",0))]
			var change: int = int(context.get("order_change",0))
			if change < 0: details += "  ·  Gained %d place%s" % [-change,"s" if change < -1 else ""]
			elif change > 0: details += "  ·  Lost %d place%s" % [change,"s" if change > 1 else ""]
			var detail = _label(details,14,ACCENT)
			detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			list.add_child(detail)
			var proximity: Dictionary = context.get("proximity", {})
			if not proximity.is_empty():
				var side_text := "ahead" if str(proximity.condition).begins_with("infront") else "behind"
				var pressure = _label("Pressure from %s %.2f s  ·  Gate %d at activation  ·  Gap %.2f m  ·  %.2f m across" % [side_text,float(proximity.seconds),int(proximity.gate),float(proximity.gap_m),float(proximity.lateral_m)],14,MUTED)
				pressure.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				list.add_child(pressure)
			if context.get("forced_by") != null and not str(context.get("forced_by","")).is_empty():
				list.add_child(_label("Activated by another skill: " + str(context.forced_by),14,MUTED))
			var rule = _label("Condition: " + str(context.get("condition","")) + ("\nEarlier requirement: " + str(context.precondition) if not str(context.get("precondition","")).is_empty() else ""),13,MUTED)
			rule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			rule.visible = false
			var toggle = _button("Show exact trigger rule",func(): rule.visible = not rule.visible)
			list.add_child(toggle)
			list.add_child(rule)
		else:
			list.add_child(_label("Activation time recorded; live condition details are unavailable for this result.",13,MUTED))
	if shown == 0:
		var empty = _label("No skills activated for this selection. Learned skills still need to meet their conditions and any activation lottery.",16,MUTED)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(empty)
	modal_content.add_child(_button("Back to results",_show_results))

func _edit_after_results() -> void:
	modal.hide()
	left_panel.show()
	setup_button.text = "Hide setup"

func _export_results() -> void:
	var path: String = "user://race-results.csv"
	var file = FileAccess.open(path,FileAccess.WRITE)
	if file == null:
		status_label.text = "Could not write results."
		return
	var field_mode: bool = str(results_context.get("metadata",{}).get("mode",results_context.get("simulation_mode","comparison"))) == "field"
	file.store_csv_line(PackedStringArray(["place","runner","time_seconds","strategy","seed","course","distance","condition","region","reference_commit","data_revision","margin_lengths_B_minus_A","skills","simulation_mode","actual_runners"]))
	for i in range(last_results.size()):
		var r: Dictionary = last_results[i]
		# Prefix spreadsheet formulas in user-entered runner names.
		var safe_name: String = str(r.name)
		if safe_name.begins_with("=") or safe_name.begins_with("+") or safe_name.begins_with("-") or safe_name.begins_with("@"):
			safe_name = "'" + safe_name
		var place: String = "tie" if not field_mode and absf(float(results_context.get("margin",0.0))) < 0.0000000001 else str(r.get("place",i+1))
		file.store_csv_line(PackedStringArray([place,safe_name,str(r.get("finish_time",0)),STRATEGIES[int(r.get("strategy",0))],str(results_context.seed),str(results_context.course.name),str(results_context.course.distance),str(results_context.condition),str(results_context.get("region","global")),str(results_context.get("metadata",{}).get("commit","")),str(results_context.get("metadata",{}).get("data_revision","")),"" if field_mode else str(results_context.get("margin",0.0))," ".join(PackedStringArray(r.get("skills",[]))),"field" if field_mode else "comparison",str(results_context.roster.size())]))
	file.close()
	var snapshot = FileAccess.open("user://race-results.json",FileAccess.WRITE)
	if snapshot != null:
		snapshot.store_string(JSON.stringify({"setup":results_context,"results":last_results},"\t"))
		snapshot.close()
	modal_content.add_child(_label("Saved: " + ProjectSettings.globalize_path(path),12,ACCENT))

func _start_batch() -> void:
	if running or batch_running or preparing: return
	_commit_pending_inputs()
	_flush_setup()
	var issues: Array[Dictionary] = RaceData.setup_issues(roster,region,"comparison",race_options)
	if _has_blocking_issues(issues):
		batch_error = "This setup needs attention before it can run."
		_show_setup_review("comparison",issues)
		return
	pending_batch_context = _snapshot_setup("comparison")
	batch_running = true
	_set_editable(false)
	main_button.disabled = true
	replay_button.disabled = true
	_modal_heading("PAIRED BUILD TEST  /  %d SAMPLES" % sample_count, "Testing your builds…")
	modal_content.add_child(_label("Using Umalator's matched random samples.\nThis can take a while on a phone.\nThe result applies to these course and trigger assumptions.",18,MUTED))
	_add_cancel_button()
	var roster_copy: Array = pending_batch_context.roster
	var course_copy: Dictionary = pending_batch_context.course
	var condition_copy: String = pending_batch_context.condition
	var seed_copy: int = pending_batch_context.seed
	var count_copy: int = pending_batch_context.sample_count
	var skill_data_copy: Dictionary = pending_batch_context.get("skill_data", {}).duplicate(true)
	var worker_engine = RaceEngine.new()
	worker_engine.skill_data_override = skill_data_copy
	batch_engine = worker_engine
	batch_thread = Thread.new()
	var thread_error: Error = batch_thread.start(func():
		var result_rows: Array = worker_engine.run_batch(roster_copy,course_copy,condition_copy,seed_copy,count_copy)
		return {"results":result_rows,"summary":worker_engine.batch_summary,"error":worker_engine.error,"metadata":worker_engine.metadata}
	)
	if thread_error != OK:
		batch_thread = null
		batch_engine = null
		batch_running = false
		_set_editable(true)
		main_button.disabled = false
		replay_button.disabled = last_race_setup.is_empty()
		pending_batch_context = {}
		_show_simulation_error("Could not start the comparison worker. Try again.")

func _show_batch_results() -> void:
	_modal_heading("BUILD ANALYSIS  /  %d SAMPLES" % int(batch_context.get("sample_count",sample_count)), "Compare the difference.")
	var saved_course: Dictionary = batch_context.get("course",{})
	modal_content.add_child(_label("Skill data: " + str(batch_context.get("metadata", {}).get("data_revision", "bundled")).left(12), 12, MUTED))
	var course_note = _label("%s · %s · %s · seed %d" % [str(batch_context.get("region","global")).to_upper(),saved_course.get("name",""),batch_context.get("condition",""),int(batch_context.get("seed",0))],14,MUTED)
	course_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_content.add_child(course_note)
	var context_note = _label("These are paired sample outcomes, not full-field in-game win probabilities.",15,MUTED)
	context_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_content.add_child(context_note)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_content.add_child(scroll)
	var table = VBoxContainer.new()
	table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	table.add_theme_constant_override("separation",10)
	scroll.add_child(table)
	for r in batch_results:
		var row = HBoxContainer.new()
		var name_label = _label(str(r.name),18)
		name_label.custom_minimum_size.x = 250
		name_label.clip_text = true
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.tooltip_text = str(r.name)
		row.add_child(name_label)
		row.add_child(_label("%d ahead" % int(r.get("wins",0)),18,ACCENT))
		_spacer(row)
		var rate: float = float(r.get("win_rate",0)) * 100.0
		row.add_child(_label("%.1f%%  ·  avg %s" % [rate,_format_time(float(r.get("mean_time",0)))],16,MUTED))
		table.add_child(row)
		table.add_child(_label("Stamina survives: %.1f%% · full final spurt: %.1f%%" % [float(r.get("stamina_survival_rate",0))*100.0,float(r.get("full_spurt_rate",0))*100.0],14,MUTED))
	var summary_text = _label(_describe_batch(),17,ACCENT)
	summary_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	table.add_child(summary_text)
	_model_warnings(table,batch_summary.get("warnings",[]))
	modal_content.add_child(_button("Accuracy & assumptions",_show_accuracy.bind(str(batch_context.get("region","global")))))

func _show_help() -> void:
	_modal_heading("WELCOME TO BUILD LAB", "Test the Uma you trained.")
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_content.add_child(scroll)
	var help = _label("1   Choose Global or Japanese, your course and race conditions.\n2   In BUILDS, enter the exact stats shown in your game.\n3   Match the outfit, unique level, strategy, three aptitudes and mood.\n4   Search and select the real skill IDs your Uma has learned.\n5   Choose 2, 9, 12 or 18 actual runners; edit each example opponent.\n6   Use Check setup to review all selected skills before starting.\n7   Start race runs a Global or Japanese field with live traffic. Compare builds tests runners 01 and 02 using the paired model, including Japanese profiles.\n\nChanges save automatically on this device. Wait for Saved before closing; closing or switching away also saves the last value typed. A backup can recover a damaged save. The arrows above the tabs switch the Uma being edited.\n\nSpace: pause / resume    C: camera    R: replay    Esc: close / pause\nAndroid: touch controls; use landscape orientation.\n\nThe pinned community engine provides the calculations.\nThe 3D runners and reconstructed course provide the replay.\nRead Accuracy & assumptions before interpreting competitive results.",17,PAPER)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(help)
	modal_content.add_child(_button("Accuracy & assumptions",_show_accuracy))
	modal_content.add_child(_button("Skill data & automatic updates", _show_skill_updates))
	modal_content.add_child(_button("Sound: on / off",_toggle_sound))

func _setup_skill_updates() -> void:
	skill_updates = SkillUpdateService.new()
	skill_updates.configure({}, "" if test_mode or smoke_test else "user://skill-updates-v1.json", false)
	skill_updates.status_changed.connect(_on_skill_update_status)
	skill_updates.candidate_ready.connect(_on_skill_update_candidate)
	add_child(skill_updates)
	for profile in ["global", "jp"]:
		var pack: Dictionary = SkillDataStore.pack_for(profile)
		if not pack.is_empty(): skill_updates.update_installed_baseline(profile, pack)
	if not test_mode and not smoke_test: skill_updates.start()

func _on_skill_update_status(profile: String, _status: Dictionary) -> void:
	if profile == region: _refresh_skill_update_ui()

func _on_skill_update_candidate(profile: String, pack: Dictionary) -> void:
	# A request already in flight may finish after the user chooses rollback or
	# disables automatic updates. Its late response must not undo that choice.
	if bool(held_skill_updates.get(profile, false)): return
	var installed: Dictionary = SkillDataStore.pack_for(profile)
	if str(installed.get("source_revision", RaceData.metadata(profile).get("revision", ""))) == str(pack.get("source_revision", "")):
		return
	pending_skill_updates[profile] = pack
	skill_update_notice[profile] = "Compatible data downloaded. It will be validated and applied after this comparison." if _editing_locked() else "Validating the downloaded skill data…"
	if not _editing_locked(): _apply_pending_skill_updates()
	_refresh_skill_update_ui()

func _apply_pending_skill_updates() -> void:
	if _editing_locked(): return
	for profile in pending_skill_updates.keys():
		var pack: Dictionary = pending_skill_updates[profile]
		var result: Dictionary = SkillDataStore.install(pack, profile)
		if bool(result.get("ok", false)):
			RaceData.invalidate(profile)
			skill_updates.update_installed_baseline(profile, pack)
			skill_update_notice[profile] = "Skill data updated. Review your selected skills before the next comparison. Existing replays retain their original data."
			if profile == region:
				_load_runner_editor()
				if is_instance_valid(catalog_list) and catalog_list.is_inside_tree() and modal.visible: _refresh_catalog()
				status_label.text = skill_update_notice[profile]
		else:
			skill_update_notice[profile] = "Update not applied: " + str(result.get("error", "Validation failed.")) + " Your active data has been kept."
	pending_skill_updates.clear()
	_refresh_skill_update_ui()

func _show_skill_updates() -> void:
	_modal_heading("SKILL DATA  /  " + region.to_upper(), "Keep your skill library current.")
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_content.add_child(scroll)
	skill_updates_text = _label("", 16, PAPER)
	skill_updates_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	skill_updates_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(skill_updates_text)
	skill_updates_auto = CheckBox.new()
	skill_updates_auto.text = "Check daily while the app is open; apply compatible skill data"
	skill_updates_auto.button_pressed = bool(skill_updates.auto_check_enabled)
	skill_updates_auto.add_theme_font_size_override("font_size", 16)
	skill_updates_auto.toggled.connect(_set_automatic_skill_updates)
	modal_content.add_child(skill_updates_auto)
	var buttons = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	skill_updates_check = _button("Check now", _check_skill_updates)
	buttons.add_child(skill_updates_check)
	buttons.add_child(_button("Use bundled data", _restore_bundled_skill_data))
	modal_content.add_child(buttons)
	_refresh_skill_update_ui()

func _check_skill_updates() -> void:
	skill_update_notice.erase(region)
	held_skill_updates.erase(region)
	skill_updates.check_now(region, true)

func _set_automatic_skill_updates(enabled: bool) -> void:
	for profile in ["global", "jp"]:
		if enabled: held_skill_updates.erase(profile)
		else:
			held_skill_updates[profile] = true
			pending_skill_updates.erase(profile)
	skill_updates.set_auto_check(enabled)

func _restore_bundled_skill_data() -> void:
	if _editing_locked():
		skill_update_notice[region] = "Finish the current comparison before changing skill data."
	else:
		var result: Dictionary = SkillDataStore.use_bundled(region)
		if bool(result.get("ok", false)):
			held_skill_updates[region] = true
			pending_skill_updates.erase(region)
			RaceData.invalidate(region)
			skill_updates.update_installed_baseline(region, {})
			skill_updates.set_auto_check(false)
			_load_runner_editor()
			skill_update_notice[region] = "Bundled data restored. Automatic checks are off until you enable them again. Your builds and previous results are preserved."
		else:
			skill_update_notice[region] = str(result.get("error", "Could not restore bundled data."))
	_refresh_skill_update_ui()

func _refresh_skill_update_ui() -> void:
	if skill_updates == null: return
	var status: Dictionary = skill_updates.get_status(region)
	var state: String = str(status.get("state", "idle"))
	if is_instance_valid(skill_updates_button):
		skill_updates_button.text = "Checking…" if state == "checking" else ("Skill data !" if state in ["error", "updates_available"] or not SkillDataStore.error_for(region).is_empty() else "Skill data")
	if not is_instance_valid(skill_updates_text): return
	var metadata: Dictionary = RaceData.metadata(region)
	var lines: PackedStringArray = []
	lines.append("ACTIVE LIBRARY   •   %s" % region.to_upper())
	lines.append("%d available skills  •  %d outfits" % [int(metadata.get("available_skill_count", 0)), int(metadata.get("available_outfit_count", 0))])
	lines.append("%s\nData revision: %s" % [str(metadata.get("snapshot_label", "Bundled skill library")), str(metadata.get("source_revision", metadata.get("revision", "Unknown")))])
	if not str(metadata.get("global_live_snapshot", "")).is_empty(): lines.append("Availability snapshot: " + str(metadata.global_live_snapshot))
	match state:
		"checking": lines.append("\nChecking the community source for new skills, effects and availability…")
		"current": lines.append("\nNo newer data found in the checked source. This does not confirm that every current game release is covered.")
		"updates_available": lines.append("\nNew source data was found. An app update is required for changed engine rules." if bool(status.get("requires_app_update", false)) else "\nNew source data was found. Compatible definitions are validated before they become selectable.")
		"error": lines.append("\nCheck failed: " + str(status.get("error", "Could not reach the data source.")) + "\nThe active library is unchanged; freshness could not be confirmed.")
		_: lines.append("\nNot checked in this session. You can continue racing offline.")
	var checked_at: int = int(status.get("last_success_at", 0))
	if checked_at > 0: lines.append("Last successful check: " + Time.get_datetime_string_from_unix_time(checked_at).replace("T", " ") + " UTC")
	if not str(status.get("remote_committed_at", "")).is_empty(): lines.append("Source published: " + str(status.remote_committed_at))
	if not str(status.get("remote_revision", "")).is_empty(): lines.append("Checked source revision: " + str(status.remote_revision))
	if skill_update_notice.has(region): lines.append("\n" + str(skill_update_notice[region]))
	if not SkillDataStore.error_for(region).is_empty(): lines.append("\n" + SkillDataStore.error_for(region))
	var diff: Dictionary = status.get("diff", {})
	var counts: Dictionary = status.get("counts", {})
	if not counts.is_empty():
		var changes: PackedStringArray = []
		for key in counts:
			if int(counts[key]) > 0: changes.append("%s: %d" % [str(key).replace("_", " ").capitalize(), int(counts[key])])
		if not changes.is_empty(): lines.append("\nSource changes\n" + "\n".join(changes))
		for key in ["added", "newly_available", "changed_definitions"]:
			var rows: Array = diff.get(key, [])
			for row in rows.slice(0, 5): lines.append("• %s — %s (%s)" % [str(row.get("name", row.get("id", "Skill"))), str(key).replace("_", " "), str(row.get("id", ""))])
	lines.append("\nUpdates use TheCing/uma-tools, a community data source. Its publication date can lag the Global game. Japanese data is kept separate.")
	lines.append("Compatible skill updates are installed automatically. New race rules require an app update. Skills with effects this simulator cannot handle remain disabled.")
	lines.append("Updates wait for a comparison to finish. Saved replays keep their original skill definitions. Automatic checks run while this app is open; an internet connection is only needed for checking and downloading.")
	skill_updates_text.text = "\n".join(lines)
	if is_instance_valid(skill_updates_check): skill_updates_check.disabled = state == "checking"
	if is_instance_valid(skill_updates_auto): skill_updates_auto.set_pressed_no_signal(bool(skill_updates.auto_check_enabled))

func _toggle_sound() -> void:
	audio_enabled = not audio_enabled
	status_label.text = "Sound on" if audio_enabled else "Sound off"
	if audio_enabled: _tone(660,0.12)

func _tone(frequency: float, duration: float) -> void:
	if not audio_enabled or sound_player == null: return
	var rate: int = 22050
	var count: int = int(duration * rate)
	var bytes = PackedByteArray()
	bytes.resize(count * 2)
	for i in range(count):
		var envelope: float = sin(PI * float(i) / float(count))
		var sample: int = int(sin(TAU * frequency * float(i) / rate) * 6500 * envelope)
		bytes.encode_s16(i * 2,sample)
	var stream = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = bytes
	sound_player.stream = stream
	sound_player.play()

func _format_time(seconds: float) -> String:
	var ticks: int = int(round(maxf(0.0,seconds)*100.0))
	return "%02d:%02d.%02d" % [ticks/6000,(ticks/100)%60,ticks%100]

func _capture(filename: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless": return
	var image: Image = get_viewport().get_texture().get_image()
	image.save_png(capture_dir.path_join(filename))
