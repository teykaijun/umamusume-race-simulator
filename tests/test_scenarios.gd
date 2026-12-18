extends SceneTree
## Test complete portable scenarios using isolated paths and the actual editor.
const Main = preload("res://scripts/main.gd")
const Scenarios = preload("res://scripts/scenario_store.gd")
const Store = preload("res://scripts/setup_store.gd")
const Data = preload("res://scripts/race_data.gd")
var checks: int = 0
var failures: int = 0
var app
var directory: String

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _type(input: SpinBox, text: String) -> void:
	input.get_line_edit().text = text
	input.get_line_edit().text_changed.emit(text)

func _new_app() -> void:
	app = Main.new()
	app.test_mode = true
	app.allow_test_persistence = true
	app.setup_storage_path = directory.path_join("working/setup.json")
	app.scenarios_directory = directory.path_join("scenarios")
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--test-size="):
			var dimensions: PackedStringArray = arg.trim_prefix("--test-size=").split("x")
			root.size = Vector2i(int(dimensions[0]), int(dimensions[1]))
	directory = ProjectSettings.globalize_path("res://builds/test-reports/scenarios-%d" % Time.get_ticks_usec())
	_new_app()
	await process_frame
	_expect(is_instance_valid(app.scenarios_button) and not app.scenarios_button.disabled, "Save/load scenarios is reachable from both editor tabs")
	app._change_region(1)
	app._set_field_size(18)
	app._select_runner(17)
	app._rename_runner("Reserved Uma 日本語")
	app._set_skill_detail(31, "training_wins")
	app._set_skill_detail(430000, "fan_count")
	app._set_skill_detail(3, "team_id")
	app._set_skill_detail(12, "popularity")
	app._set_skill_detail(42, "arc_potential")
	app.roster[17].skills = ["future-jp-skill"]
	_type(app.stat_inputs.power, "1931")
	app._set_field_size(9)
	app._select_runner(8)
	app._rename_runner("Scenario runner")
	app._set_aptitude(0, "distance_aptitude")
	app._set_aptitude(2, "surface_aptitude")
	app._set_mood(1)
	app._set_race_option("weather", 3)
	app._set_race_option("season", 4)
	app._set_race_option("time", 3)
	app._set_race_option("field_dueling", false)
	app._set_race_option("lane_movement", false)
	app._change_condition(3)
	app._change_seed(88341)
	app._set_sample_count(75)
	app.setup_tabs.current_tab = 1
	app._show_scenarios()
	app.scenario_name_input.text = "Tokyo test 日本語 / closers"
	_type(app.stat_inputs.speed, "1857")
	app._save_scenario_copy()
	var listed: Dictionary = Scenarios.list_saved(app.scenarios_directory)
	_expect(listed.ok and listed.rows.size() == 1, "Save copy creates one discoverable JSON scenario")
	var first_path: String = str(listed.rows[0].path)
	var original_text: String = FileAccess.get_file_as_string(first_path)
	var first: Dictionary = listed.rows[0].data
	_expect(first.scenario.name == "Tokyo test 日本語 / closers" and first.region == "jp", "JSON retains Unicode scenario names and server selection")
	_expect(first.roster.size() == 9 and first.reserve_roster.size() == 18 and first.reserve_roster[17].power == 1931, "The whole active and inactive field is saved, including final typed values")
	_expect(first.roster[8].speed == 1857 and first.roster[8].surface_aptitude == "B" and first.roster[8].distance_aptitude == "S" and first.roster[8].mood == 1, "Raw stats, independent aptitudes and mood round-trip")
	_expect(first.reserve_roster[17].skills == ["future-jp-skill"] and first.reserve_roster[17].training_wins == 31 and first.reserve_roster[17].fan_count == 430000 and first.reserve_roster[17].team_id == 3 and first.reserve_roster[17].popularity == 12 and first.reserve_roster[17].arc_potential == 42, "Unknown skill IDs and every conditional skill input remain in the file")
	_expect(first.race_options == app.race_options and first.seed == 88341 and first.condition == "Heavy" and first.sample_count == 75, "All race options, seed, ground and sample count round-trip")
	_expect(first.selected_runner == 8 and first.setup_tab == 1 and first.course_id == app.courses[app.course_index].id, "Course ID, selected runner and editor tab are portable")
	app._save_scenario_copy()
	listed = Scenarios.list_saved(app.scenarios_directory)
	_expect(listed.rows.size() == 2 and listed.rows[0].path != listed.rows[1].path and FileAccess.get_file_as_string(first_path) == original_text, "Saving the same name twice never replaces the older scenario")
	var exported: String = directory.path_join("external/scenario.json")
	_expect(Scenarios.write_file(exported, first).ok and Scenarios.read_file(exported).data == first, "An external JSON export is independently readable with all fields intact")
	app._export_scenario_current()
	_expect(app.scenario_dialog_busy and app.scenario_dialog.file_mode == FileDialog.FILE_MODE_SAVE_FILE, "Export opens a save picker and locks setup changes until it closes")
	var picker_export: String = directory.path_join("external/picker-export.json")
	app.scenario_dialog.file_selected.emit(picker_export)
	_expect(not app.scenario_dialog_busy and app.scenario_dialog == null and Scenarios.read_file(picker_export).data.roster == first.roster, "Choosing a destination in the UI writes a complete JSON file and releases the picker")
	app._import_scenario_file()
	_expect(app.scenario_dialog.file_mode == FileDialog.FILE_MODE_OPEN_FILE, "Import selects one JSON file")
	app.scenario_dialog.canceled.emit()
	_expect(not app.scenario_dialog_busy and app.scenario_dialog == null and app.roster == first.roster, "Cancelling a file picker retains the setup and returns editor access")
	app._import_scenario_file()
	app.scenario_dialog.file_selected.emit(picker_export)
	_expect(app.modal.visible and not app.scenario_dialog_busy and app.roster == first.roster, "Selecting an import opens the preview without applying the scenario")
	app._show_scenarios()
	# A legacy setup file is importable too, without requiring scenario metadata.
	var legacy: Dictionary = first.duplicate(true)
	legacy.erase("scenario")
	_expect(Scenarios.decode(JSON.stringify(legacy)).ok, "Existing setup.json files remain importable")
	_expect(Scenarios.decode(String.chr(0xfeff) + JSON.stringify(first)).ok, "UTF-8 BOM JSON files from external editors are accepted")
	for broken in ["{broken", "[]", "null", "{}", '{"version":99}', JSON.stringify({"scenario":{"format":Scenarios.FORMAT,"version":2}})]:
		_expect(not Scenarios.decode(broken).ok, "Malformed or unsupported documents are rejected without a setup")
	var invalid: Dictionary = first.duplicate(true)
	invalid.roster[0].speed = "not a stat"
	_expect(not Scenarios.validate_document(invalid).ok, "Invalid nested build data cannot reach the editor")
	var malicious_name: Dictionary = first.duplicate(true)
	malicious_name.scenario.saved_at_utc = "../../outside\\folder"
	malicious_name.scenario.name = "../reserved:name"
	_expect(Scenarios.suggested_filename(malicious_name).get_file() == Scenarios.suggested_filename(malicious_name), "Imported metadata cannot make a suggested filename escape its chosen folder")
	app._change_region(0)
	app._set_field_size(2)
	app._select_runner(0)
	app._rename_runner("Working setup that must survive")
	_type(app.seed_input, "99772")
	app._commit_pending_inputs()
	var before: Dictionary = app._setup_payload().duplicate(true)
	app._preview_scenario_file(first_path)
	await _layout("load preview")
	_expect(app._setup_payload() == before, "Opening an import preview does not replace the working setup")
	app.modal.hide()
	_expect(app._setup_payload() == before, "Cancelling import keeps all current edits")
	app._preview_scenario_file(directory.path_join("missing.json"))
	_expect(app._setup_payload() == before and "could not be opened" in app.scenario_message_label.text, "An unreadable import leaves the working setup unchanged and shows the problem")
	app._preview_scenario_file(first_path)
	_expect(app._load_scenario_document(first), "Confirmed scenario loads after a verified recovery copy")
	_expect(app.region == "jp" and app.region_picker.selected == 1 and app.roster == first.roster and app.field_roster_cache == first.reserve_roster, "Loading restores the full regional roster and reserves")
	_expect(app.course_picker.selected == first.course and app.condition_picker.selected == 3 and app.seed_input.value == first.seed and app.sample_input.value == 75, "Visible race controls agree with the loaded scenario")
	_expect(app.selected_runner == 8 and app.runner_picker.selected == 8 and app.stat_inputs.speed.value == 1857 and app.setup_tabs.current_tab == 1, "Visible runner controls and selection agree with the loaded scenario")
	_expect(not app.running and not app.race_started and app.engine.course.region == "jp" and app.world._runners.size() == 9, "Track, preview runners and race engine reset to the imported setup")
	var recovery_rows: Array = Scenarios.list_saved(app.scenarios_directory).rows.filter(func(row: Dictionary): return row.ok and row.data.get("scenario", {}).get("kind", "") == "recovery")
	_expect(recovery_rows.size() == 1 and recovery_rows[0].data.roster == before.roster and recovery_rows[0].data.seed == 99772 and recovery_rows[0].data.reserve_roster == before.reserve_roster, "Loading archives the previous working scenario including pending edits")
	_expect(FileAccess.get_file_as_string(first_path) == original_text, "Loading leaves the source JSON file byte-for-byte unchanged")
	_expect(Store.read_saved(app.setup_storage_path, Data.default_roster(), Data.courses()).data.roster == first.roster and not app.setup_dirty, "Loaded scenarios become the verified current autosave")
	app._show_scenarios()
	await _layout("saved library")
	app._show_scenario_json()
	await _layout("JSON text")
	var json_edit: TextEdit = null
	for child in app.modal_content.get_children():
		if child is TextEdit: json_edit = child
	_expect(json_edit != null and Scenarios.decode(json_edit.text).data.roster == first.roster, "Portable JSON text exposes a complete valid scenario without a platform file picker")
	app.modal.hide()
	var snapshot: Dictionary = app._setup_payload().duplicate(true)
	var blocker = FileAccess.open(directory.path_join("blocked-folder"), FileAccess.WRITE)
	blocker.store_string("not a directory")
	blocker.close()
	var normal_directory: String = app.scenarios_directory
	app.scenarios_directory = directory.path_join("blocked-folder/scenarios")
	_expect(not app._load_scenario_document(first) and app._setup_payload() == snapshot, "If preserving the current setup fails, loading stops without changing any setting")
	app.scenarios_directory = normal_directory
	app.running = true
	var count_before: int = Scenarios.list_saved(normal_directory).rows.size()
	_expect(not app._load_scenario_document(first) and Scenarios.list_saved(normal_directory).rows.size() == count_before, "Loading cannot replace a setup during a race")
	app.running = false
	app.queue_free()
	await process_frame
	_new_app()
	await process_frame
	_expect(app.region == "jp" and app.roster == first.roster and app.field_roster_cache == first.reserve_roster, "Closing and reopening restores the loaded scenario with its reserves")
	app._set_field_size(18)
	_expect(app.roster[17].name == "Reserved Uma 日本語" and app.roster[17].skills == ["future-jp-skill"], "Expanding the field after reopening restores hidden runner builds")
	app.queue_free()
	await process_frame
	print("%s: %d scenario save/load checks" % ["PASS" if failures == 0 else "FAIL", checks])
	quit(0 if failures == 0 else 1)

func _layout(context: String) -> void:
	await process_frame
	await process_frame
	var viewport := Rect2(Vector2.ZERO, app.ui.size)
	_expect(viewport.encloses(app.modal.get_global_rect()), context + " stays inside the viewport")
	for child in app.modal_content.get_children():
		_expect(app.modal.get_global_rect().grow(1).encloses(child.get_global_rect()), context + " content fits the modal")
