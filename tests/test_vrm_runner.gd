extends SceneTree
## VRM (VRoid) character support: model ids, file validation, runtime loading,
## import, and the retargeted gait's determinism. Runs without a renderer.
const Runner = preload("res://scripts/vrm_runner_visual.gd")
const BuiltIn = preload("res://scripts/runner_visual.gd")
const VrmLibrary = preload("res://scripts/vrm_library.gd")
const SetupStore = preload("res://scripts/setup_store.gd")
const RaceData = preload("res://scripts/race_data.gd")
const RaceWorld = preload("res://scripts/race_world.gd")
const Main = preload("res://scripts/main.gd")
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _expect(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func _bone_pose(runner: Node3D) -> Array:
	var result: Array = []
	var skeleton: Skeleton3D = runner._skeleton
	for bone_name in Runner.HUMAN_BONES:
		var bone: int = skeleton.find_bone(bone_name)
		if bone >= 0:
			result.append(skeleton.get_bone_pose(bone))
	result.append(runner._ear_mount.transform)
	result.append(runner._tail_mount.transform)
	return result


func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for index in range(a.size()):
		if not (a[index] as Transform3D).is_equal_approx(b[index]):
			return false
	return true


func _bone_runner_position(runner: Node3D, bone_name: String) -> Vector3:
	var skeleton: Skeleton3D = runner._skeleton
	return runner._to_runner * skeleton.get_bone_global_pose(skeleton.find_bone(bone_name)).origin


func _run() -> void:
	_check_ids()
	_check_headers()
	_check_loading()
	await _check_runner()
	await _check_fallback()
	await _check_world()
	_check_import()
	_check_setup_validation()
	await _check_app()
	VrmLibrary.clear_cache()
	await process_frame
	print("%s: %d VRM character checks" % ["PASS" if failures == 0 else "FAIL", checks])
	quit(0 if failures == 0 else 1)


func _check_ids() -> void:
	_expect(VrmLibrary.clean_model_id("") == "", "Empty model id selects the built-in runner")
	_expect(VrmLibrary.clean_model_id("sample") == "sample", "Bundled sample id is accepted")
	_expect(VrmLibrary.clean_model_id("user://models/my-uma_01-0a1b2c.vrm") == "user://models/my-uma_01-0a1b2c.vrm", "Imported model ids are accepted")
	for bad in ["user://models/../setup.vrm", "user://models/a/b.vrm", "res://assets/models/vrm/sample_runner.vrm", "/etc/passwd", "C:/x.vrm", "user://models/UPPER.vrm", "user://models/.vrm", "user://models/x.glb", "user://other/x.vrm", "user://models/" + "a".repeat(80) + ".vrm"]:
		_expect(VrmLibrary.clean_model_id(bad) == "", "Unsafe model id is rejected: " + bad)
	for value in [null, 3, [], {}]:
		_expect(VrmLibrary.clean_model_id(value) == "", "Non-text model ids are rejected")
	_expect(VrmLibrary.path_for("sample") == VrmLibrary.SAMPLE_PATH, "Sample id resolves to the bundled file")
	_expect(VrmLibrary.display_name("") == "Built-in runner", "Built-in runner has a display name")
	_expect(VrmLibrary.display_name("user://models/missing-000000000000.vrm").begins_with("Missing"), "Missing imported models are labelled")


func _check_headers() -> void:
	var header: Dictionary = VrmLibrary.read_header(VrmLibrary.SAMPLE_PATH)
	_expect(bool(header.ok) and int(header.version) == 0, "Bundled sample is a VRM 0.x model")
	_expect(str(header.get("meta", {}).get("license", "")) == "CC0", "Bundled sample metadata keeps its CC0 licence")
	_expect(not bool(VrmLibrary.read_header("res://project.godot").ok), "Non-glTF files are rejected")
	_expect(not bool(VrmLibrary.read_header("user://models/missing-000000000000.vrm").ok), "Missing files are rejected")
	# A glTF without VRM data, and a truncated file.
	var plain: String = "user://vrm-test-plain.vrm"
	var json: PackedByteArray = JSON.stringify({"asset": {"version": "2.0"}}).to_utf8_buffer()
	while json.size() % 4 != 0:
		json.append(32)
	var out := FileAccess.open(plain, FileAccess.WRITE)
	out.store_32(VrmLibrary.GLB_MAGIC)
	out.store_32(2)
	out.store_32(20 + json.size())
	out.store_32(json.size())
	out.store_32(VrmLibrary.JSON_CHUNK)
	out.store_buffer(json)
	out.close()
	var plain_header: Dictionary = VrmLibrary.read_header(plain)
	_expect(not bool(plain_header.ok) and "VRM" in str(plain_header.error), "glTF files without VRM character data are rejected")
	var truncated: String = "user://vrm-test-truncated.vrm"
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(VrmLibrary.SAMPLE_PATH).slice(0, 4096)
	out = FileAccess.open(truncated, FileAccess.WRITE)
	out.store_buffer(bytes)
	out.close()
	_expect(not bool(VrmLibrary.read_header(truncated).ok), "Truncated VRM files are rejected")
	DirAccess.remove_absolute(plain)
	DirAccess.remove_absolute(truncated)
	# Textures are measured from their headers before anything is decoded.
	var sized: String = "user://vrm-test-sized.vrm"
	_write_glb(sized, {"name": "Small"}, 1, _png_header(512, 512))
	var small: Dictionary = VrmLibrary.read_header(sized)
	_expect(bool(small.ok) and int(small.version) == 1, "VRM 1.0 headers with small textures are accepted")
	_expect(str(small.get("meta", {}).get("title", "")) == "Small", "VRM 1.0 metadata is read")
	_write_glb(sized, {"name": "Huge"}, 1, _png_header(8192, 8192))
	var huge: Dictionary = VrmLibrary.read_header(sized)
	_expect(not bool(huge.ok) and "too large" in str(huge.error), "Textures larger than 4096 px are refused before decoding")
	_write_glb(sized, {"title": "Odd"}, 0, PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8]))
	_expect(not bool(VrmLibrary.read_header(sized).ok), "Textures in unknown formats are refused")
	DirAccess.remove_absolute(sized)


