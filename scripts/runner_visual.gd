extends Node3D
## Original procedural runner. Pose depends only on replay time/distance, never
## render delta, and does not modify the race state or simulation results.

const THIGH_LENGTH: float = 0.46
const SHIN_LENGTH: float = 0.46
const HIP_HEIGHT: float = 0.96
const ANKLE_HEIGHT: float = 0.105
var runner_id: int = 0
var _phase: float = 0.0
var _body: Node3D
var _hips: Node3D
var _chest: Node3D
var _head: Node3D
var _tail: Node3D
var _tail_tip: Node3D
var _ponytail: Node3D
var _hair_tip: Node3D
var _arms: Array[Node3D] = []
var _forearms: Array[Node3D] = []
var _legs: Array[Node3D] = []
var _shins: Array[Node3D] = []
var _feet: Array[Node3D] = []
var _ears: Array[Node3D] = []
var _eyes: Array[Node3D] = []
var _selection: MeshInstance3D
var _skill_ring: MeshInstance3D
var _name_label: Label3D
var _skill_label: Label3D
var _selected: bool = false
var _jersey_material: StandardMaterial3D


func _material(color: Color, emission: bool = false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.82
	if emission:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 0.3
	return material


func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	parent.add_child(instance)
	return instance


func _sphere(parent: Node3D, at: Vector3, dimensions: Vector3, material: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 12
	mesh.rings = 6
	var instance := _mesh(parent, mesh, at, material)
	instance.scale = dimensions
	return instance


func _box(parent: Node3D, at: Vector3, dimensions: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	return _mesh(parent, mesh, at, material)


func _capsule(parent: Node3D, at: Vector3, radius: float, height_value: float, material: Material) -> MeshInstance3D:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height_value
	mesh.radial_segments = 10
	mesh.rings = 3
	return _mesh(parent, mesh, at, material)


func _pivot(parent: Node3D, at: Vector3, node_name: String) -> Node3D:
	var node := Node3D.new()
	node.name = node_name
	node.position = at
	parent.add_child(node)
	return node


func _hair_lock(parent: Node3D, length_value: float, root_radius: float, tip_radius: float, material: Material, angle: float) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = root_radius
	mesh.bottom_radius = tip_radius
	mesh.height = length_value
	mesh.radial_segments = 10
	mesh.rings = 3
	var direction := Vector3(0.0,-cos(angle),-sin(angle))
	var strand := _mesh(parent,mesh,direction * length_value * 0.5,material)
	strand.rotation.x = angle


func configure(data: Dictionary) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_arms.clear()
	_forearms.clear()
	_legs.clear()
	_shins.clear()
	_feet.clear()
	_ears.clear()
	_eyes.clear()
	runner_id = int(data.get("id", 0))
	_phase = float(runner_id) * 1.618
	var color := Color(str(data.get("color", "#ee7b96")))
	var hair_color := Color(str(data.get("hair", "#765044")))
	var skin := _material(Color("f4c7a4"))
	var hair := _material(hair_color)
	var hair_light := _material(hair_color.lightened(0.13))
	var white := _material(Color("f3f2e5"))
	var navy := _material(Color("192a3c"))
	var gold := _material(Color("f1c46a"))
	var pink := _material(Color("e997a5"))
	_jersey_material = _material(color)
	var skirt_material := _material(color.darkened(0.17))
	_body = _pivot(self, Vector3(0.0, HIP_HEIGHT, 0.0), "MotionRoot")
	_hips = _pivot(_body, Vector3.ZERO, "Hips")
	_chest = _pivot(_body, Vector3(0.0, 0.30, 0.0), "Shoulders")
	# Tapered athletic silhouette; the short skirt leaves knee recovery visible.
	var jersey := CylinderMesh.new()
	jersey.top_radius = 0.225
	jersey.bottom_radius = 0.178
	jersey.height = 0.56
	jersey.radial_segments = 12
	var torso := _mesh(_chest, jersey, Vector3(0.0, 0.01, 0.0), _jersey_material)
	torso.scale.z = 0.76
	_box(_chest, Vector3(0.0, 0.06, -0.166), Vector3(0.075, 0.36, 0.018), white)
	_box(_chest, Vector3(0.0, 0.11, -0.181), Vector3(0.066, 0.085, 0.012), gold)
	for side in [-1.0, 1.0]:
		_box(_chest, Vector3(side * 0.169, -0.04, 0.0), Vector3(0.025, 0.37, 0.21), white)
	_sphere(_hips, Vector3(0.0, -0.01, 0.0), Vector3(0.43, 0.25, 0.32), navy)
	var skirt := CylinderMesh.new()
	skirt.top_radius = 0.19
	skirt.bottom_radius = 0.285
	skirt.height = 0.23
	skirt.radial_segments = 12
	_mesh(_hips, skirt, Vector3(0.0, -0.04, 0.0), skirt_material)
	var trim := CylinderMesh.new()
	trim.top_radius = 0.279
	trim.bottom_radius = 0.285
	trim.height = 0.035
	trim.radial_segments = 12
	_mesh(_hips, trim, Vector3(0.0, -0.139, 0.0), white)
	_capsule(_chest, Vector3(0.0, 0.35, 0.0), 0.078, 0.19, skin)
	_head = _pivot(_chest, Vector3(0.0, 0.65, -0.016), "Head")
	_sphere(_head, Vector3.ZERO, Vector3(0.55, 0.60, 0.52), skin)
	_sphere(_head, Vector3(0.0, 0.085, 0.07), Vector3(0.60, 0.58, 0.49), hair)
	for side in [-1.0, 1.0]:
		_sphere(_head, Vector3(side * 0.24, -0.01, 0.015), Vector3(0.12, 0.43, 0.28), hair)
	for bang_index in range(5):
		var offset: float = float(bang_index) - 2.0
		var bang := _sphere(_head, Vector3(offset * 0.087, 0.19 - absf(offset) * 0.014, -0.209), Vector3(0.126, 0.23, 0.14), hair_light)
		bang.rotation.z = offset * -0.13
	for side in [-1.0, 1.0]:
		var eye := _pivot(_head, Vector3(side * 0.098, -0.015, -0.246), "EyeLeft" if side < 0.0 else "EyeRight")
		_sphere(eye, Vector3.ZERO, Vector3(0.095, 0.13, 0.027), white)
		_sphere(eye, Vector3(side * 0.002, -0.006, -0.014), Vector3(0.054, 0.088, 0.018), navy)
		_sphere(eye, Vector3(side * 0.012, 0.018, -0.025), Vector3(0.018, 0.025, 0.008), white)
		_eyes.append(eye)
		var brow := _box(_head, Vector3(side * 0.1, 0.073, -0.252), Vector3(0.086, 0.016, 0.012), hair)
		brow.rotation.z = side * 0.10
		_sphere(_head, Vector3(side * 0.17, -0.09, -0.219), Vector3(0.056, 0.026, 0.012), pink)
		var ear := _pivot(_head, Vector3(side * 0.19, 0.255, 0.025), "EarLeft" if side < 0.0 else "EarRight")
		var ear_mesh := CylinderMesh.new()
		ear_mesh.top_radius = 0.018
		ear_mesh.bottom_radius = 0.072
		ear_mesh.height = 0.37
		ear_mesh.radial_segments = 6
		_mesh(ear, ear_mesh, Vector3(0.0, 0.16, 0.0), hair)
		_sphere(ear, Vector3(0.0, 0.15, -0.052), Vector3(0.053, 0.23, 0.014), pink)
		_ears.append(ear)
	_sphere(_head, Vector3(0.0, -0.102, -0.262), Vector3(0.034, 0.029, 0.026), skin)
	_box(_head, Vector3(0.0, -0.158, -0.236), Vector3(0.055, 0.012, 0.011), navy)
	_sphere(_head, Vector3(-0.263, 0.16, 0.01), Vector3(0.15, 0.10, 0.11), _jersey_material)
	_sphere(_head, Vector3(-0.319, 0.16, 0.01), Vector3(0.08, 0.16, 0.055), white)
	_ponytail = _pivot(_head, Vector3(0.0, 0.15, 0.23), "Ponytail")
	_sphere(_ponytail, Vector3(0.0, -0.01, 0.045), Vector3(0.17, 0.12, 0.14), _jersey_material)
	_hair_lock(_ponytail,0.32,0.085,0.060,hair,-0.70)
	_hair_tip = _pivot(_ponytail, Vector3(0.0,-cos(-0.70),-sin(-0.70)) * 0.32, "HairTip")
	_hair_lock(_hair_tip,0.29,0.061,0.008,hair_light,-0.12)
	_tail = _pivot(_hips, Vector3(0.0, 0.015, 0.17), "Tail")
	_hair_lock(_tail,0.38,0.094,0.072,hair,-0.85)
	_tail_tip = _pivot(_tail, Vector3(0.0,-cos(-0.85),-sin(-0.85)) * 0.38, "TailTip")
	_hair_lock(_tail_tip,0.36,0.073,0.010,hair_light,-0.15)
	for side in [-1.0, 1.0]:
		var arm := _pivot(_chest, Vector3(side * 0.258, 0.235, 0.005), "ArmLeft" if side < 0.0 else "ArmRight")
		_capsule(arm, Vector3(0.0, -0.09, 0.0), 0.087, 0.23, _jersey_material)
		_capsule(arm, Vector3(0.0, -0.21, 0.0), 0.065, 0.19, skin)
		var forearm := _pivot(arm, Vector3(0.0, -0.29, 0.0), "Elbow")
		_capsule(forearm, Vector3(0.0, -0.125, 0.0), 0.06, 0.27, skin)
		_capsule(forearm, Vector3(0.0, -0.235, 0.0), 0.064, 0.065, white)
		_sphere(forearm, Vector3(0.0, -0.29, -0.008), Vector3(0.118, 0.14, 0.12), skin)
		_arms.append(arm)
		_forearms.append(forearm)
		var leg := _pivot(_hips, Vector3(side * 0.14, -0.015, 0.0), "ThighLeft" if side < 0.0 else "ThighRight")
		_capsule(leg, Vector3(0.0, -0.11, 0.0), 0.085, 0.27, navy)
		_capsule(leg, Vector3(0.0, -0.27, 0.0), 0.078, 0.37, skin)
		var shin := _pivot(leg, Vector3(0.0, -THIGH_LENGTH, 0.0), "Knee")
		_capsule(shin, Vector3(0.0, -0.20, 0.0), 0.067, 0.43, white)
		_box(shin, Vector3(0.0, -0.09, -0.066), Vector3(0.068, 0.033, 0.012), _jersey_material)
		var foot := _pivot(shin, Vector3(0.0, -SHIN_LENGTH, 0.0), "Ankle")
		_sphere(foot, Vector3(0.0, -0.035, -0.052), Vector3(0.17, 0.13, 0.30), _jersey_material)
		_box(foot, Vector3(0.0, -0.092, -0.052), Vector3(0.17, 0.026, 0.285), navy)
		_box(foot, Vector3(0.0, 0.006, -0.080), Vector3(0.093, 0.016, 0.065), white)
		_legs.append(leg)
		_shins.append(shin)
		_feet.append(foot)
	var selection_mesh := TorusMesh.new()
	selection_mesh.inner_radius = 0.44
	selection_mesh.outer_radius = 0.48
	selection_mesh.rings = 24
	selection_mesh.ring_segments = 5
	_selection = _mesh(self, selection_mesh, Vector3(0.0, 0.035, 0.0), _material(Color("d0ed8b"), true))
	_selection.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var skill_mesh := TorusMesh.new()
	skill_mesh.inner_radius = 0.55
	skill_mesh.outer_radius = 0.575
	skill_mesh.rings = 24
	skill_mesh.ring_segments = 5
	_skill_ring = _mesh(self, skill_mesh, Vector3(0.0, 0.055, 0.0), _material(color.lightened(0.3), true))
	_skill_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_skill_ring.visible = false
	_name_label = Label3D.new()
	_name_label.text = "%02d" % (runner_id + 1)
	_name_label.position = Vector3(0.0, 2.77, 0.0)
	_name_label.pixel_size = 0.008
	_name_label.modulate = color.lightened(0.22)
	_name_label.outline_modulate = Color("15293a")
	_name_label.outline_size = 8
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.no_depth_test = true
	add_child(_name_label)
	_skill_label = Label3D.new()
	_skill_label.position = Vector3(0.0, 3.15, 0.0)
	_skill_label.font_size = 28
	_skill_label.pixel_size = 0.008
	_skill_label.modulate = Color("e3f8b6")
	_skill_label.outline_modulate = Color("15293a")
	_skill_label.outline_size = 8
	_skill_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_skill_label.visible = false
	add_child(_skill_label)
	var segments: Array[Node3D] = [_hips,_chest,_head,_tail,_tail_tip,_ponytail,_hair_tip]
	segments.append_array(_arms)
	segments.append_array(_forearms)
	segments.append_array(_legs)
	segments.append_array(_shins)
	segments.append_array(_feet)
	segments.append_array(_ears)
	segments.append_array(_eyes)
	for segment in segments:
		_merge_static_parts(segment)
	set_selected(_selected)
	animate_runner(0.0, 0.0, 1.0, "")


func _merge_static_parts(parent: Node3D) -> void:
	var builders: Dictionary = {}
	var materials: Dictionary = {}
	for child in parent.get_children():
		if not child is MeshInstance3D:
			continue
		var instance: MeshInstance3D = child
		var material: Material = instance.material_override
		var key: int = material.get_instance_id()
		if not builders.has(key):
			var builder := SurfaceTool.new()
			builder.begin(Mesh.PRIMITIVE_TRIANGLES)
			builders[key] = builder
			materials[key] = material
		var builder: SurfaceTool = builders[key]
		builder.append_from(instance.mesh, 0, instance.transform)
		parent.remove_child(instance)
		instance.queue_free()
	for key in builders:
		var builder: SurfaceTool = builders[key]
		_mesh(parent, builder.commit(), Vector3.ZERO, materials[key])


func set_selected(value: bool) -> void:
	_selected = value
	if is_instance_valid(_selection):
		_selection.visible = value
	if is_instance_valid(_name_label):
		_name_label.font_size = 42 if value else 34


func _foot_target(phase: float, effort: float, fatigue: float) -> Vector3:
	# x is ankle pitch; y/z are the sagittal target above the ground.
	# A planted stance and arcing heel recovery replace marching sines.
	var stance: float = lerpf(0.42, 0.34, effort)
	var reach: float = lerpf(0.28, 0.40, effort) * (1.0 - fatigue * 0.18)
	var trailing: float = lerpf(0.35, 0.46, effort) * (1.0 - fatigue * 0.16)
	if phase < stance:
		var contact: float = phase / stance
		var toe_off: float = smoothstep(0.72, 1.0, contact)
		return Vector3(lerpf(0.14,0.0,minf(contact * 5.0,1.0)) - toe_off * 0.40, ANKLE_HEIGHT + toe_off * 0.045, lerpf(-reach,trailing,contact))
	var swing: float = (phase - stance) / (1.0 - stance)
	var heel_lift: float = lerpf(0.53,0.70,effort) * (1.0 - fatigue * 0.22)
	var start := Vector2(ANKLE_HEIGHT + 0.045,trailing)
	var control_a := Vector2(heel_lift,trailing + 0.09)
	var control_b := Vector2(heel_lift,-reach - 0.12)
	var end := Vector2(ANKLE_HEIGHT,-reach)
	var inverse: float = 1.0 - swing
	var point: Vector2 = inverse * inverse * inverse * start + 3.0 * inverse * inverse * swing * control_a + 3.0 * inverse * swing * swing * control_b + swing * swing * swing * end
	return Vector3(lerpf(-0.40,0.14,smoothstep(0.05,0.80,swing)),point.x,point.y)


func _pose_leg(index: int, phase: float, running: float, effort: float, fatigue: float) -> void:
	var target: Vector3 = _foot_target(phase,effort,fatigue)
	var side: float = -1.0 if index == 0 else 1.0
	target.y = lerpf(ANKLE_HEIGHT,target.y,running)
	target.z = lerpf(side * 0.025,target.z,running)
	var foot_pitch: float = target.x * running
	var lowest_sole: float = -0.105 * cos(foot_pitch) - sin(foot_pitch) * (0.0905 if foot_pitch > 0.0 else -0.1945)
	target.y = maxf(target.y,-lowest_sole + 0.002)
	var ankle_y: float = target.y - _body.position.y - _legs[index].position.y
	var ankle_z: float = target.z
	var distance: float = clampf(Vector2(ankle_y,ankle_z).length(),0.10,THIGH_LENGTH + SHIN_LENGTH - 0.002)
	var hip_offset: float = acos(clampf((THIGH_LENGTH * THIGH_LENGTH + distance * distance - SHIN_LENGTH * SHIN_LENGTH) / (2.0 * THIGH_LENGTH * distance),-1.0,1.0))
	var knee_bend: float = PI - acos(clampf((THIGH_LENGTH * THIGH_LENGTH + SHIN_LENGTH * SHIN_LENGTH - distance * distance) / (2.0 * THIGH_LENGTH * SHIN_LENGTH),-1.0,1.0))
	var hip_angle: float = atan2(-ankle_z,-ankle_y) + hip_offset
	_legs[index].rotation = Vector3(hip_angle,0.0,0.0)
	_shins[index].rotation = Vector3(-knee_bend,0.0,0.0)
	_feet[index].rotation = Vector3(foot_pitch - hip_angle + knee_bend,0.0,0.0)


func animate_runner(speed: float, elapsed: float, energy: float, active_skill: Variant, motion: Dictionary = {}) -> void:
	if not is_instance_valid(_body):
		return
	var safe_speed: float = maxf(0.0,speed)
	var running: float = smoothstep(0.15,6.0,safe_speed)
	var progress: float = clampf(float(motion.get("progress",0.0)),0.0,1.0)
	var fatigue: float = 1.0 - smoothstep(0.07,0.30,energy)
	# Distance progress is an illustrative effort cue, not actual spurt state.
	var effort: float = maxf(smoothstep(17.0,24.0,safe_speed),smoothstep(0.66,0.88,progress) * 0.70) * (1.0 - fatigue * 0.35)
	if bool(motion.get("is_spurt",false)):
		effort = 1.0 - fatigue * 0.35
	var traveled: float = maxf(0.0,float(motion.get("distance",0.0)))
	# Accumulated distance stays continuous as speed changes. Old four-argument
	# callers retain a deterministic fixed-cadence animation.
	var cycle: float = _phase + TAU * (maxf(elapsed,0.0) * (1.35 if motion.has("distance") else 2.45) + traveled * 0.06)
	var sway: float = sin(cycle)
	var bounce: float = (1.0 - cos(cycle * 2.0)) * 0.022 * running
	_body.position = Vector3(0.0,HIP_HEIGHT + bounce - fatigue * 0.035 * running,0.0)
	_body.rotation = Vector3.ZERO
	_hips.rotation = Vector3(0.0,sway * 0.075 * running,0.0)
	_chest.rotation = Vector3(-lerpf(0.08,0.23,effort) * running - fatigue * 0.10 * running,-sway * 0.10 * running,-sway * 0.026 * running)
	_head.rotation = Vector3(-_chest.rotation.x * 0.58,sway * 0.035 * running,-_chest.rotation.z * 0.65)
	for index in range(2):
		var side: float = -1.0 if index == 0 else 1.0
		var leg_phase: float = fposmod(cycle / TAU + float(index) * 0.5,1.0)
		_pose_leg(index,leg_phase,running,effort,fatigue)
		# Arms oppose the forward thigh, elbows held near a right angle.
		var arm_swing: float = sin(cycle + float(index) * PI + 0.65)
		_arms[index].rotation = Vector3(lerpf(-0.06,-0.12 - arm_swing * lerpf(0.46,0.72,effort),running),side * 0.06 * running,side * (0.10 + fatigue * 0.05))
		_forearms[index].rotation = Vector3(lerpf(0.16,1.40 + arm_swing * 0.20 - fatigue * 0.18,running),0.0,side * 0.06 * running)
		_ears[index].rotation = Vector3(sin(cycle * 2.0 - 0.5 + float(index) * 0.18) * 0.055 * running + effort * 0.09,0.0,side * (-0.14 - fatigue * 0.13) + sin(cycle - float(index)) * 0.026 * running)
		var blink_clock: float = fposmod(elapsed + float(runner_id) * 0.71,4.2)
		var blink: float = 1.0 - sin(clampf((blink_clock - 3.95) / 0.18,0.0,1.0) * PI) * 0.92 if blink_clock >= 3.95 and blink_clock <= 4.13 else 1.0
		_eyes[index].scale.y = blink * (1.0 - fatigue * 0.18)
	_tail.rotation = Vector3(-0.06 - running * 0.25 + sin(cycle * 2.0 - 0.8) * 0.08 * running,sin(cycle - 0.7) * 0.13 * running,sin(cycle - 0.8) * 0.16 * running)
	_tail_tip.rotation = Vector3(sin(cycle * 2.0 - 1.1) * 0.15 * running,0.0,sin(cycle - 1.3) * 0.13 * running)
	_ponytail.rotation = Vector3(-running * 0.17 + sin(cycle * 2.0 - 0.9) * 0.075 * running,sin(cycle - 1.0) * 0.10 * running,sin(cycle - 0.6) * 0.11 * running)
	_hair_tip.rotation = Vector3(sin(cycle * 2.0 - 1.6) * 0.16 * running,0.0,sin(cycle - 1.0) * 0.13 * running)
	var skill_text: String = str(active_skill) if active_skill != null else ""
	var skill_active: bool = not skill_text.is_empty() and skill_text != "false" and skill_text != "0" and skill_text != "<null>"
	_skill_ring.visible = skill_active
	var popup_text: String = str(motion.get("skill_popup",""))
	_skill_label.visible = (skill_active or not popup_text.is_empty()) and _selected
	var display_skill: String = popup_text if not popup_text.is_empty() else skill_text
	_skill_label.text = ("✦ Activated: " if not popup_text.is_empty() else "Active: ") + (display_skill.left(45) + "…" if display_skill.length() > 46 else display_skill)
	_skill_ring.scale = Vector3.ONE * (1.0 + sin(elapsed * 6.0) * 0.06)
	_skill_ring.position.y = 0.055

