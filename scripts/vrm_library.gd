extends RefCounted
## Runtime loading of VRM (VRoid Studio) character models through the vendored
## godot-vrm addon. Models are parsed once and cached as PackedScenes, so every
## runner using the same model shares meshes, textures and materials.
##
## A build's "model" value is one of:
##   ""                      the built-in procedural runner
##   "sample"                the bundled CC0 VRoid sample
##   "user://models/<id>.vrm" a model the user imported on this device

const SAMPLE_ID: String = "sample"
const SAMPLE_PATH: String = "res://assets/models/vrm/sample_runner.vrm"
const MODEL_DIRECTORY: String = "user://models"
const MAX_BYTES: int = 96 * 1024 * 1024
const GLB_MAGIC: int = 0x46546C67
const JSON_CHUNK: int = 0x4E4F534A
const MAX_JSON_BYTES: int = 8 * 1024 * 1024
# Decoded-size budget, checked before any texture or mesh is built: a small
# file can otherwise expand into gigabytes of images.
const MAX_IMAGES: int = 96
const MAX_IMAGE_SIDE: int = 4096
const MAX_TOTAL_PIXELS: int = 64 * 1024 * 1024
const MAX_ACCESSOR_ELEMENTS: int = 8 * 1024 * 1024
# GLTFDocument flags: generate tangents (8), named skin binds (16). VRM 0.x
# needs named binds; VRM 1.0 renames bones after skins are built, so named
# binds would no longer match and the skinning breaks.
const IMPORT_FLAGS_VRM0: int = 8 | 16
const IMPORT_FLAGS_VRM1: int = 8
# Registration order follows the addon's plugin.gd: VRMC_vrm must run before
# springBone (godot-vrm issue #137).
const EXTENSIONS: Array[String] = [
	"res://addons/vrm/1.0/VRMC_vrm.gd",
	"res://addons/vrm/1.0/VRMC_node_constraint.gd",
	"res://addons/vrm/1.0/VRMC_springBone.gd",
	"res://addons/vrm/1.0/VRMC_materials_hdr_emissiveMultiplier.gd",
	"res://addons/vrm/1.0/VRMC_materials_mtoon.gd",
]
const VRM0_EXTENSION: String = "res://addons/vrm/vrm_extension.gd"

static var _scenes: Dictionary = {}
static var _failures: Dictionary = {}
static var _hair: Dictionary = {}


## Returns a safe model id, or "" for anything that is not a known form.
static func clean_model_id(value: Variant) -> String:
	if not value is String:
		return ""
	var text: String = str(value)
	if text == SAMPLE_ID:
		return text
	if not text.begins_with(MODEL_DIRECTORY + "/") or not text.ends_with(".vrm"):
		return ""
	var file: String = text.trim_prefix(MODEL_DIRECTORY + "/").trim_suffix(".vrm")
	if file.is_empty() or file.length() > 72:
		return ""
	for character in file:
		if not (character in "abcdefghijklmnopqrstuvwxyz0123456789-_"):
			return ""
	return text


static func path_for(model_id: String) -> String:
	var clean: String = clean_model_id(model_id)
	if clean == SAMPLE_ID:
		return SAMPLE_PATH
	return clean


static func is_available(model_id: String) -> bool:
	var path: String = path_for(model_id)
	return not path.is_empty() and FileAccess.file_exists(path)


