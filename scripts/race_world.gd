extends Node3D
## A lightweight original 3D stadium, shared by desktop and Android builds.

const RunnerVisual = preload("res://scripts/runner_visual.gd")
const CourseGeometry = preload("res://scripts/course_geometry.gd")
const LAP_METERS: float = 1200.0
const HALF_STRAIGHT: float = 47.0
const INNER_RADIUS: float = 28.0
const LANE_WIDTH: float = 0.91
const TRACK_WIDTH: float = 10.8
const PERIMETER: float = 4.0 * HALF_STRAIGHT + TAU * INNER_RADIUS
const FINISH_X: float = 13.0

var course: Dictionary = {}
var roster: Array = []
var camera: Camera3D
var _runners: Dictionary = {}
var _runner_root: Node3D
var _camera_mode: int = 0
var _focus_id: int = 0
var _last_states: Array = []
var _camera_initialized: bool = false
var _look_target: Vector3 = Vector3.ZERO
var _environment_root: Node3D
var _elapsed: float = 0.0
var _materials: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _lighting_built: bool = false
var _camera_safe_rect: Rect2 = Rect2(0.02, 0.14, 0.76, 0.72)
var geometry: RefCounted


func _material(hex: String, roughness: float = 0.9) -> StandardMaterial3D:
	var key: String = "%s/%.2f" % [hex, roughness]
	if _materials.has(key):
		return _materials[key] as StandardMaterial3D
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(hex)
	material.roughness = roughness
	_materials[key] = material
	return material


func _track_material(dirt: bool) -> StandardMaterial3D:
	var material: StandardMaterial3D = _material("#947b59" if dirt else "#617a48", 1.0)
	var noise := FastNoiseLite.new()
	noise.seed = 731
	noise.frequency = 0.34
	noise.fractal_octaves = 2
	# Synchronous, tiny generated texture avoids background texture-generation
	# jobs surviving a course reset or immediate mobile shutdown.
	var grain: Image = Image.create(128, 128, false, Image.FORMAT_RGB8)
	for y in range(128):
		for x in range(128):
			var shade: float = 0.86 + noise.get_noise_2d(float(x), float(y)) * 0.11
			grain.set_pixel(x, y, Color(shade, shade, shade))
	grain.generate_mipmaps()
	material.albedo_texture = ImageTexture.create_from_image(grain)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return material


func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	instance.material_override = material
	parent.add_child(instance)
	return instance


func _box(at: Vector3, dimensions: Vector3, material: Material, parent: Node3D = null) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	var instance := _mesh(_environment_root if parent == null else parent, mesh, at, material)
	if dimensions.y <= 0.5:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


func _cylinder(at: Vector3, radius: float, height_value: float, material: Material, top_radius: float = -1.0, segments: int = 12) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.height = height_value
	mesh.radial_segments = segments
	return _mesh(_environment_root, mesh, at, material)


