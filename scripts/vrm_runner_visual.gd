extends "res://scripts/runner_visual.gd"
## A runner drawn with a VRM (VRoid) character model.
##
## The procedural runner's pivot rig still runs the deterministic gait, but
## its body geometry is not built. Each frame the rig's pose is retargeted
## onto the model's humanoid bones, so pose depends only on replay time and
## distance, exactly as for the built-in runner. Horse ears and a tail from
## the procedural runner are kept and follow the model's head and hips.
## If the model cannot be loaded, the built-in runner is shown instead.

const VrmLibrary = preload("res://scripts/vrm_library.gd")
const KEEP_PIVOTS: Array[StringName] = [&"EarLeft", &"EarRight", &"Tail", &"TailTip"]
const HUMAN_BONES: Array[String] = [
	"Hips", "Spine", "Chest", "UpperChest", "Neck", "Head",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
	"LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
]

var model_id: String = ""
var _rig_only: bool = false
var _model: Node3D
var _skeleton: Skeleton3D
var _bone: Dictionary = {}
## Skeleton space to runner space (rotation and uniform scale).
var _to_runner: Transform3D = Transform3D.IDENTITY
var _to_skeleton: Transform3D = Transform3D.IDENTITY
var _rest_global: Dictionary = {}
var _align: Dictionary = {}
var _thigh: float = THIGH_LENGTH
var _shin: float = SHIN_LENGTH
var _height_offset: float = 0.0
var _ear_mount: Node3D
var _tail_mount: Node3D
var _ear_lift: float = 0.0
var _tail_offset: Vector3 = Vector3(0.0, -0.02, 0.1)


func uses_model() -> bool:
	return is_instance_valid(_skeleton)


func configure(data: Dictionary) -> void:
	model_id = VrmLibrary.clean_model_id(data.get("model", ""))
	var model: Node3D = VrmLibrary.instantiate(model_id) if not model_id.is_empty() else null
	_rig_only = model != null
	# Free the previous model now: a detached model awaiting queue_free would
	# still receive the addon's spring-bone callbacks outside the tree.
	if is_instance_valid(_model):
		remove_child(_model)
		_model.free()
	_model = null
	_skeleton = null
	_thigh = THIGH_LENGTH
	_shin = SHIN_LENGTH
	_bone.clear()
	_rest_global.clear()
	var settings: Dictionary = data
	if model != null:
		# Ears and tail take the model's own hair colour.
		var hair: Color = VrmLibrary.hair_color(model_id, Color(0, 0, 0, 0))
		if hair.a > 0.0:
			settings = data.duplicate()
			settings["hair"] = "#" + hair.linear_to_srgb().to_html(false)
	super.configure(settings)
	if model == null:
		return
	if not _attach_model(model):
		# A model without a usable humanoid skeleton falls back to the built-in look.
		_rig_only = false
		super.configure(data)
		return
	animate_runner(0.0, 0.0, 1.0, "")


# Rig-only runners skip all body geometry except the horse ears and tail.
func _sweep(pivot: Node3D, points: PackedVector3Array, radii: PackedFloat32Array, color: Variant, kind: float, flatten: float = 1.0, up_hint: Vector3 = Vector3.FORWARD, segments: int = 12, double_sided: bool = false, wave: float = 0.0) -> void:
	if _rig_only and not pivot.name in KEEP_PIVOTS:
		return
	super._sweep(pivot, points, radii, color, kind, flatten, up_hint, segments, double_sided, wave)


func _ellipsoid(pivot: Node3D, center: Vector3, radii: Vector3, color: Variant, kind: float, segments: int = 14, rings: int = 9, cut: Callable = Callable()) -> void:
	if _rig_only and not pivot.name in KEEP_PIVOTS:
		return
	super._ellipsoid(pivot, center, radii, color, kind, segments, rings, cut)


func _decal(pivot: Node3D, origin: Vector3, center: Vector2, size: Vector2, feature: float, side: float, color: Color) -> void:
	if _rig_only:
		return
	super._decal(pivot, origin, center, size, feature, side, color)