## A PNG signature and IHDR chunk claiming the given size, with no pixel data.
func _png_header(width: int, height: int) -> PackedByteArray:
	var bytes := PackedByteArray([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52])
	for value in [width, height]:
		bytes.append_array(PackedByteArray([(value >> 24) & 255, (value >> 16) & 255, (value >> 8) & 255, value & 255]))
	bytes.append_array(PackedByteArray([8, 6, 0, 0, 0, 0, 0, 0, 0]))
	return bytes


## Writes a minimal binary glTF whose one embedded image is `image`.
func _write_glb(path: String, meta: Dictionary, version: int, image: PackedByteArray) -> void:
	var binary: PackedByteArray = image.duplicate()
	while binary.size() % 4 != 0:
		binary.append(0)
	var document: Dictionary = {
		"asset": {"version": "2.0"},
		"buffers": [{"byteLength": binary.size()}],
		"bufferViews": [{"buffer": 0, "byteOffset": 0, "byteLength": image.size()}],
		"images": [{"bufferView": 0, "mimeType": "image/png"}],
		"extensions": {"VRMC_vrm": {"meta": meta}} if version == 1 else {"VRM": {"meta": meta}},
	}
	var json: PackedByteArray = JSON.stringify(document).to_utf8_buffer()
	while json.size() % 4 != 0:
		json.append(32)
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_32(VrmLibrary.GLB_MAGIC)
	out.store_32(2)
	out.store_32(28 + json.size() + binary.size())
	out.store_32(json.size())
	out.store_32(VrmLibrary.JSON_CHUNK)
	out.store_buffer(json)
	out.store_32(binary.size())
	out.store_32(0x004E4942)
	out.store_buffer(binary)
	out.close()


func _check_loading() -> void:
	var first: Node3D = VrmLibrary.instantiate("sample")
	var second: Node3D = VrmLibrary.instantiate("sample")
	_expect(first != null and second != null, "Bundled sample loads at runtime")
	if first == null or second == null:
		return
	_expect(first.get_node_or_null("%GeneralSkeleton") is Skeleton3D, "Loaded models expose the humanoid skeleton")
	var first_meshes: Array = first.find_children("*", "MeshInstance3D", true, false)
	var second_meshes: Array = second.find_children("*", "MeshInstance3D", true, false)
	_expect(first_meshes.size() == second_meshes.size() and (first_meshes[0] as MeshInstance3D).mesh == (second_meshes[0] as MeshInstance3D).mesh, "Runners using one model share its meshes")
	var surfaces: int = 0
	for instance in first_meshes:
		surfaces += (instance as MeshInstance3D).mesh.get_surface_count()
	_expect(surfaces <= 24, "Same-material surfaces are merged to keep draw calls low (got %d)" % surfaces)
	var hair: Color = VrmLibrary.hair_color("sample", Color(0, 0, 0, 0))
	_expect(hair.a > 0.0, "A hair colour is sampled for the ears and tail")
	first.free()
	second.free()
	_expect(VrmLibrary.instantiate("user://models/missing-000000000000.vrm") == null, "Missing models do not load")