func _sphere(at: Vector3, dimensions: Vector3, material: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 10
	mesh.rings = 5
	var instance := _mesh(_environment_root, mesh, at, material)
	instance.scale = dimensions
	return instance


func _beam(from: Vector3, to: Vector3, thickness: float, material: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = thickness
	mesh.bottom_radius = thickness
	mesh.height = from.distance_to(to)
	mesh.radial_segments = 6
	var instance := _mesh(_environment_root, mesh, (from + to) * 0.5, material)
	var direction: Vector3 = (to - from).normalized()
	var right: Vector3 = direction.cross(Vector3.FORWARD).normalized()
	if right.length_squared() < 0.01:
		right = direction.cross(Vector3.RIGHT).normalized()
	instance.basis = Basis(right, direction, right.cross(direction).normalized())
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


func _oval_point(progress: float, radius: float) -> Vector3:
	var distance: float = fposmod(progress, 1.0) * PERIMETER
	if distance < HALF_STRAIGHT * 2.0:
		return Vector3(-HALF_STRAIGHT + distance, 0.0, radius)
	distance -= HALF_STRAIGHT * 2.0
	if distance < PI * INNER_RADIUS:
		var angle: float = PI * 0.5 - distance / INNER_RADIUS
		return Vector3(HALF_STRAIGHT + cos(angle) * radius, 0.0, sin(angle) * radius)
	distance -= PI * INNER_RADIUS
	if distance < HALF_STRAIGHT * 2.0:
		return Vector3(HALF_STRAIGHT - distance, 0.0, -radius)
	distance -= HALF_STRAIGHT * 2.0
	var angle: float = -PI * 0.5 - distance / INNER_RADIUS
	return Vector3(-HALF_STRAIGHT + cos(angle) * radius, 0.0, sin(angle) * radius)


func _race_position(distance: float, lane: float) -> Vector3:
	if geometry != null:
		var at: Vector3 = geometry.point(distance,0.14+clampf(lane,0.0,10.0)/10.0*(geometry.track_width-0.28))
		return at+Vector3.UP*0.055
	var direction: float = 1.0 if bool(course.get("clockwise", true)) else -1.0
	var finish_progress: float = (HALF_STRAIGHT + FINISH_X) / PERIMETER
	var progress: float = finish_progress - direction * float(course.get("distance", 1600)) / LAP_METERS + direction * distance / LAP_METERS
	var at: Vector3 = _oval_point(progress, INNER_RADIUS + 0.7 + clampf(lane, 0.0, 10.0) * LANE_WIDTH)
	at.y = 0.055
	return at


func _display_lane(state: Dictionary) -> float:
	var source_lane: float = float(state.get("lane", 0.0))
	if str(state.get("simulation_mode","comparison")) == "field":
		# One shared coordinate system for every simulated runner; no A/B strips.
		return clampf(source_lane / maxf(float(state.get("lane_max",11.25)),0.1),0.0,1.0) * 10.0
	if roster.size() != 2:
		return source_lane
	var runner_index: int = 0
	for index in range(roster.size()):
		if int(roster[index].get("id", index)) == int(state.get("id", 0)):
			runner_index = index
			break
	# These are side-by-side illustrative comparison strips. Keep the original
	# trace untouched while showing each build's lateral motion inside its strip.
	return 0.65 + float(runner_index) * 4.0 + clampf(source_lane, 0.0, 10.0) * 0.23


func _runner_scale(state: Dictionary) -> float:
	if geometry != null: return CourseGeometry.WORLD_SCALE
	# The shared race uses one common scale, matching the compressed track's
	# longitudinal metres. Never move individuals apart to resolve visual traffic.
	return minf(PERIMETER / LAP_METERS,10.0 * LANE_WIDTH / maxf(float(state.get("lane_max",11.25)),0.1)) if str(state.get("simulation_mode","comparison")) == "field" else 1.0


func _stadium_band(inner: float, outer: float, height_value: float, material: Material) -> void:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SEGMENTS: int = 256
	for index in range(SEGMENTS):
		var t0: float = float(index) / float(SEGMENTS)
		var t1: float = float(index + 1) / float(SEGMENTS)
		var a: Vector3 = _oval_point(t0, inner) + Vector3.UP * height_value
		var b: Vector3 = _oval_point(t0, outer) + Vector3.UP * height_value
		var c: Vector3 = _oval_point(t1, inner) + Vector3.UP * height_value
		var d: Vector3 = _oval_point(t1, outer) + Vector3.UP * height_value
		for point in [a, c, b, b, c, d]:
			builder.set_normal(Vector3.UP)
			builder.set_uv(Vector2(point.x, point.z) * 0.045)
			builder.add_vertex(point)
	var instance := _mesh(_environment_root, builder.commit(), Vector3.ZERO, material)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _filled_oval(radius: float, height_value: float, material: Material) -> void:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(256):
		var a: Vector3 = _oval_point(float(index) / 256.0, radius) + Vector3.UP * height_value
		var b: Vector3 = _oval_point(float(index + 1) / 256.0, radius) + Vector3.UP * height_value
		for point in [Vector3(0.0, height_value, 0.0), b, a]:
			builder.set_normal(Vector3.UP)
			builder.add_vertex(point)
	var instance := _mesh(_environment_root, builder.commit(), Vector3.ZERO, material)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func build_world(new_course: Dictionary) -> void:
	course = new_course.duplicate(true)
	geometry = null
	if course.has("corners"):
		geometry = CourseGeometry.new()
		geometry.configure(course)
	for child in get_children():
		if child is WorldEnvironment or child is DirectionalLight3D:
			continue
		remove_child(child)
		child.queue_free()
	_runners.clear()
	_last_states.clear()
	_materials.clear()
	_rng.seed = 42117
	_camera_initialized = false
	_environment_root = Node3D.new()
	_environment_root.name = "Stadium"
	add_child(_environment_root)
	_runner_root = Node3D.new()
	_runner_root.name = "Runners"
	add_child(_runner_root)
	if not _lighting_built:
		_build_lighting()
		_lighting_built = true
	_build_track()
	var decor_start: int = _environment_root.get_child_count()
	if geometry == null or not geometry.straight_only: _build_infield()
	if geometry != null: _fit_decorations(decor_start,Vector3(maxf(0.75,geometry.straight_length/94.0),1.0,maxf(0.45,geometry.radius/28.0*0.85)))
	decor_start = _environment_root.get_child_count()
	_build_stadium()
	_build_scenery()
	if geometry != null:
		_fit_decorations(decor_start,Vector3(maxf(1.0,geometry.straight_length/94.0),1.0,maxf(0.8,(geometry.radius+geometry.track_width+8.0)/44.0)))
		# Put the main stand beside the home straight. A 180-degree rotation
		# preserves mesh winding and faces the seats toward the racing surface.
		for index in range(decor_start,_environment_root.get_child_count()):
			var child: Node3D = _environment_root.get_child(index)
			child.position=child.position.rotated(Vector3.UP,PI)
			child.rotate_y(PI)
	_merge_static_geometry()
	camera = Camera3D.new()
	camera.name = "RaceCamera"
	camera.current = true
	camera.fov = 44.0
	camera.near = 0.3
	camera.far = 1100.0
	add_child(camera)
	_update_camera(0.0)


func _fit_decorations(first: int, fit: Vector3) -> void:
	for index in range(first,_environment_root.get_child_count()):
		var child: Node3D = _environment_root.get_child(index)
		child.position *= fit
		child.scale *= fit


func _merge_static_geometry() -> void:
	# Hundreds of repeated stadium pieces share a material. Baking those pieces
	# reduces mobile draw calls without changing their original procedural shapes.
	var builders: Dictionary = {}
	var materials: Dictionary = {}
	var shadows: Dictionary = {}
	for child in _environment_root.get_children():
		if not child is MeshInstance3D:
			continue
		var instance: MeshInstance3D = child
		var material: Material = instance.material_override
		var key: String = "%d/%d" % [material.get_instance_id(), instance.cast_shadow]
		if not builders.has(key):
			var builder := SurfaceTool.new()
			builder.begin(Mesh.PRIMITIVE_TRIANGLES)
			builders[key] = builder
			materials[key] = material
			shadows[key] = instance.cast_shadow
		var builder: SurfaceTool = builders[key]
		builder.append_from(instance.mesh, 0, instance.transform)
		_environment_root.remove_child(instance)
		instance.queue_free()
	for key in builders:
		var builder: SurfaceTool = builders[key]
		var instance := _mesh(_environment_root, builder.commit(), Vector3.ZERO, materials[key])
		instance.cast_shadow = int(shadows[key]) as GeometryInstance3D.ShadowCastingSetting


func _build_lighting() -> void:
	var environment_node := WorldEnvironment.new()
	var environment := Environment.new()
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("7696ab")
	sky_material.sky_horizon_color = Color("d4dbd6")
	sky_material.ground_bottom_color = Color("4c6047")
	sky_material.ground_horizon_color = Color("b8c2ad")
	sky_material.sky_curve = 0.28
	sky.sky_material = sky_material
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("cbdce4")
	environment.ambient_light_energy = 0.24
	environment.ambient_light_sky_contribution = 0.0
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.fog_enabled = false
	environment.fog_light_color = Color("c0ded6")
	environment.fog_light_energy = 0.7
	environment.fog_density = 0.0009
	environment_node.environment = environment
	add_child(environment_node)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, -24.0, 0.0)
	sun.light_color = Color("fff0db")
	sun.light_energy = 0.48
	sun.shadow_bias = 0.10
	sun.shadow_opacity = 0.58
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)


