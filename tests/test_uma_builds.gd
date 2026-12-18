extends SceneTree
## Portable individual Uma builds must never replace the surrounding scenario.
const Main = preload("res://scripts/main.gd")
const Builds = preload("res://scripts/uma_build_store.gd")
const Scenarios = preload("res://scripts/scenario_store.gd")
const Store = preload("res://scripts/setup_store.gd")
const Data = preload("res://scripts/race_data.gd")
var app
var directory: String
var checks: int = 0
var failures: int = 0

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _new_app() -> void:
	app = Main.new()
	app.test_mode = true
	app.allow_test_persistence = true
	app.setup_storage_path = directory.path_join("working/setup.json")
	app.scenarios_directory = directory.path_join("scenarios")
	app.uma_builds_directory = directory.path_join("uma-builds")
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--test-size="):
			var dimensions: PackedStringArray = arg.trim_prefix("--test-size=").split("x")
			root.size = Vector2i(int(dimensions[0]), int(dimensions[1]))
	directory = ProjectSettings.globalize_path("res://builds/test-reports/uma-builds-%d" % Time.get_ticks_usec())
	_new_app()
	await process_frame
	app._open_runner_editor(0)
	_expect(is_instance_valid(app.uma_builds_button) and not app.uma_builds_button.disabled, "Build library is accessible next to the selected runner")
	app._rename_runner("Suzuka 日本語")
	app._select_outfit("100201")
	app.star_input.value = 5
	app.unique_input.value = 6
	app._set_strategy(3)
	app._set_mood(3)
	app._set_aptitude(0, "distance_aptitude")
	app._set_aptitude(2, "surface_aptitude")
	app._set_aptitude(3, "strategy_aptitude")
	for key in ["speed", "stamina", "power", "guts", "wisdom"]: app._set_stat({"speed":1857,"stamina":1303,"power":1841,"guts":1733,"wisdom":1409}[key], key)
	app.roster[0].skills = ["100021", "200351", "future-global-skill"]
	for key in ["training_wins", "fan_count", "team_id", "popularity", "arc_potential", "legendary_inn", "team_rank_s", "performance_levels"]:
		app._set_skill_detail({"training_wins":43,"fan_count":445566,"team_id":3,"popularity":8,"arc_potential":12,"legendary_inn":1,"team_rank_s":1,"performance_levels":31}[key], key)
	app._load_runner_editor()
	app._open_uma_builds()
	app.uma_build_name_input.text = "Suzuka · distance test 日本語"
	# Saving directly after typing commits a stat even without Enter/focus change.
	app.stat_inputs.speed.get_line_edit().text = "1958"
	app.stat_inputs.speed.get_line_edit().text_changed.emit("1958")
	app._save_uma_build_copy()
	var rows: Array = Builds.list_saved(app.uma_builds_directory).rows
	_expect(rows.size() == 1 and rows[0].ok, "Saving creates one verified, discoverable Uma JSON file")
	var path: String = str(rows[0].path)
	var original_text: String = FileAccess.get_file_as_string(path)
	var saved: Dictionary = rows[0].data
	_expect(saved.name == "Suzuka · distance test 日本語" and saved.region == "global" and saved.uma.name == "Suzuka 日本語", "Build and runner names, Unicode and server profile remain independent")
	for key in Builds.BUILD_KEYS: _expect(saved.uma[key] == app.roster[0][key], "Portable build retains " + key)
	_expect(saved.uma.speed == 1958 and saved.uma.skills == ["100021", "200351", "future-global-skill"], "Pending stats and unknown learned IDs are retained exactly")
	for key in ["id", "color", "hair", "course", "course_id", "race_options", "seed", "roster"]:
		_expect(not saved.has(key) and not saved.uma.has(key), "Individual build omits scenario/gate field " + key)
	app._save_uma_build_copy()
	rows = Builds.list_saved(app.uma_builds_directory).rows
	_expect(rows.size() == 2 and rows[0].path != rows[1].path and FileAccess.get_file_as_string(path) == original_text, "Repeated names create separate copies without overwriting the previous build")
	await _layout("build library")
	app._export_uma_build_current()
	_expect(app.scenario_dialog_busy and app.scenario_dialog.file_mode == FileDialog.FILE_MODE_SAVE_FILE and "Uma" in app.scenario_dialog.title, "Build export uses the shared picker with the individual document type")
	var exported: String = directory.path_join("external/uma.json")
	app.scenario_dialog.file_selected.emit(exported)
	_expect(not app.scenario_dialog_busy and Builds.read_file(exported).data.uma == saved.uma, "Choosing a destination exports a complete individual build")
	app._import_uma_build_file()
	_expect(app.scenario_dialog.file_mode == FileDialog.FILE_MODE_OPEN_FILE, "Build import opens one JSON file")
	app.scenario_dialog.canceled.emit()
	_expect(not app.scenario_dialog_busy and app.roster[0].speed == 1958, "Cancelling the picker preserves the working build")
	app._show_scenario_json("build")
	await _layout("Uma JSON text")
	var editor: TextEdit = null
	for child in app.modal_content.get_children():
		if child is TextEdit: editor = child
	_expect(editor != null and Builds.decode(editor.text).data.uma == saved.uma, "JSON text is a complete individual Uma document")
	app.modal.hide()
	_expect(Builds.decode(String.chr(0xfeff) + original_text).ok, "UTF-8 BOM files work in individual build import")
	_expect(not Scenarios.decode(original_text).ok and not Builds.decode(JSON.stringify(Scenarios.document(app._setup_payload(), "Race"))).ok, "Individual builds and complete race scenarios cannot be confused")
	for malformed in ["{", "[]", "null", "{}", JSON.stringify({"format":Builds.FORMAT,"version":99}), JSON.stringify({"format":Builds.FORMAT,"version":1,"region":"other","uma":saved.uma})]:
		_expect(not Builds.decode(malformed).ok, "Malformed and unsupported Uma files are rejected")
	var bad: Dictionary = saved.duplicate(true)
	bad.uma.skills = "not an array"
	_expect(not Builds.validate_document(bad).ok, "Invalid learned-skill types are rejected")
	bad = saved.duplicate(true)
	bad.uma.speed = "not a stat"
	_expect(not Builds.write_file(exported, bad).ok and Builds.read_file(exported).data.uma == saved.uma, "A rejected export cannot replace the previous valid file")
	for invalid_version in [null, "1", true, [], {}, 2, 1.5]:
		bad = saved.duplicate(true)
		bad.version = invalid_version
		_expect(not Builds.validate_document(bad).ok, "Malformed format versions are rejected without runtime errors")
	bad = saved.duplicate(true)
	bad.name = "a".repeat(16 * 1024 * 1024)
	_expect(not Builds.write_file(exported, bad).ok and Builds.read_file(exported).data.uma == saved.uma, "Oversized JSON is rejected before replacing a valid export")
	# Overwriting a chosen external destination keeps a verified previous version.
	var changed: Dictionary = saved.duplicate(true)
	changed.uma.speed = 1234
	_expect(Builds.write_file(exported, changed).ok and Builds.read_file(exported + ".bak").data.uma.speed == 1958, "External overwrite retains the previous JSON in a backup")
	var corrupt_path: String = directory.path_join("external/unreadable.json")
	var broken_file = FileAccess.open(corrupt_path, FileAccess.WRITE)
	broken_file.store_string("{broken")
	broken_file.close()
	_expect(Builds.write_file(corrupt_path, saved).ok and FileAccess.get_file_as_string(corrupt_path + ".corrupt") == "{broken", "An unreadable destination is preserved before an explicitly chosen overwrite")
	bad = saved.duplicate(true)
	bad.saved_at_utc = "../../outside\\folder"
	bad.name = "../reserved:name"
	_expect(Builds.suggested_filename(bad).get_file() == Builds.suggested_filename(bad), "Imported metadata cannot escape the chosen folder through its filename")
	# Load a different scenario and reuse the existing build library in its slot 9.
	var second: Dictionary = Scenarios.document(app._setup_payload(), "A different JP scenario")
	second.region = "jp"
	second.roster = Data.default_field_roster(9, "jp")
	second.reserve_roster = Data.default_field_roster(18, "jp")
	second.reserve_roster[17].name = "Keep the reserve"
	second.reserve_roster[17].speed = 2543
	second.selected_runner = 8
	second.setup_tab = 1
	second.course_id = "10501"
	second.condition = "Soft"
	second.seed = 89117
	second.sample_count = 100
	second.race_options.weather = 3
	second.race_options.season = 4
	second.race_options.time = 4
	second.race_options.field_dueling = false
	_expect(app._load_scenario_document(second), "Another saved race scenario can be loaded before reusing an Uma")
	var before: Dictionary = app._setup_payload().duplicate(true)
	_expect(app.region == "jp" and app.selected_runner == 8 and Builds.list_saved(app.uma_builds_directory).rows.size() == 2, "The same Uma library is available after switching scenarios and profiles")
	app._open_uma_builds()
	app._import_uma_build_file()
	app.scenario_dialog.file_selected.emit(path)
	await _layout("Uma load preview")
	_expect(app._setup_payload() == before, "Import preview keeps every race setting and build unchanged")
	var preview_text: String = _label_text(app.modal_content)
	_expect("keeps its JP profile" in preview_text and "future-global-skill" in preview_text and "1958" in preview_text, "Preview shows cross-profile handling, preserved unknown skills and loaded stats")
	app.modal.hide()
	_expect(app._setup_payload() == before, "Cancelling the preview keeps the current runner")
	app._preview_uma_build_file(path)
	_expect(app._load_uma_build_document(saved, 8), "The saved Uma loads into the selected destination after a verified recovery copy")
	for key in Builds.BUILD_KEYS: _expect(app.roster[8][key] == saved.uma[key], "Loaded runner restores " + key)
	for key in ["id", "color", "hair"]: _expect(app.roster[8][key] == before.roster[8][key], "Destination keeps its identity field " + key)
	for key in ["region", "course", "course_id", "condition", "seed", "sample_count", "race_options"]:
		_expect(app._setup_payload()[key] == before[key], "Loading an individual Uma leaves scenario field unchanged: " + key)
	for index in range(app.roster.size()):
		if index != 8: _expect(app.roster[index] == before.roster[index], "Other runner %d remains unchanged" % index)
	_expect(app.field_roster_cache[17] == before.reserve_roster[17], "Inactive reserve runners remain unchanged")
	_expect(app.stat_inputs.speed.value == 1958 and app.name_input.text == saved.uma.name and app.runner_picker.selected == 8 and app.setup_tabs.current_tab == 1, "The selected runner editor immediately displays the loaded build")
	_expect(app.engine.runners[8].stats.speed == 1958 and app.world._runners.size() == 9, "Engine preview and world use the loaded slot with the original field size")
	var recoveries: Array = Builds.list_saved(app.uma_builds_directory).rows.filter(func(row: Dictionary): return row.ok and row.data.get("kind", "") == "recovery")
	_expect(recoveries.size() == 1 and recoveries[0].data.uma.name == before.roster[8].name and recoveries[0].data.uma.speed == before.roster[8].speed, "The replaced destination Uma is recoverable as a separate saved build")
	_expect(FileAccess.get_file_as_string(path) == original_text, "Loading keeps the saved build file byte-for-byte unchanged")
	_expect(app._load_uma_build_document(saved, 5), "The same build can be loaded into a second runner slot")
	app._set_stat(1111, "speed")
	app._set_skill(false, "200351")
	_expect(app.roster[8].speed == 1958 and app.roster[8].skills == saved.uma.skills and FileAccess.get_file_as_string(path) == original_text, "Editing a loaded copy cannot change another slot or the saved file")
	var working: Dictionary = app._setup_payload().duplicate(true)
	app._preview_uma_build_file(directory.path_join("missing.json"))
	_expect(app._setup_payload() == working and "could not be opened" in app.uma_build_message_label.text, "An inaccessible individual file leaves the whole scenario unchanged")
	var normal_directory: String = app.uma_builds_directory
	var blocker = FileAccess.open(directory.path_join("blocked-folder"), FileAccess.WRITE)
	blocker.store_string("not a directory")
	blocker.close()
	app.uma_builds_directory = directory.path_join("blocked-folder/uma-builds")
	_expect(not app._load_uma_build_document(saved, 8) and app._setup_payload() == working, "A failed recovery save prevents replacing the current Uma")
	app.uma_builds_directory = normal_directory
	app.running = true
	_expect(not app._load_uma_build_document(saved, 8), "Builds cannot be loaded during a running race")
	app.running = false
	_expect(not app._load_uma_build_document(saved, 18) and app._setup_payload() == working, "A vanished or out-of-range destination cannot change the scenario")
	app._flush_setup()
	_expect(Store.read_saved(app.setup_storage_path, Data.default_roster(), Data.courses()).data.roster[8].speed == 1958, "Loaded Uma builds are included in the current autosave")
	app.queue_free()
	await process_frame
	_new_app()
	await process_frame
	_expect(app.roster[8].skills == saved.uma.skills and Builds.list_saved(app.uma_builds_directory).rows.size() == 4, "Reopening restores loaded skills and keeps the build library and recovery copies")
	app._set_field_size(2)
	app._set_field_size(9)
	_expect(app.roster[8].name == saved.uma.name and app.roster[8].speed == 1958 and app.roster[8].skills == saved.uma.skills, "Reducing and restoring field size keeps the imported build")
	app.queue_free()
	await process_frame
	print("%s: %d individual Uma build checks" % ["PASS" if failures == 0 else "FAIL", checks])
	quit(0 if failures == 0 else 1)

func _layout(context: String) -> void:
	await process_frame
	await process_frame
	_expect(Rect2(Vector2.ZERO, app.ui.size).encloses(app.modal.get_global_rect()), context + " stays inside the viewport")
	for child in app.modal_content.get_children():
		_expect(app.modal.get_global_rect().grow(1).encloses(child.get_global_rect()), context + " content fits the modal")

func _label_text(node: Node) -> String:
	var result: String = node.text + "\n" if node is Label else ""
	for child in node.get_children(): result += _label_text(child)
	return result