func _check_runner() -> void:
	var runner = Runner.new()
	root.add_child(runner)
	var data: Dictionary = {"id": 3, "name": "VRoid runner", "color": "#48c4bf", "hair": "#765044", "model": "sample"}
	var original: Dictionary = data.duplicate(true)
	runner.configure(data)
	_expect(data == original, "Building a VRM runner must not mutate the build data")
	_expect(runner.uses_model(), "The sample model drives the runner")
	var outside: int = 0
	for instance in runner.find_children("*", "MeshInstance3D", true, false):
		if not runner._model.is_ancestor_of(instance):
			outside += 1
	_expect(outside <= 12, "Only ears, tail and effects are built procedurally around a VRM (got %d)" % outside)
	_expect(runner._ears.size() == 2 and runner._ears[0].get_parent() == runner._ear_mount, "Horse ears follow the model's head")
	_expect(runner._tail.get_parent() == runner._tail_mount, "The tail follows the model's hips")
	var bib: Node = runner._chest.get_node_or_null("BibNumber")
	_expect(bib == null or not bib.visible, "The procedural bib is hidden on VRM runners")
	# Standing pose: upright, facing the course direction, soles on the ground.
	runner.animate_runner(0.0, 0.0, 1.0, "")
	var head: Vector3 = _bone_runner_position(runner, "Head")
	var hips: Vector3 = _bone_runner_position(runner, "Hips")
	_expect(head.y > hips.y + 0.4 and head.y < 2.2, "VRM runner stands upright at a runner's height")
	for side in ["Left", "Right"]:
		var foot: Vector3 = _bone_runner_position(runner, side + "Foot")
		var toes: int = runner._skeleton.find_bone(side + "Toes")
		if toes >= 0:
			_expect(_bone_runner_position(runner, side + "Toes").z < foot.z, "VRM runner faces down the course (-Z)")
		_expect(absf(foot.y - (runner._to_runner * runner._rest(side + "Foot").origin).y) < 0.03, "Standing ankles stay at their natural height")
	var left_hand: Vector3 = _bone_runner_position(runner, "LeftHand")
	_expect(left_hand.y < _bone_runner_position(runner, "LeftUpperArm").y - 0.3, "T-pose arms are lowered to the sides")
	_expect(left_hand.x < 0.0, "Left side of the model is on the runner's left")
	# The gait is retargeted deterministically from distance and time.
	var lowest: float = 10.0
	var highest: float = -10.0
	for step in range(48):
		var time: float = float(step) / 24.0
		runner.animate_runner(18.0, time, 0.8, "", {"distance": time * 18.0, "progress": 0.4})
		for side in ["Left", "Right"]:
			var ankle: float = _bone_runner_position(runner, side + "Foot").y
			lowest = minf(lowest, ankle)
			highest = maxf(highest, ankle)
	_expect(lowest > 0.03 and lowest < 0.2, "Running feet reach the ground without sinking (lowest ankle %.3f)" % lowest)
	_expect(highest > lowest + 0.25, "Running feet recover with a visible heel lift")
	runner.animate_runner(18.0, 2.0, 0.8, "", {"distance": 36.0, "progress": 0.4})
	var direct: Array = _bone_pose(runner)
	for step in range(30):
		runner.animate_runner(18.0, float(step) / 30.0 * 2.0, 0.8, "", {"distance": float(step) / 30.0 * 36.0, "progress": 0.4})
	runner.animate_runner(18.0, 2.0, 0.8, "", {"distance": 36.0, "progress": 0.4})
	_expect(_same(direct, _bone_pose(runner)), "VRM pose depends only on replay time and distance, not frame rate")
	runner.animate_runner(18.0, 2.0, 0.8, "", {"distance": 36.0, "progress": 0.4})
	_expect(_same(direct, _bone_pose(runner)), "A paused replay keeps the VRM pose frozen")
	runner.animate_runner(18.0, 2.1, 0.8, "", {"distance": 37.8, "progress": 0.4})
	_expect(not _same(direct, _bone_pose(runner)), "The VRM pose advances with the replay")
	var count: int = runner.find_children("*", "", true, false).size()
	runner.configure(data)
	await process_frame
	_expect(runner.find_children("*", "", true, false).size() == count, "Reconfiguring a VRM runner must not accumulate nodes")
	runner.configure({"id": 3, "name": "Back to built-in", "color": "#48c4bf", "hair": "#765044", "model": ""})
	await process_frame
	_expect(not runner.uses_model() and runner.find_children("*", "MeshInstance3D", true, false).size() > 20, "Clearing the model restores the built-in runner")
	runner.queue_free()
	await process_frame