func _build_track() -> void:
	if geometry != null:
		_build_course_track()
		return
	var grass: StandardMaterial3D = _material("#617657")
	var pale: StandardMaterial3D = _material("#d9ded3")
	var dark: StandardMaterial3D = _material("#304b4c")
	_box(Vector3(0.0, -0.34, 0.0), Vector3(760.0, 0.5, 620.0), grass)
	_filled_oval(INNER_RADIUS + TRACK_WIDTH + 6.0, -0.04, _material("#9b9b85"))
	_filled_oval(INNER_RADIUS + TRACK_WIDTH + 2.1, 0.0, _material("#506849"))
	var dirt: bool = str(course.get("surface", "Turf")).to_lower() == "dirt"
	# A racecourse has continuous turf, not painted running lanes. Fine deterministic
	# grain and a narrow maintained verge give scale without distracting stripes.
	_stadium_band(INNER_RADIUS, INNER_RADIUS + TRACK_WIDTH, 0.055, _track_material(dirt))
	_filled_oval(INNER_RADIUS - 0.3, 0.07, _material("#3e5a40"))
	_filled_oval(INNER_RADIUS - 1.2, 0.08, _material("#5a7251"))
	_stadium_band(INNER_RADIUS - 0.18, INNER_RADIUS + 0.02, 0.065, _material("#7e8e60"))
	_stadium_band(INNER_RADIUS + TRACK_WIDTH, INNER_RADIUS + TRACK_WIDTH + 0.23, 0.065, _material("#7e8e60"))
	# Thin tubular safety rails: two continuous runs, with low understated posts.
	for radius in [INNER_RADIUS - 0.50, INNER_RADIUS + TRACK_WIDTH + 0.75]:
		for index in range(160):
			var a: Vector3 = _oval_point(float(index) / 160.0, radius)
			var b: Vector3 = _oval_point(float(index + 1) / 160.0, radius)
			_beam(a + Vector3.UP * 0.40, b + Vector3.UP * 0.40, 0.023, pale)
			if index % 2 == 0:
				_box(a + Vector3.UP * 0.20, Vector3(0.04, 0.40, 0.04), pale)
	# Slim timing line and photo-finish posts replace the oversized overhead arch.
	_box(Vector3(FINISH_X, 0.083, INNER_RADIUS + TRACK_WIDTH * 0.5), Vector3(0.12, 0.012, TRACK_WIDTH), pale)
	for z_value in [INNER_RADIUS - 1.2, INNER_RADIUS + TRACK_WIDTH + 1.35]:
		_cylinder(Vector3(FINISH_X, 1.55, z_value), 0.09, 3.1, pale, -1.0, 8)
		_box(Vector3(FINISH_X, 2.78, z_value), Vector3(0.16, 0.72, 0.62), dark)
		_box(Vector3(FINISH_X - 0.10, 2.78, z_value), Vector3(0.035, 0.58, 0.46), pale)
	for marker_index in range(6):
		var marker_point: Vector3 = _oval_point(float(marker_index) / 6.0, INNER_RADIUS + TRACK_WIDTH + 1.6)
		_cylinder(marker_point + Vector3.UP * 0.7, 0.055, 1.4, pale, -1.0, 6)
		var plate: MeshInstance3D = _box(marker_point + Vector3.UP * 1.43, Vector3(0.48, 0.38, 0.08), dark)
		plate.look_at(Vector3(0.0, plate.position.y, 0.0), Vector3.UP)