## Reads the glTF JSON chunk only: validates the container and returns the VRM
## metadata without building any meshes.
static func read_header(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("The model file could not be opened.")
	var size: int = file.get_length()
	if size < 28 or size > MAX_BYTES:
		return _failure("VRM models must be smaller than %d MB." % (MAX_BYTES / 1048576))
	if file.get_32() != GLB_MAGIC or file.get_32() != 2 or file.get_32() != size:
		return _failure("This is not a VRM (binary glTF 2.0) file.")
	var json_length: int = file.get_32()
	if file.get_32() != JSON_CHUNK or json_length <= 0 or json_length > mini(size - 20, MAX_JSON_BYTES):
		return _failure("The model's glTF data is damaged.")
	var parsed: Variant = JSON.parse_string(file.get_buffer(json_length).get_string_from_utf8())
	if not parsed is Dictionary:
		return _failure("The model's glTF data is damaged.")
	var extensions: Variant = parsed.get("extensions", {})
	if not extensions is Dictionary:
		return _failure("This glTF file has no VRM character data.")
	var meta: Dictionary = {}
	var version: int = -1
	if extensions.get("VRMC_vrm") is Dictionary:
		version = 1
		var raw: Variant = extensions.VRMC_vrm.get("meta", {})
		if raw is Dictionary:
			var authors: Variant = raw.get("authors", [])
			meta = {
				"title": str(raw.get("name", "")),
				"author": ", ".join(PackedStringArray(authors)) if authors is Array else "",
				"license": str(raw.get("licenseUrl", "")),
				"credit_required": str(raw.get("creditNotation", "")) == "required",
			}
	elif extensions.get("VRM") is Dictionary:
		version = 0
		var raw: Variant = extensions.VRM.get("meta", {})
		if raw is Dictionary:
			meta = {
				"title": str(raw.get("title", "")),
				"author": str(raw.get("author", "")),
				"license": str(raw.get("licenseName", "")),
				"credit_required": false,
			}
	if version < 0:
		return _failure("This glTF file has no VRM character data.")
	for key in ["title", "author", "license"]:
		meta[key] = str(meta.get(key, "")).replace("\n", " ").replace("\r", " ").strip_edges().left(80)
	var budget: String = _check_budget(file, parsed, 20 + ((json_length + 3) & ~3), size)
	if not budget.is_empty():
		return _failure(budget)
	return {"ok": true, "error": "", "version": version, "meta": meta, "bytes": size}


## Reads each embedded image's dimensions from its PNG/JPEG/WebP header and
## sums accessor sizes, so oversized models are refused before decoding.
static func _check_budget(file: FileAccess, document: Dictionary, bin_chunk: int, size: int) -> String:
	var too_big: String = "This model's textures or meshes are too large for the app (textures up to %d px, about %d megapixels in total). Shrink it with tools/optimize-vrm.py." % [MAX_IMAGE_SIDE, MAX_TOTAL_PIXELS / 1048576]
	var images: Variant = document.get("images", [])
	var views: Variant = document.get("bufferViews", [])
	var accessors: Variant = document.get("accessors", [])
	if not images is Array or not views is Array or not accessors is Array:
		return "The model's glTF data is damaged."
	if images.size() > MAX_IMAGES:
		return too_big
	var elements: int = 0
	for accessor in accessors:
		if not accessor is Dictionary:
			return "The model's glTF data is damaged."
		elements += maxi(0, int(accessor.get("count", 0)))
	if elements > MAX_ACCESSOR_ELEMENTS:
		return too_big
	var data_start: int = bin_chunk + 8
	var pixels: int = 0
	for image in images:
		if not image is Dictionary or not image.has("bufferView"):
			return "Only VRM files with embedded textures are supported."
		var view_index: int = int(image.bufferView)
		if view_index < 0 or view_index >= views.size() or not views[view_index] is Dictionary:
			return "The model's glTF data is damaged."
		var view: Dictionary = views[view_index]
		var offset: int = data_start + int(view.get("byteOffset", 0))
		var length: int = int(view.get("byteLength", 0))
		if offset < data_start or length <= 0 or offset + length > size:
			return "The model's glTF data is damaged."
		file.seek(offset)
		var dimensions: Vector2i = _image_size(file.get_buffer(mini(length, 65536)))
		if dimensions.x <= 0 or dimensions.y <= 0:
			return "The model contains a texture format the app cannot check (use PNG, JPEG or WebP)."
		if dimensions.x > MAX_IMAGE_SIDE or dimensions.y > MAX_IMAGE_SIDE:
			return too_big
		pixels += dimensions.x * dimensions.y
		if pixels > MAX_TOTAL_PIXELS:
			return too_big
	return ""


static func _image_size(head: PackedByteArray) -> Vector2i:
	var n: int = head.size()
	# PNG: signature, then IHDR width/height (big-endian).
	if n >= 24 and head[0] == 0x89 and head[1] == 0x50 and head[2] == 0x4E and head[3] == 0x47:
		return Vector2i(_be32(head, 16), _be32(head, 20))
	# JPEG: walk the markers to a start-of-frame segment.
	if n >= 4 and head[0] == 0xFF and head[1] == 0xD8:
		var at: int = 2
		while at + 9 < n:
			if head[at] != 0xFF:
				return Vector2i.ZERO
			var marker: int = head[at + 1]
			if marker == 0xFF:
				at += 1
				continue
			var segment: int = (head[at + 2] << 8) | head[at + 3]
			if marker >= 0xC0 and marker <= 0xCF and marker != 0xC4 and marker != 0xC8 and marker != 0xCC:
				return Vector2i((head[at + 7] << 8) | head[at + 8], (head[at + 5] << 8) | head[at + 6])
			if segment < 2:
				return Vector2i.ZERO
			at += 2 + segment
		return Vector2i.ZERO
	# WebP: lossy (VP8), lossless (VP8L) or extended (VP8X).
	if n >= 30 and head.slice(0, 4).get_string_from_ascii() == "RIFF" and head.slice(8, 12).get_string_from_ascii() == "WEBP":
		var kind: String = head.slice(12, 16).get_string_from_ascii()
		if kind == "VP8 ":
			return Vector2i(((head[27] << 8) | head[26]) & 0x3FFF, ((head[29] << 8) | head[28]) & 0x3FFF)
		if kind == "VP8L":
			var bits: int = head[21] | (head[22] << 8) | (head[23] << 16) | (head[24] << 24)
			return Vector2i((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1)
		if kind == "VP8X":
			return Vector2i((head[24] | (head[25] << 8) | (head[26] << 16)) + 1, (head[27] | (head[28] << 8) | (head[29] << 16)) + 1)
	return Vector2i.ZERO


static func _be32(bytes: PackedByteArray, at: int) -> int:
	return (bytes[at] << 24) | (bytes[at + 1] << 16) | (bytes[at + 2] << 8) | bytes[at + 3]


## Instantiates a cached model scene, or returns null when it cannot load.
static func instantiate(model_id: String) -> Node3D:
	var path: String = path_for(model_id)
	if path.is_empty() or _failures.has(path):
		return null
	if not _scenes.has(path):
		var scene: PackedScene = _load_scene(path)
		if scene == null:
			_failures[path] = true
			return null
		_scenes[path] = scene
		_release_on_exit()
	var node: Node = (_scenes[path] as PackedScene).instantiate()
	if not node is Node3D:
		if node != null:
			node.free()
		return null
	return node


static func forget(model_id: String) -> void:
	var path: String = path_for(model_id)
	_scenes.erase(path)
	_failures.erase(path)
	_hair.erase(path)


## Copies a VRM picked by the user into app storage and returns its model id.
static func import_file(source: String) -> Dictionary:
	var header: Dictionary = read_header(source)
	if not bool(header.ok):
		return header
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(source)
	if bytes.size() != int(header.bytes):
		return _failure("The model file could not be read.")
	var stem: String = ""
	for character in source.get_file().get_basename().to_lower():
		stem += character if character in "abcdefghijklmnopqrstuvwxyz0123456789-_" else "-"
	stem = stem.left(48).strip_edges()
	if stem.replace("-", "").is_empty():
		stem = "model"
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(bytes)
	var model_id: String = "%s/%s-%s.vrm" % [MODEL_DIRECTORY, stem, digest.finish().hex_encode().left(12)]
	if DirAccess.make_dir_recursive_absolute(MODEL_DIRECTORY) != OK:
		return _failure("The app's model folder could not be created.")
	if not FileAccess.file_exists(model_id):
		var temporary: String = model_id + ".tmp"
		var out := FileAccess.open(temporary, FileAccess.WRITE)
		if out == null:
			return _failure("The model could not be saved on this device.")
		out.store_buffer(bytes)
		out.close()
		if DirAccess.rename_absolute(temporary, model_id) != OK:
			DirAccess.remove_absolute(temporary)
			return _failure("The model could not be saved on this device.")
	forget(model_id)
	var probe: Node3D = instantiate(model_id)
	if probe == null:
		DirAccess.remove_absolute(model_id)
		forget(model_id)
		return _failure("The VRM could not be loaded. Export it again from VRoid Studio as VRM 0.x or 1.0.")
	probe.free()
	return {"ok": true, "error": "", "model": model_id, "meta": header.meta, "version": header.version}


## Imported models on this device, newest first.
static func list_imported() -> Array[Dictionary]:
	var models: Array[Dictionary] = []
	var directory := DirAccess.open(MODEL_DIRECTORY)
	if directory == null:
		return models
	for file in directory.get_files():
		var model_id: String = clean_model_id(MODEL_DIRECTORY + "/" + file)
		if model_id.is_empty():
			continue
		var header: Dictionary = read_header(model_id)
		if bool(header.ok):
			models.append({"model": model_id, "meta": header.meta, "modified": FileAccess.get_modified_time(model_id)})
	models.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.modified) > int(b.modified))
	return models