func _check_fallback() -> void:
	var runner = Runner.new()
	root.add_child(runner)
	var builtin = BuiltIn.new()
	root.add_child(builtin)
	var data: Dictionary = {"id": 1, "name": "Missing model", "color": "#ee7b96", "hair": "#765044", "model": "user://models/missing-000000000000.vrm"}
	runner.configure(data)
	builtin.configure(data)
	_expect(not runner.uses_model(), "A missing model falls back to the built-in runner")
	_expect(runner.find_children("*", "MeshInstance3D", true, false).size() == builtin.find_children("*", "MeshInstance3D", true, false).size(), "The fallback is the complete built-in runner")
	runner.animate_runner(16.0, 1.25, 0.7, "", {"distance": 20.0})
	builtin.animate_runner(16.0, 1.25, 0.7, "", {"distance": 20.0})
	_expect(runner._legs[0].transform.is_equal_approx(builtin._legs[0].transform) and runner._arms[1].transform.is_equal_approx(builtin._arms[1].transform), "Fallback runners keep the built-in gait exactly")
	runner.queue_free()
	builtin.queue_free()
	await process_frame


func _check_import() -> void:
	var imported: Dictionary = VrmLibrary.import_file(VrmLibrary.SAMPLE_PATH)
	_expect(bool(imported.ok), "A VRM file can be imported: " + str(imported.get("error", "")))
	if not bool(imported.ok):
		return
	var model_id: String = str(imported.model)
	_expect(VrmLibrary.clean_model_id(model_id) == model_id, "Imported models get a safe id")
	_expect(VrmLibrary.is_available(model_id), "Imported models are stored on the device")
	var again: Dictionary = VrmLibrary.import_file(VrmLibrary.SAMPLE_PATH)
	_expect(bool(again.ok) and str(again.model) == model_id, "Importing the same file twice reuses one copy")
	var listed: bool = false
	for entry in VrmLibrary.list_imported():
		listed = listed or entry.model == model_id
	_expect(listed, "Imported models are listed for selection")
	_expect(VrmLibrary.display_name(model_id) == "Sendagaya Shino", "Imported models show their embedded title")
	var bad: Dictionary = VrmLibrary.import_file("res://project.godot")
	_expect(not bool(bad.ok) and not str(bad.error).is_empty(), "Invalid files are refused with a message")
	DirAccess.remove_absolute(model_id)
	VrmLibrary.forget(model_id)
	_expect(not VrmLibrary.is_available(model_id), "Test import is cleaned up")


func _check_setup_validation() -> void:
	var region: String = "global"
	var defaults: Array = RaceData.default_roster(region)
	var courses: Array = RaceData.courses(region)
	var roster: Array = [defaults[0].duplicate(true), defaults[1].duplicate(true)]
	roster[0].model = "sample"
	roster[1].model = "user://models/../../escape.vrm"
	var checked: Dictionary = SetupStore.validate({"version": 2, "region": region, "roster": roster}, defaults, courses)
	_expect(not checked.is_empty(), "Setups with character models validate")
	if checked.is_empty():
		return
	_expect(checked.roster[0].model == "sample", "A valid model choice is kept")
	_expect(checked.roster[1].model == "", "An unsafe model reference is replaced by the built-in runner")
	_expect("character model" in str(checked.migration_notice), "Replacing a model reference is reported")
	roster[0].erase("model")
	roster[1].model = 7
	checked = SetupStore.validate({"version": 2, "region": region, "roster": roster}, defaults, courses)
	_expect(not checked.is_empty() and checked.roster[0].model == "" and checked.roster[1].model == "", "Older setups without models use the built-in runner")