func _course_band(inner: float, outer: float, height_value: float, material: Material) -> void:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for route in geometry.render_routes():
		var samples: PackedFloat32Array=route.samples
		for index in range(samples.size()-1):
			var a: Vector3 = _surface_point(route.kind,samples[index],inner)+Vector3.UP*height_value
			var b: Vector3 = _surface_point(route.kind,samples[index],outer)+Vector3.UP*height_value
			var c: Vector3 = _surface_point(route.kind,samples[index+1],inner)+Vector3.UP*height_value
			var d: Vector3 = _surface_point(route.kind,samples[index+1],outer)+Vector3.UP*height_value
			var vertices: Array = [a,c,b,b,c,d] if not geometry.clockwise else [a,b,c,b,d,c]
			for point in vertices:
				builder.set_normal(Vector3.UP)
				builder.set_uv(Vector2(point.x,point.z)*0.045)
				builder.add_vertex(point)
	var instance := _mesh(_environment_root,builder.commit(),Vector3.ZERO,material)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _surface_point(kind: String,value: float,lateral: float) -> Vector3:
	return geometry.surface_point(value,lateral) if kind=="ring" else geometry.point(value,lateral)


func _build_course_track() -> void:
	var pale: StandardMaterial3D = _material("#d9ded3")
	var dark: StandardMaterial3D = _material("#304b4c")
	_box(Vector3(0.0,minf(-0.8,geometry.bounds.position.y-0.55),0.0),Vector3(1100.0,0.5,850.0),_material("#617657"))
	# Surface, rails, markers and runners share this exact distance mapping.
	# This replaces the old unrelated 1,200 m visual lap on every racecourse.
	_course_band(-1.4,geometry.track_width+1.4,-0.035,_material("#506849"))
	_course_band(0.0,geometry.track_width,0.055,_track_material(str(course.get("surface","Turf")).to_lower()=="dirt"))
	_course_band(-0.04,0.02,0.065,_material("#7e8e60"))
	_course_band(geometry.track_width,geometry.track_width+0.06,0.065,_material("#7e8e60"))
	for route in geometry.render_routes(12.0):
		var samples: PackedFloat32Array=route.samples
		for lateral in [-0.14,geometry.track_width+0.14]:
			for index in range(samples.size()-1):
				var a: Vector3 = _surface_point(route.kind,samples[index],lateral)
				var b: Vector3 = _surface_point(route.kind,samples[index+1],lateral)
				_beam(a+Vector3.UP*0.30,b+Vector3.UP*0.30,0.012,pale)
				if index%2==0: _box(a+Vector3.UP*0.15,Vector3(0.025,0.30,0.025),pale)
	var finish: float = float(course.distance)
	_course_marker(finish,"FINISH",pale,dark)
	_course_marker(0.0,"START",_material("#c0d48a"),dark)
	# Remaining-distance boards sit at actual race meters, not six arbitrary
	# equally spaced places on a generic oval.
	for remaining in range(200,int(finish),200):
		var at: Vector3 = geometry.point(finish-float(remaining),geometry.track_width+0.5)
		_cylinder(at+Vector3.UP*0.45,0.025,0.9,pale,-1.0,6)
		var label := Label3D.new()
		label.text = str(remaining)
		label.position = at+Vector3.UP*1.02
		label.font_size = 36
		label.pixel_size = 0.009
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = Color("f4edce")
		label.outline_size = 5
		_environment_root.add_child(label)