static func display_name(model_id: String) -> String:
	var clean: String = clean_model_id(model_id)
	if clean.is_empty():
		return "Built-in runner"
	if clean == SAMPLE_ID:
		return "VRoid sample runner"
	var header: Dictionary = read_header(clean)
	if not bool(header.get("ok", false)):
		return "Missing model (built-in shown)"
	var title: String = str(header.meta.get("title", ""))
	return title if not title.is_empty() else clean.get_file().get_basename()


## Cached scenes hold GPU resources. Releasing them after the rendering
## server has shut down deadlocks Forward+/Mobile on exit, so release them when
## the scene tree's root leaves the tree.
static func _release_on_exit() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	if not tree.root.tree_exiting.is_connected(clear_cache):
		tree.root.tree_exiting.connect(clear_cache, CONNECT_ONE_SHOT)


static func clear_cache() -> void:
	_scenes.clear()
	_hair.clear()
	_failures.clear()


static func _load_scene(path: String) -> PackedScene:
	var header: Dictionary = read_header(path)
	if not bool(header.ok):
		return null
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	state.handle_binary_image = GLTFState.HANDLE_BINARY_EMBED_AS_UNCOMPRESSED
	state.set_additional_data(&"vrm/head_hiding_method", 0)
	# Extensions are registered only for the load they handle. Registration is
	# global, and an extension keeps references to the model it imported; left
	# registered, those GPU resources outlive the renderer and exit hangs.
	var extensions: Array[GLTFDocumentExtension] = []
	if not Engine.is_editor_hint():
		for extension_path in EXTENSIONS:
			var extension: GLTFDocumentExtension = load(extension_path).new()
			extensions.append(extension)
			GLTFDocument.register_gltf_document_extension(extension)
	if int(header.version) == 0:
		var legacy: GLTFDocumentExtension = load(VRM0_EXTENSION).new()
		extensions.append(legacy)
		GLTFDocument.register_gltf_document_extension(legacy, true)
	var root: Node = null
	var flags: int = IMPORT_FLAGS_VRM0 if int(header.version) == 0 else IMPORT_FLAGS_VRM1
	if document.append_from_file(path, state, flags) == OK:
		root = document.generate_scene(state)
	for extension in extensions:
		GLTFDocument.unregister_gltf_document_extension(extension)
	extensions.clear()
	if root == null:
		return null
	if not root is Node3D or root.get_node_or_null("%GeneralSkeleton") == null:
		root.free()
		return null
	for instance in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := instance as MeshInstance3D
		if mesh_instance.mesh is ArrayMesh:
			mesh_instance.mesh = merge_surfaces(mesh_instance.mesh)
	_hair[path] = _sample_hair(root)
	# Packing and instancing works around runtime material issues
	# (godot-vrm issue #126) and lets runners share one parsed model.
	_set_owner(root, root)
	var scene := PackedScene.new()
	var packed: bool = scene.pack(root) == OK
	root.free()
	return scene if packed else null