func _check_world() -> void:
	var roster: Array = [
		{"id": 0, "name": "VRoid A", "color": "#55ddd4", "hair": "#87684d", "model": "sample"},
		{"id": 1, "name": "Built-in B", "color": "#f08078", "hair": "#353345", "model": ""},
		{"id": 2, "name": "VRoid C", "color": "#7fa7ff", "hair": "#66514b", "model": "sample"},
	]
	var world: Node3D = RaceWorld.new()
	root.add_child(world)
	world.build_world({"distance": 2400, "surface": "Turf", "clockwise": true})
	world.set_roster(roster)
	_expect(world._runners[0].uses_model() and not world._runners[1].uses_model() and world._runners[2].uses_model(), "Each runner in a field uses its own chosen look")
	for frame in range(4):
		var states: Array = []
		for index in range(roster.size()):
			var state: Dictionary = roster[index].duplicate()
			state.merge({"distance": 100.0 + float(frame) * 0.3 + float(index), "speed": 18.0, "energy": 0.8, "lane": float(index), "active_skill": ""})
			states.append(state)
		world.update_race(states, 6.0 + float(frame) / 60.0, 1.0 / 60.0)
		await process_frame
	# Rebuilding the field (any setup edit) replaces VRM runners cleanly.
	world.set_roster(roster)
	await process_frame
	await process_frame
	_expect(world._runner_root.get_child_count() == roster.size(), "Rebuilding a field does not leave old VRM runners behind")
	root.remove_child(world)
	world.queue_free()
	await process_frame


func _text(node: Node) -> String:
	var result: String = str(node.text) + "\n" if node is Label or node is Button else ""
	for child in node.get_children():
		result += _text(child)
	return result


func _new_app(directory: String) -> Node:
	var app = Main.new()
	app.test_mode = true
	app.allow_test_persistence = true
	app.setup_storage_path = directory.path_join("working/setup.json")
	app.scenarios_directory = directory.path_join("scenarios")
	app.uma_builds_directory = directory.path_join("uma-builds")
	app.audio_enabled = false
	root.add_child(app)
	app.set_process(false)
	return app


func _check_app() -> void:
	var directory: String = ProjectSettings.globalize_path("res://builds/test-reports/vrm-%d" % Time.get_ticks_usec())
	var app = _new_app(directory)
	await process_frame
	app._open_runner_editor(0)
	_expect(is_instance_valid(app.model_button) and app.model_button.text.begins_with("Look"), "The build editor offers a Look choice")
	app._show_model_picker()
	var listing: String = _text(app.modal_content)
	_expect("Built-in anime runner" in listing and "VRoid sample runner" in listing and "Import VRM file" in listing, "The Look picker lists the built-in runner, the sample and import")
	app._set_runner_model("sample")
	var runner_id: int = int(app.roster[0].id)
	_expect(app.roster[0].model == "sample" and not app.modal.visible, "Choosing a model updates the runner")
	_expect(app.world._runners[runner_id].uses_model(), "The replay shows the chosen model")
	_expect("VRoid" in app.model_button.text, "The editor shows the chosen look")
	app._set_runner_model("user://models/missing-000000000000.vrm")
	_expect(app.roster[0].model == "sample" and "no longer" in _text(app.modal_content), "Choosing a missing model is refused with a message")
	app.modal.hide()
	var target: String = str(app.roster[1].get("model", ""))
	app._copy_to_runner(1)
	_expect(str(app.roster[1].get("model", "")) == target, "Copy build keeps the destination runner's look")
	app._flush_setup()
	app.queue_free()
	await process_frame
	app = _new_app(directory)
	await process_frame
	_expect(app.roster[0].model == "sample" and app.world._runners[int(app.roster[0].id)].uses_model(), "The chosen look survives a restart")
	app._open_runner_editor(0)
	app._set_runner_model("")
	_expect(app.roster[0].model == "" and not app.world._runners[int(app.roster[0].id)].uses_model(), "The built-in runner can be restored")
	app.queue_free()
	await process_frame