func _course_marker(meters: float, text_value: String, pale: Material, dark: Material) -> void:
	var inside: Vector3 = geometry.point(meters,0.0)
	var outside: Vector3 = geometry.point(meters,geometry.track_width)
	_beam(inside+Vector3.UP*0.071,outside+Vector3.UP*0.071,0.025,pale)
	for at in [inside,outside]:
		_cylinder(at+Vector3.UP*0.65,0.035,1.3,pale,-1.0,8)
		_box(at+Vector3.UP*1.15,Vector3(0.09,0.32,0.18),dark)
	var label := Label3D.new()
	label.text = text_value
	label.position = outside+Vector3.UP*1.55
	label.font_size = 42
	label.pixel_size = 0.012
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color("d9f1b3")
	label.outline_size = 5
	_environment_root.add_child(label)


func _build_infield() -> void:
	var pale := _material("#a8ad98")
	var water := _material("#547d80", 0.28)
	# Mown pitch, walking paths and a lily pond occupy the centre of the oval.
	for stripe in range(13):
		_box(Vector3(-43.0 + float(stripe) * 7.0, 0.10, 0.0), Vector3(7.0, 0.025, 34.0), _material("#526d49" if stripe % 2 == 0 else "#566f4c"))
	_box(Vector3(-8.0, 0.125, -4.0), Vector3(75.0, 0.035, 1.1), pale)
	_box(Vector3(-30.0, 0.13, 0.0), Vector3(1.1, 0.035, 38.0), pale)
	var pond := _cylinder(Vector3(35.0, 0.125, 4.0), 8.0, 0.035, water, -1.0, 36)
	pond.scale.z = 1.55
	var pond_bank := _cylinder(Vector3(35.0, 0.105, 4.0), 8.65, 0.035, _material("#788b65"), -1.0, 36)
	pond_bank.scale.z = 1.53
	for index in range(5):
		var stone := _sphere(Vector3(28.0 + float(index) * 3.0, 0.28, 14.1 + sin(float(index)) * 0.8), Vector3(1.4, 0.8, 1.0), _material("#b6bfa9"))
		stone.rotation.y = float(index) * 1.2
	# Low club pavilion, two parasols and planter boxes.
	_box(Vector3(-11.0, 1.3, -11.0), Vector3(12.0, 2.6, 5.0), _material("#b8b9a5"))
	_box(Vector3(-11.0, 2.84, -11.0), Vector3(13.5, 0.4, 6.6), _material("#2f5962"))
	for index in range(4):
		_box(Vector3(-15.5 + float(index) * 3.0, 1.43, -8.45), Vector3(1.8, 1.3, 0.08), _material("#699fa5"))
	for at in [Vector3(-9.0, 0.0, 8.0), Vector3(2.0, 0.0, 9.0)]:
		_cylinder(at + Vector3.UP * 1.8, 0.07, 3.6, _material("#c9cab8"))
		_cylinder(at + Vector3.UP * 3.55, 2.8, 0.9, _material("#e8e8ca"), 0.0, 8)
		_cylinder(at + Vector3.UP * 0.78, 1.1, 0.15, _material("#b89b73"), -1.0, 12)
	for index in range(9):
		_tree(Vector3(-57.0 + float(index % 3) * 5.0, 0.0, -11.0 + float(index / 3) * 9.0), 0.72 + _rng.randf() * 0.32)
	for x_value in [-20.0, -2.0, 16.0]:
		_box(Vector3(x_value, 0.30, 18.0), Vector3(7.0, 0.6, 1.5), _material("#e9e2c9"))
		for flower in range(7):
			_sphere(Vector3(x_value - 2.7 + float(flower) * 0.9, 0.80, 18.0), Vector3(1.0, 0.9, 1.0), _material("#aa7880" if flower % 2 == 0 else "#b0ad72"))