## The model's dominant hair colour, for the horse ears and tail.
static func hair_color(model_id: String, fallback: Color) -> Color:
	return _hair.get(path_for(model_id), fallback)


## VRoid exports one surface per hair group. Surfaces that share a material
## (and carry no blend shapes) are merged, cutting draw calls several-fold.
static func merge_surfaces(mesh: ArrayMesh) -> ArrayMesh:
	if mesh.get_blend_shape_count() > 0 or mesh.get_surface_count() < 2:
		return mesh
	var groups: Dictionary = {}
	var order: Array = []
	for surface in range(mesh.get_surface_count()):
		if mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			return mesh
		var key: Array = [mesh.surface_get_material(surface), mesh.surface_get_format(surface)]
		if not groups.has(key):
			groups[key] = []
			order.append(key)
		groups[key].append(surface)
	if order.size() == mesh.get_surface_count():
		return mesh
	var merged := ArrayMesh.new()
	merged.resource_name = mesh.resource_name
	for key in order:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		var vertex_count: int = 0
		for surface in groups[key]:
			var part: Array = mesh.surface_get_arrays(surface)
			var indices: Variant = part[Mesh.ARRAY_INDEX]
			if indices == null:
				return mesh
			for slot in range(Mesh.ARRAY_MAX):
				if part[slot] == null:
					continue
				var values: Variant = part[slot]
				if slot == Mesh.ARRAY_INDEX:
					var shifted: PackedInt32Array = values
					for at in range(shifted.size()):
						shifted[at] += vertex_count
					values = shifted
				if arrays[slot] == null:
					arrays[slot] = values
				else:
					arrays[slot].append_array(values)
			vertex_count += (part[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var flags: int = int(key[1]) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		merged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		merged.surface_set_material(merged.get_surface_count() - 1, key[0])
	return merged


static func _sample_hair(root: Node) -> Color:
	var best: Material = null
	var best_size: int = -1
	for instance in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (instance as MeshInstance3D).mesh
		if mesh == null:
			continue
		for surface in range(mesh.get_surface_count()):
			var material: Material = mesh.surface_get_material(surface)
			if material == null or not "hair" in material.resource_name.to_lower():
				continue
			var size: int = mesh.surface_get_array_len(surface)
			if size > best_size:
				best = material
				best_size = size
	if not best is ShaderMaterial:
		return Color(0, 0, 0, 0)
	var tint: Variant = best.get_shader_parameter("_Color")
	var color: Color = tint if tint is Color else Color.WHITE
	var texture: Variant = best.get_shader_parameter("_MainTex")
	if texture is Texture2D:
		var image: Image = (texture as Texture2D).get_image()
		if image != null and not image.is_empty():
			image = image.duplicate()
			if image.is_compressed():
				image.decompress()
			image.convert(Image.FORMAT_RGBA8)
			image.resize(16, 16, Image.INTERPOLATE_BILINEAR)
			var total := Color(0, 0, 0, 0)
			var weight: float = 0.0
			for y in range(16):
				for x in range(16):
					var pixel: Color = image.get_pixel(x, y)
					total += Color(pixel.r, pixel.g, pixel.b) * pixel.a
					weight += pixel.a
			if weight > 0.5:
				color *= Color(total.r / weight, total.g / weight, total.b / weight)
	color.a = 1.0
	return color


static func _set_owner(node: Node, owner: Node) -> void:
	for child in node.get_children():
		if child.owner == null:
			child.owner = owner
		_set_owner(child, owner)


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