func _notification(what: int) -> void:
	# A detached runner can still receive a pending skeleton update; pause the
	# addon's spring-bone modifier so it never runs outside the tree.
	if what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_ENTER_TREE:
		_set_spring_bones_active(what == NOTIFICATION_ENTER_TREE)


func _set_spring_bones_active(value: bool) -> void:
	if not is_instance_valid(_skeleton):
		return
	for child in _skeleton.get_children(true):
		if child is SkeletonModifier3D:
			(child as SkeletonModifier3D).active = value


func _attach_model(model: Node3D) -> bool:
	add_child(model)
	model.name = "VrmModel"
	var skeleton: Skeleton3D = model.get_node_or_null("%GeneralSkeleton")
	if skeleton == null:
		model.queue_free()
		return false
	for bone_name in HUMAN_BONES:
		var index: int = skeleton.find_bone(bone_name)
		if index >= 0:
			_bone[bone_name] = index
	for required in ["Hips", "Spine", "Head", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot", "LeftUpperArm", "LeftLowerArm", "RightUpperArm", "RightLowerArm"]:
		if not _bone.has(required):
			remove_child(model)
			model.queue_free()
			_bone.clear()
			return false
	_model = model
	_skeleton = skeleton
	# VRM characters face +Z after import; runners face -Z.
	model.rotation = Vector3(0.0, PI, 0.0)
	var unscaled: Transform3D = _path_transform(skeleton)
	for bone_name in _bone:
		_rest_global[bone_name] = skeleton.get_bone_global_rest(_bone[bone_name])
	var thigh: float = 0.0
	var shin: float = 0.0
	for side in ["Left", "Right"]:
		thigh += (unscaled * _rest(side + "LowerLeg").origin).distance_to(unscaled * _rest(side + "UpperLeg").origin) * 0.5
		shin += (unscaled * _rest(side + "Foot").origin).distance_to(unscaled * _rest(side + "LowerLeg").origin) * 0.5
	# Scale the model so its legs match the gait's stride geometry.
	var scale_factor: float = clampf((THIGH_LENGTH + SHIN_LENGTH) / maxf(thigh + shin, 0.05), 0.2, 20.0)
	model.scale = Vector3.ONE * scale_factor
	_to_runner = _path_transform(skeleton)
	_to_skeleton = _to_runner.affine_inverse()
	_thigh = thigh * scale_factor
	_shin = shin * scale_factor
	var hip_joint: float = (_to_runner * _rest("LeftUpperLeg").origin).y
	var ankle: float = (_to_runner * _rest("LeftFoot").origin).y
	# The rig's hip joint sits 0.02 below its motion root; keep the model's
	# soles on the ground where the gait plants the ankle.
	_height_offset = (HIP_HEIGHT - 0.02) - hip_joint + (ankle - ANKLE_HEIGHT)
	_compute_alignment()
	_mount_horse_features()
	for child in _chest.get_children():
		if child.name == "BibNumber":
			child.visible = false
	return true


func _path_transform(node: Node) -> Transform3D:
	var result := Transform3D.IDENTITY
	var current: Node = node
	while current != null and current != self:
		if current is Node3D:
			result = (current as Node3D).transform * result
		current = current.get_parent()
	return result


func _rest(bone_name: String) -> Transform3D:
	return _rest_global.get(bone_name, Transform3D.IDENTITY)


## Rotations taking each limb's rest direction to straight down, the rig's
## rest pose (T-pose arms hang at the sides).
func _compute_alignment() -> void:
	_align.clear()
	var down: Vector3 = (_to_skeleton.basis * Vector3.DOWN).normalized()
	for side in ["Left", "Right"]:
		for pair in [["UpperLeg", "LowerLeg"], ["LowerLeg", "Foot"], ["UpperArm", "LowerArm"], ["LowerArm", "Hand"]]:
			var from_name: String = side + pair[0]
			var to_name: String = side + pair[1]
			if not _bone.has(to_name):
				continue
			var direction: Vector3 = _rest(to_name).origin - _rest(from_name).origin
			if direction.length() < 0.0001:
				continue
			_align[from_name] = _shortest_arc(direction.normalized(), down)
		if _align.has(side + "LowerArm"):
			_align[side + "Hand"] = _align[side + "LowerArm"]


func _shortest_arc(from: Vector3, to: Vector3) -> Basis:
	var axis: Vector3 = from.cross(to)
	var dot: float = clampf(from.dot(to), -1.0, 1.0)
	if axis.length() < 0.000001:
		if dot > 0.0:
			return Basis.IDENTITY
		var perpendicular: Vector3 = from.cross(Vector3.RIGHT if absf(from.x) < 0.9 else Vector3.FORWARD).normalized()
		return Basis(perpendicular, PI)
	return Basis(axis.normalized(), acos(dot))


func _mount_horse_features() -> void:
	var head_y: float = (_to_runner * _rest("Head").origin).y
	var top: float = head_y + 0.16
	for mesh in _model.find_children("*", "MeshInstance3D", true, false):
		var instance := mesh as MeshInstance3D
		if instance.mesh == null:
			continue
		var box: AABB = _path_transform(instance) * instance.mesh.get_aabb()
		top = maxf(top, box.end.y) if box.end.y < head_y + 0.45 else top
	_ear_lift = clampf(top - head_y - 0.035, 0.06, 0.3)
	_ear_mount = Node3D.new()
	_ear_mount.name = "EarMount"
	add_child(_ear_mount)
	for index in range(_ears.size()):
		var ear: Node3D = _ears[index]
		var side: float = -1.0 if index == 0 else 1.0
		ear.reparent(_ear_mount, false)
		ear.position = Vector3(side * 0.072, 0.0, 0.016)
	_tail_mount = Node3D.new()
	_tail_mount.name = "TailMount"
	add_child(_tail_mount)
	_tail.reparent(_tail_mount, false)
	_tail.position = Vector3.ZERO


func _rig_basis(node: Node3D) -> Basis:
	var result := Basis.IDENTITY
	var current: Node = node
	while current != null and current != self:
		if current is Node3D:
			result = (current as Node3D).basis * result
		current = current.get_parent()
	return result


func _pose_leg(index: int, phase: float, running: float, effort: float, fatigue: float) -> void:
	if not uses_model():
		super._pose_leg(index, phase, running, effort, fatigue)
		return
	# The built-in two-bone solve, using the model's own thigh and shin lengths.
	var target: Vector3 = _foot_target(phase, effort, fatigue)
	var side: float = -1.0 if index == 0 else 1.0
	target.y = lerpf(ANKLE_HEIGHT, target.y, running)
	target.z = lerpf(side * 0.025, target.z, running)
	var foot_pitch: float = target.x * running
	var lowest_sole: float = -0.105 * cos(foot_pitch) - sin(foot_pitch) * (0.0905 if foot_pitch > 0.0 else -0.1945)
	target.y = maxf(target.y, -lowest_sole + 0.002)
	var ankle_y: float = target.y - _body.position.y - _legs[index].position.y
	var ankle_z: float = target.z
	var distance: float = clampf(Vector2(ankle_y, ankle_z).length(), absf(_thigh - _shin) + 0.02, _thigh + _shin - 0.002)
	var hip_offset: float = acos(clampf((_thigh * _thigh + distance * distance - _shin * _shin) / (2.0 * _thigh * distance), -1.0, 1.0))
	var knee_bend: float = PI - acos(clampf((_thigh * _thigh + _shin * _shin - distance * distance) / (2.0 * _thigh * _shin), -1.0, 1.0))
	var hip_angle: float = atan2(-ankle_z, -ankle_y) + hip_offset
	_legs[index].rotation = Vector3(hip_angle, 0.0, 0.0)
	_shins[index].rotation = Vector3(-knee_bend, 0.0, 0.0)
	_feet[index].rotation = Vector3(foot_pitch - hip_angle + knee_bend, 0.0, 0.0)


func animate_runner(speed: float, elapsed: float, energy: float, active_skill: Variant, motion: Dictionary = {}) -> void:
	super.animate_runner(speed, elapsed, energy, active_skill, motion)
	if uses_model() and is_instance_valid(_body):
		_apply_pose()


func _apply_pose() -> void:
	var hips: Basis = _rig_basis(_hips)
	var chest: Basis = _rig_basis(_chest)
	var head: Basis = _rig_basis(_head)
	var targets: Dictionary = {
		"Hips": hips,
		"Spine": Basis(hips.get_rotation_quaternion().slerp(chest.get_rotation_quaternion(), 0.5)),
		"Chest": chest,
		"UpperChest": chest,
		"Neck": Basis(chest.get_rotation_quaternion().slerp(head.get_rotation_quaternion(), 0.5)),
		"Head": head,
	}
	for index in range(2):
		var side: String = "Left" if index == 0 else "Right"
		targets[side + "UpperLeg"] = _rig_basis(_legs[index])
		targets[side + "LowerLeg"] = _rig_basis(_shins[index])
		targets[side + "Foot"] = _rig_basis(_feet[index])
		targets[side + "UpperArm"] = _rig_basis(_arms[index])
		targets[side + "LowerArm"] = _rig_basis(_forearms[index])
		targets[side + "Hand"] = targets[side + "LowerArm"]
	var to_runner: Basis = _to_runner.basis.orthonormalized()
	var to_skeleton: Basis = to_runner.inverse()
	var globals: Dictionary = {}
	# Hips carry the gait's bounce; other bones keep their rest offsets.
	var lift: float = _body.position.y - HIP_HEIGHT + _height_offset
	var hips_offset: Vector3 = _to_skeleton.basis * Vector3(0.0, lift, 0.0)
	for bone_name in HUMAN_BONES:
		if not _bone.has(bone_name):
			continue
		var bone: int = _bone[bone_name]
		var parent: int = _skeleton.get_bone_parent(bone)
		var parent_global: Transform3D = _global_pose(parent, globals)
		var rest_local: Transform3D = _skeleton.get_bone_rest(bone)
		var rig: Basis = to_skeleton * targets[bone_name] * to_runner
		var desired := Basis(rig * _align.get(bone_name, Basis.IDENTITY) * _rest(bone_name).basis)
		var origin: Vector3 = parent_global * rest_local.origin
		if bone_name == "Hips":
			origin = _rest(bone_name).origin + hips_offset
		var local: Transform3D = parent_global.affine_inverse() * Transform3D(desired, origin)
		_skeleton.set_bone_pose_rotation(bone, local.basis.get_rotation_quaternion())
		if bone_name == "Hips":
			_skeleton.set_bone_pose_position(bone, local.origin)
		globals[bone] = Transform3D(desired, origin)
	_place_mount(_ear_mount, "Head", head, Vector3(0.0, _ear_lift, 0.0), globals)
	_place_mount(_tail_mount, "Hips", hips, _tail_offset, globals)


func _global_pose(bone: int, globals: Dictionary) -> Transform3D:
	if bone < 0:
		return Transform3D.IDENTITY
	if globals.has(bone):
		return globals[bone]
	var parent_global: Transform3D = _global_pose(_skeleton.get_bone_parent(bone), globals)
	var result: Transform3D = parent_global * _skeleton.get_bone_pose(bone)
	globals[bone] = result
	return result


func _place_mount(mount: Node3D, bone_name: String, rig: Basis, offset: Vector3, globals: Dictionary) -> void:
	if not is_instance_valid(mount) or not _bone.has(bone_name):
		return
	var at: Vector3 = _to_runner * (globals[_bone[bone_name]] as Transform3D).origin
	mount.transform = Transform3D(rig, at + rig * offset)