func _build_stadium() -> void:
	var concrete := _material("#aeb4a8")
	var navy := _material("#30464d")
	var mint := _material("#798b7d")
	var lime := _material("#80977d")
	# Back-straight grandstand with deep tier shadows and alternating seat blocks.
	for tier in range(7):
		_box(Vector3(0.0, 0.65 + float(tier) * 1.0, -48.0 - float(tier) * 1.55), Vector3(112.0, 1.1 + float(tier) * 2.0, 1.65), concrete)
		for block in range(12):
			var material: Material = _material("#4c6d71" if (block + tier) % 3 != 0 else "#6e8270")
			_box(Vector3(-51.0 + float(block) * 9.2, 1.35 + float(tier) * 2.0, -48.1 - float(tier) * 1.55), Vector3(7.8, 0.22, 1.30), material)
			for spectator in range(3):
				var person_x: float = -53.0 + float(block) * 9.2 + float(spectator) * 2.1
				var person_y: float = 1.55 + float(tier) * 2.0
				_box(Vector3(person_x, person_y, -48.05 - float(tier) * 1.55), Vector3(0.44, 0.53, 0.36), _material(["#b9aa8e", "#956d61", "#3c6269", "#638183", "#929b78"][(_rng.randi() % 5)]))
	_box(Vector3(0.0, 15.1, -56.8), Vector3(118.0, 0.36, 21.0), navy)
	_box(Vector3(0.0, 14.72, -46.0), Vector3(119.0, 0.22, 0.36), lime)
	for x_value in [-54.0, -27.0, 0.0, 27.0, 54.0]:
		_box(Vector3(x_value, 7.7, -62.0), Vector3(0.7, 15.4, 0.7), navy)
	_box(Vector3(0.0, 2.0, -44.4), Vector3(111.0, 2.1, 0.38), mint)
	for index in range(6):
		var x_value: float = -45.0 + float(index) * 18.0
		_box(Vector3(x_value, 1.9, -44.14), Vector3(15.0, 0.85, 0.1), navy if index % 2 == 0 else lime)
		var sponsor := Label3D.new()
		sponsor.text = "HORIZON" if index % 2 == 0 else "RACE CLUB"
		sponsor.position = Vector3(x_value, 1.98, -44.02)
		sponsor.font_size = 48
		sponsor.pixel_size = 0.010
		sponsor.modulate = Color("ecf5df") if index % 2 == 0 else Color("24404b")
		sponsor.outline_size = 0
		_environment_root.add_child(sponsor)
	# Front terraces stay low so they never hide the race from the camera.
	for tier in range(3):
		_box(Vector3(-17.0, 0.4 + float(tier) * 0.48, 48.0 + float(tier) * 1.8), Vector3(70.0, 0.8 + float(tier) * 0.96, 1.7), concrete)
		_box(Vector3(-17.0, 0.87 + float(tier) * 0.96, 48.0 + float(tier) * 1.8), Vector3(69.0, 0.14, 1.3), _material("#789994"))
	# An infield scoreboard and four floodlights establish a real sporting venue.
	_box(Vector3(15.0, 4.2, -19.0), Vector3(8.0, 3.8, 0.35), navy)
	_box(Vector3(15.0, 6.16, -19.0), Vector3(8.1, 0.12, 0.40), lime)
	for x_value in [11.0, 19.0]:
		_box(Vector3(x_value, 1.5, -19.0), Vector3(0.4, 3.0, 0.4), navy)
	var screen_label := Label3D.new()
	screen_label.text = "HORIZON\nRACE DAY\n✦  GRAND PRIX  ✦"
	screen_label.position = Vector3(15.0, 4.35, -18.78)
	screen_label.font_size = 72
	screen_label.pixel_size = 0.011
	screen_label.modulate = Color("d9f1b3")
	screen_label.outline_size = 0
	_environment_root.add_child(screen_label)
	for at in [Vector3(-62.0, 0.0, -58.0), Vector3(62.0, 0.0, -58.0), Vector3(-60.0, 0.0, 57.0), Vector3(61.0, 0.0, 54.0)]:
		_cylinder(at + Vector3.UP * 11.5, 0.23, 23.0, _material("#adbbb7"), 0.14, 8)
		_box(at + Vector3.UP * 23.0, Vector3(5.7, 1.7, 0.65), navy)
		for bulb in range(5):
			_box(at + Vector3(-2.0 + float(bulb), 23.0, 0.36), Vector3(0.62, 0.8, 0.08), _material("#fff4c6"))


func _tree(at: Vector3, size_value: float) -> void:
	_cylinder(at + Vector3.UP * 1.5 * size_value, 0.28 * size_value, 3.0 * size_value, _material("#826f51"), 0.17 * size_value, 7)
	_sphere(at + Vector3.UP * 4.2 * size_value, Vector3(4.1, 5.2, 4.0) * size_value, _material("#3c5d43"))
	_sphere(at + Vector3(0.9, 5.0, 0.0) * size_value, Vector3(3.2, 3.7, 3.3) * size_value, _material("#5a7452"))


func _build_scenery() -> void:
	for index in range(42):
		var t: float = float(index) / 42.0
		var at: Vector3 = _oval_point(t, 53.0 + _rng.randf_range(-2.5, 4.0))
		if at.z < -44.0 and absf(at.x) < 65.0:
			continue
		_tree(at, _rng.randf_range(1.0, 1.7))
	for index in range(18):
		var x_value: float = -145.0 + float(index) * 17.0
		var height_value: float = _rng.randf_range(11.0, 29.0)
		var z_value: float = -105.0 - _rng.randf_range(0.0, 26.0)
		_box(Vector3(x_value, height_value * 0.5, z_value), Vector3(_rng.randf_range(8.0, 13.0), height_value, 9.0), _material("#94a7a5" if index % 2 == 0 else "#a4b4af"))
		_box(Vector3(x_value, height_value + 0.2, z_value), Vector3(10.0, 0.4, 10.0), _material("#7a9190"))
	for index in range(12):
		var angle: float = float(index) * TAU / 12.0
		var hill := _sphere(Vector3(cos(angle) * 340.0, 2.0, sin(angle) * 320.0), Vector3(195.0, 76.0 + _rng.randf() * 24.0, 160.0), _material("#a1b3ad" if index % 2 == 0 else "#aab9b2"))
		hill.rotation.y = _rng.randf() * TAU
	# Wind flags echo the interface accent and give the venue a festival identity.
	for index in range(8):
		var at := Vector3(-48.0 + float(index) * 14.0, 0.0, -69.0)
		_cylinder(at + Vector3.UP * 7.0, 0.085, 14.0, _material("#dfe4cc"), -1.0, 6)
		_box(at + Vector3(1.1, 12.8, 0.0), Vector3(2.3, 2.8, 0.06), _material("#80977d" if index % 2 == 0 else "#4d8690"))


func set_roster(new_roster: Array) -> void:
	roster = new_roster.duplicate(true)
	if not is_instance_valid(_runner_root):
		return
	for child in _runner_root.get_children():
		_runner_root.remove_child(child)
		child.queue_free()
	_runners.clear()
	_last_states.clear()
	for index in range(roster.size()):
		var data: Dictionary = roster[index]
		var runner := Node3D.new()
		runner.set_script(RunnerVisual)
		_runner_root.add_child(runner)
		runner.call("configure", data)
		var identifier: int = int(data.get("id", index))
		_runners[identifier] = runner
		var lane: float = float(index) * 0.70 + 0.5
		var offset: float = -float(index / 8) * 6.0
		var state: Dictionary = data.duplicate(true)
		state["distance"] = offset
		state["lane"] = lane
		state["speed"] = 0.0
		state["energy"] = 1.0
		state["active_skill"] = ""
		_last_states.append(state)
	update_race(_last_states.duplicate(true), 0.0, 0.0)
	set_focus(_focus_id)
	_camera_initialized = false
	_update_camera(0.0)


func update_race(states: Array, elapsed: float, delta: float) -> void:
	_elapsed = elapsed
	_last_states = states
	for state_value in states:
		var state: Dictionary = state_value
		var identifier: int = int(state.get("id", 0))
		if not _runners.has(identifier):
			continue
		var runner: Node3D = _runners[identifier]
		runner.scale = Vector3.ONE * _runner_scale(state)
		var distance: float = float(state.get("distance", 0.0))
		var lane: float = _display_lane(state)
		var at: Vector3 = _race_position(distance, lane)
		var next: Vector3 = _race_position(distance + 2.0, lane)
		if str(state.get("simulation_mode","comparison")) == "field" and float(state.get("speed",0.0)) > 0.1:
			var future: Dictionary = state.duplicate()
			future.lane = float(state.lane) + float(state.get("lateral_velocity",0.0)) * 2.0 / float(state.speed)
			next = _race_position(distance + 2.0,_display_lane(future))
		runner.position = at
		if at.distance_squared_to(next) > 0.0001:
			runner.look_at(next, Vector3.UP)
		var speed: float = float(state.get("speed", 0.0))
		runner.call("animate_runner", speed, elapsed, float(state.get("energy", 1.0)), state.get("active_skill", ""), {"distance": distance, "progress": clampf(distance / maxf(float(course.get("distance", 1600)), 1.0), 0.0, 1.0),"skill_popup":state.get("skill_popup",""),"active_skill_names":state.get("active_skills",[])})
	_update_camera(delta)


func set_camera_mode(mode: int) -> void:
	_camera_mode = clampi(mode, 0, 2)
	_camera_initialized = false
	_update_camera(0.0)


func set_focus(runner_id: int) -> void:
	_focus_id = runner_id
	for identifier in _runners:
		var runner: Node3D = _runners[identifier]
		runner.call("set_selected", int(identifier) == runner_id)
	if _camera_mode == 1:
		_camera_initialized = false
		_update_camera(0.0)


func set_camera_safe_rect(rect: Rect2) -> void:
	var bounded: Rect2 = rect.intersection(Rect2(0.0, 0.0, 1.0, 1.0))
	if bounded.size.x < 0.12 or bounded.size.y < 0.12:
		return
	if _camera_safe_rect.is_equal_approx(bounded):
		return
	_camera_safe_rect = bounded
	_update_camera(0.0)


func _update_camera(_delta: float) -> void:
	if not is_instance_valid(camera):
		return
	var focus_distance: float = 0.0
	var focus_lane: float = 4.0
	var subjects: Array[Vector3] = []
	var subject_scales: Array[float] = []
	var found_focus: bool = false
	for state_value in _last_states:
		var state: Dictionary = state_value
		if _camera_mode == 1 and int(state.get("id", 0)) != _focus_id:
			continue
		focus_distance += float(state.get("distance", 0.0))
		focus_lane += _display_lane(state) - 4.0
		subjects.append(_race_position(float(state.get("distance", 0.0)), _display_lane(state)))
		subject_scales.append(_runner_scale(state))
		found_focus = true
	if found_focus:
		focus_distance /= float(subjects.size())
		focus_lane = 4.0 + (focus_lane - 4.0) / float(subjects.size())
	else:
		subjects.append(_race_position(0.0, 4.0))
		subject_scales.append(1.0)
	var at: Vector3 = _race_position(focus_distance, focus_lane)
	# Symmetric sampling rounds the straight/curve joins without a frame-history
	# filter. The same race state always yields the same camera, including seeks.
	var tangent: Vector3 = (_race_position(focus_distance + 12.0, focus_lane) - _race_position(focus_distance - 12.0, focus_lane)).normalized()
	var outward: Vector3 = (_race_position(focus_distance, focus_lane + 0.5) - at).normalized()
	var target: Vector3 = Vector3.ZERO
	for point in subjects:
		target += point
	var subject_scale: float = subject_scales[0]
	target = target / float(subjects.size()) + Vector3.UP * 1.50 * subject_scale
	var offset: Vector3 = tangent * 3.8 - outward * 11.5 + Vector3.UP * 5.0
	var bounds: Array[Vector3] = []
	for index in range(subjects.size()):
		var point: Vector3 = subjects[index]
		var model_scale: float = subject_scales[index]
		for x in [-0.65, 0.65]:
			for z in [-0.65, 0.65]:
				bounds.append(point + Vector3(x, -0.10, z) * model_scale)
				bounds.append(point + Vector3(x, 3.40, z) * model_scale)
	camera.fov = 44.0
	var minimum_distance: float = 12.0 * subject_scale
	if _camera_mode == 1:
		offset = -tangent * 8.5 + outward * 4.0 + Vector3.UP * 3.6
		minimum_distance = 10.0 * subject_scale
		camera.fov = 48.0
	elif _camera_mode == 2:
		target = Vector3(0.0, 4.0, -7.0)
		offset = Vector3(0.65, 1.20, 1.1)
		minimum_distance = 190.0
		camera.fov = 46.0
		bounds.clear()
		for x in [-90.0, 90.0]:
			for z in [-68.0, 52.0]:
				bounds.append(Vector3(x, 0.0, z))
				bounds.append(Vector3(x, 22.0, z))
		if geometry != null:
			var track_bounds: AABB = geometry.bounds.grow(12.0)
			target = track_bounds.get_center()+Vector3.UP*2.0
			bounds.clear()
			for x in [track_bounds.position.x,track_bounds.end.x]:
				for z in [track_bounds.position.z,track_bounds.end.z]:
					bounds.append(Vector3(x,0.0,z))
					bounds.append(Vector3(x,8.0,z))
	var view_direction: Vector3 = offset.normalized()
	var view_basis: Basis = Basis.looking_at(-view_direction, Vector3.UP)
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var aspect: float = maxf(viewport_size.x / maxf(viewport_size.y, 1.0), 0.5)
	var tangent_half_fov: float = tan(deg_to_rad(camera.fov) * 0.5)
	var usable_x: float = maxf(_camera_safe_rect.size.x * 0.5 - 0.035, 0.025)
	var usable_y: float = maxf(_camera_safe_rect.size.y * 0.5 - 0.045, 0.025)
	var distance: float = minimum_distance
	for point in bounds:
		var relative: Vector3 = point - target
		var depth: float = relative.dot(view_basis.z)
		distance = maxf(distance, absf(relative.dot(view_basis.x)) / (2.0 * tangent_half_fov * aspect * usable_x) + depth)
		distance = maxf(distance, absf(relative.dot(view_basis.y)) / (2.0 * tangent_half_fov * usable_y) + depth)
	camera.position = target + view_direction * distance
	_look_target = target
	camera.look_at(target, Vector3.UP)
	# Optical offset puts the composition in the unobscured UI region. Fit uses
	# the same rectangle, preserving feet and ears at narrow landscape sizes.
	var center: Vector2 = _camera_safe_rect.get_center()
	camera.h_offset = (0.5 - center.x) * 2.0 * distance * tangent_half_fov * aspect
	camera.v_offset = (center.y - 0.5) * 2.0 * distance * tangent_half_fov
	_camera_initialized = true
