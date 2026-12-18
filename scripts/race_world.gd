extends Node3D
## A lightweight original 3D stadium, shared by desktop and Android builds.

const RunnerVisual = preload("res://scripts/vrm_runner_visual.gd")
const CourseGeometry = preload("res://scripts/course_geometry.gd")
const LAP_METERS: float = 1200.0
const HALF_STRAIGHT: float = 47.0
const INNER_RADIUS: float = 28.0
const LANE_WIDTH: float = 0.91
const TRACK_WIDTH: float = 10.8
const PERIMETER: float = 4.0 * HALF_STRAIGHT + TAU * INNER_RADIUS
const FINISH_X: float = 13.0
const BROADCAST_GROUP_METERS: float = 9.0

const SKY_SHADER := """
shader_type sky;
uniform vec3 top_color : source_color = vec3(0.2, 0.5, 0.93);
uniform vec3 horizon_color : source_color = vec3(0.78, 0.9, 1.0);
uniform vec3 ground_color : source_color = vec3(0.62, 0.78, 0.56);
uniform vec3 cloud_shadow_color : source_color = vec3(0.82, 0.86, 0.97);
uniform vec3 cloud_color : source_color = vec3(1.0);
uniform vec3 sun_glow_color : source_color = vec3(1.0, 0.95, 0.85);
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float value = 0.0;
	float amplitude = 0.55;
	for (int octave = 0; octave < 4; octave++) { value += noise(p) * amplitude; p *= 2.07; amplitude *= 0.5; }
	return value;
}
void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	vec3 color = mix(horizon_color, top_color, pow(clamp(h, 0.0, 1.0), 0.5));
	if (h < 0.0) { color = mix(horizon_color, ground_color, clamp(-h * 5.0, 0.0, 1.0)); }
	if (h > 0.01) {
		// Flat cel clouds: a bright body with a soft lavender underside.
		vec2 uv = d.xz / (h + 0.12) * 0.9;
		float n = fbm(uv * 0.9 + vec2(3.1, 7.7));
		float body = smoothstep(0.56, 0.6, n) * smoothstep(0.01, 0.16, h);
		float shade = smoothstep(0.6, 0.72, fbm(uv * 0.9 + vec2(3.13, 7.66)));
		vec3 cloud = mix(cloud_shadow_color, cloud_color, shade);
		color = mix(color, cloud, body * 0.96);
	}
	float sun = max(dot(d, normalize(vec3(0.42, 0.72, 0.55))), 0.0);
	color += sun_glow_color * pow(sun, 64.0) * 0.5;
	COLOR = color;
}
"""

const TRACK_SHADER := """
shader_type spatial;
render_mode diffuse_toon, specular_disabled;
uniform bool dirt = false;
uniform float width = 3.0;
uniform float stripe_length = 1.7;
varying vec3 world_position;
vec3 to_linear(vec3 c) { return mix(pow((c + vec3(0.055)) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045))); }
float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() { world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float grain = noise(world_position.xz * 9.0) * 0.6 + noise(world_position.xz * 1.3) * 0.4;
	vec3 color;
	if (dirt) {
		float harrow = 0.5 + 0.5 * sin(UV.y / width * 140.0 + noise(world_position.xz * 2.0) * 2.0);
		color = mix(vec3(0.55, 0.42, 0.3), vec3(0.62, 0.49, 0.36), harrow * 0.3 + grain * 0.7);
		float worn = smoothstep(0.45, 0.0, UV.y / width);
		color = mix(color, vec3(0.48, 0.36, 0.25), worn * 0.35);
	} else {
		float stripe = step(0.5, fract(UV.x / stripe_length));
		color = mix(vec3(0.2, 0.47, 0.15), vec3(0.26, 0.55, 0.19), stripe);
		color *= 0.93 + grain * 0.12;
		// Inside lanes are worn a little paler, as on a real turf course.
		float worn = smoothstep(0.35, 0.0, UV.y / width) * (0.5 + 0.5 * noise(world_position.xz * 3.0));
		color = mix(color, vec3(0.4, 0.52, 0.26), worn * 0.3);
	}
	ALBEDO = OUTPUT_IS_SRGB ? color : to_linear(color);
	ROUGHNESS = 1.0;
}
"""

const CROWD_SHADER := """
shader_type spatial;
render_mode diffuse_toon, specular_disabled;
uniform float cell = 0.55;
varying vec3 world_position;
vec3 to_linear(vec3 c) { return mix(pow((c + vec3(0.055)) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045))); }
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void vertex() { world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = vec2(world_position.x + world_position.z, world_position.y) / cell;
	vec2 id = floor(p);
	vec2 f = fract(p);
	float r = hash(id);
	vec3 shirt = vec3(0.95, 0.93, 0.9);
	if (r < 0.18) shirt = vec3(0.92, 0.4, 0.45);
	else if (r < 0.32) shirt = vec3(0.35, 0.55, 0.92);
	else if (r < 0.44) shirt = vec3(0.98, 0.82, 0.35);
	else if (r < 0.55) shirt = vec3(0.4, 0.78, 0.55);
	else if (r < 0.7) shirt = vec3(0.25, 0.27, 0.38);
	float head = step(length((f - vec2(0.5, 0.72)) * vec2(1.0, 1.2)), 0.2);
	float body = step(abs(f.x - 0.5), 0.3) * step(f.y, 0.55);
	vec3 seat = vec3(0.32, 0.42, 0.58);
	vec3 color = mix(seat, shirt, body * step(0.12, hash(id + 7.0)));
	color = mix(color, vec3(0.95, 0.8, 0.68) * (0.8 + 0.4 * hash(id + 3.0)), head * step(0.12, hash(id + 7.0)));
	ALBEDO = OUTPUT_IS_SRGB ? color : to_linear(color);
	ROUGHNESS = 1.0;
}
"""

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
	# Cel-shaded venue: hard light/shadow terminator like the runners.
	material.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	material.specular_mode = BaseMaterial3D.SPECULAR_TOON if roughness < 0.5 else BaseMaterial3D.SPECULAR_DISABLED
	_materials[key] = material
	return material


func _shader(key: String, code: String) -> ShaderMaterial:
	if _materials.has(key):
		return _materials[key] as ShaderMaterial
	var shader := Shader.new()
	shader.code = code
	var material := ShaderMaterial.new()
	material.shader = shader
	_materials[key] = material
	return material

func _track_material(dirt: bool) -> ShaderMaterial:
	# UV.x runs along the course and UV.y across it (world units), so turf gets
	# broadcast-style mowing stripes and dirt gets harrow lines.
	var material: ShaderMaterial = _shader("track-dirt" if dirt else "track-turf", TRACK_SHADER)
	material.set_shader_parameter("dirt", dirt)
	material.set_shader_parameter("width", geometry.track_width if geometry != null else TRACK_WIDTH)
	material.set_shader_parameter("stripe_length", 1.7 if geometry != null else 6.0)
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
		var corners: Array = [[t0, inner], [t1, inner], [t0, outer], [t0, outer], [t1, inner], [t1, outer]]
		for corner in corners:
			var point: Vector3 = _oval_point(corner[0], corner[1]) + Vector3.UP * height_value
			builder.set_normal(Vector3.UP)
			builder.set_uv(Vector2(float(corner[0]) * PERIMETER, float(corner[1]) - INNER_RADIUS))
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
	var sky_material := ShaderMaterial.new()
	var sky_shader := Shader.new()
	sky_shader.code = SKY_SHADER
	sky_material.shader = sky_shader
	sky.sky_material = sky_material
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("cfe2ff")
	environment.ambient_light_energy = 0.3
	# Forward+ and Mobile add light in linear space, where the same energies read
	# a little darker than in Compatibility.
	var linear_lighting: bool = RenderingServer.get_current_rendering_method() != "gl_compatibility"
	if linear_lighting:
		environment.ambient_light_energy = 0.42
	environment.ambient_light_sky_contribution = 0.0
	# Linear tonemapping keeps the saturated anime palette; a mild glow lets
	# skill auras and highlights bloom.
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	environment.tonemap_exposure = 1.0
	environment.adjustment_enabled = true
	environment.adjustment_saturation = 1.04
	environment.adjustment_contrast = 1.06
	if linear_lighting:
		environment.adjustment_saturation = 1.12
	environment.glow_enabled = true
	environment.glow_intensity = 0.3
	environment.glow_bloom = 0.04
	environment.glow_hdr_threshold = 1.2
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	environment.fog_enabled = true
	environment.fog_light_color = Color("d4e8fb")
	environment.fog_light_energy = 1.0
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_depth_begin = 260.0
	environment.fog_depth_end = 900.0
	environment.fog_depth_curve = 1.6
	environment.fog_density = 0.85
	environment.fog_sky_affect = 0.0
	environment_node.environment = environment
	add_child(environment_node)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46.0, -32.0, 0.0)
	sun.light_color = Color("fff6e6")
	sun.light_energy = 0.86 if linear_lighting else 0.7
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 1.2
	sun.shadow_opacity = 0.72
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)

func _build_track() -> void:
	if geometry != null:
		_build_course_track()
		return
	var pale: StandardMaterial3D = _material("#fbfbf6", 0.4)
	var dark: StandardMaterial3D = _material("#2b3f63")
	_box(Vector3(0.0, -0.34, 0.0), Vector3(760.0, 0.5, 620.0), _material("#5f9a42"))
	_filled_oval(INNER_RADIUS + TRACK_WIDTH + 6.0, -0.04, _material("#d9cdb0"))
	_filled_oval(INNER_RADIUS + TRACK_WIDTH + 2.1, 0.0, _material("#4d8a36"))
	var dirt: bool = str(course.get("surface", "Turf")).to_lower() == "dirt"
	_stadium_band(INNER_RADIUS, INNER_RADIUS + TRACK_WIDTH, 0.055, _track_material(dirt))
	_filled_oval(INNER_RADIUS - 0.3, 0.07, _material("#4f9a3a"))
	_filled_oval(INNER_RADIUS - 1.2, 0.08, _material("#78bd55"))
	# Thick white tubular rails on posts, the signature racecourse frame.
	for radius in [INNER_RADIUS - 0.50, INNER_RADIUS + TRACK_WIDTH + 0.75]:
		for index in range(160):
			var a: Vector3 = _oval_point(float(index) / 160.0, radius)
			var b: Vector3 = _oval_point(float(index + 1) / 160.0, radius)
			_beam(a + Vector3.UP * 0.62, b + Vector3.UP * 0.62, 0.06, pale)
			if index % 2 == 0:
				_box(a + Vector3.UP * 0.31, Vector3(0.07, 0.62, 0.07), pale)
	_box(Vector3(FINISH_X, 0.083, INNER_RADIUS + TRACK_WIDTH * 0.5), Vector3(0.12, 0.012, TRACK_WIDTH), pale)
	for z_value in [INNER_RADIUS - 1.2, INNER_RADIUS + TRACK_WIDTH + 1.35]:
		_cylinder(Vector3(FINISH_X, 1.55, z_value), 0.09, 3.1, pale, -1.0, 8)
		_cylinder(Vector3(FINISH_X, 3.2, z_value), 0.5, 0.08, _material("#e8463f"), -1.0, 16).rotation.x = PI * 0.5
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
		var along_scale: float = 1.0 if route.kind=="ring" else CourseGeometry.WORLD_SCALE
		for index in range(samples.size()-1):
			var corners: Array = [[samples[index],inner],[samples[index+1],inner],[samples[index],outer],[samples[index],outer],[samples[index+1],inner],[samples[index+1],outer]]
			if geometry.clockwise:
				corners = [corners[0],corners[2],corners[1],corners[3],corners[5],corners[4]]
			for corner in corners:
				builder.set_normal(Vector3.UP)
				builder.set_uv(Vector2(float(corner[0])*along_scale,float(corner[1])))
				builder.add_vertex(_surface_point(route.kind,corner[0],corner[1])+Vector3.UP*height_value)
	var instance := _mesh(_environment_root,builder.commit(),Vector3.ZERO,material)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _surface_point(kind: String,value: float,lateral: float) -> Vector3:
	return geometry.surface_point(value,lateral) if kind=="ring" else geometry.point(value,lateral)


func _course_wall(lateral: float, bottom: float, top: float, material: Material, step: float = 12.0) -> void:
	# Vertical ribbon that follows the course (hedges and rail skirts).
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for route in geometry.render_routes(step):
		var samples: PackedFloat32Array = route.samples
		for index in range(samples.size()-1):
			var a: Vector3 = _surface_point(route.kind,samples[index],lateral)
			var b: Vector3 = _surface_point(route.kind,samples[index+1],lateral)
			var normal: Vector3 = (b-a).cross(Vector3.UP).normalized()
			var quad: Array = [a+Vector3.UP*bottom,b+Vector3.UP*bottom,a+Vector3.UP*top,a+Vector3.UP*top,b+Vector3.UP*bottom,b+Vector3.UP*top]
			for point in quad:
				builder.set_normal(normal)
				builder.add_vertex(point)
			for order in [0,2,1,3,5,4]:
				builder.set_normal(-normal)
				builder.add_vertex(quad[order])
	var instance := _mesh(_environment_root,builder.commit(),Vector3.ZERO,material)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_course_track() -> void:
	var pale: StandardMaterial3D = _material("#fbfbf6",0.4)
	var dark: StandardMaterial3D = _material("#2b3f63")
	var dirt: bool = str(course.get("surface","Turf")).to_lower()=="dirt"
	_box(Vector3(0.0,minf(-0.8,geometry.bounds.position.y-0.55),0.0),Vector3(1100.0,0.5,850.0),_material("#5f9a42"))
	# Surface, rails, markers and runners share this exact distance mapping.
	_course_band(-1.4,geometry.track_width+1.4,-0.035,_material("#4d8a36"))
	_course_band(0.0,geometry.track_width,0.055,_track_material(dirt))
	_course_band(-0.05,0.0,0.06,_material("#e9e4d2"))
	_course_band(geometry.track_width,geometry.track_width+0.05,0.06,_material("#e9e4d2"))
	# A JRA-style venue: a second course beside this one (dirt inside turf,
	# turf outside dirt) adds depth without affecting the race coordinates.
	if not geometry.straight_only:
		if dirt: _course_band(geometry.track_width+0.55,geometry.track_width+2.6,0.03,_track_material(false))
		else: _course_band(-2.6,-0.55,0.03,_track_material(true))
	# Thick white rails with a skirt, and a trimmed hedge behind the outside rail.
	var rail_height: float = 0.19
	for route in geometry.render_routes(12.0):
		var samples: PackedFloat32Array=route.samples
		for lateral in [-0.14,geometry.track_width+0.14]:
			for index in range(samples.size()-1):
				var a: Vector3 = _surface_point(route.kind,samples[index],lateral)
				var b: Vector3 = _surface_point(route.kind,samples[index+1],lateral)
				_beam(a+Vector3.UP*rail_height,b+Vector3.UP*rail_height,0.022,pale)
				_box(a+Vector3.UP*rail_height*0.5,Vector3(0.022,rail_height,0.022),pale)
	_course_wall(-0.14,rail_height-0.07,rail_height-0.012,pale)
	_course_wall(geometry.track_width+0.14,rail_height-0.07,rail_height-0.012,pale)
	_course_wall(geometry.track_width+0.45,0.0,0.24,_material("#3f8a3a"))
	_course_wall(geometry.track_width+0.62,0.0,0.24,_material("#3f8a3a"))
	_course_band(geometry.track_width+0.45,geometry.track_width+0.62,0.24,_material("#4f9c45"))
	var finish: float = float(course.distance)
	_course_marker(finish,"GOAL",pale,dark)
	_course_marker(0.0,"START",_material("#ffd45c"),dark)
	# Remaining-distance poles at actual race meters (red and white, JRA-like).
	for remaining in range(200,int(finish),200):
		var at: Vector3 = geometry.point(finish-float(remaining),geometry.track_width+0.3)
		_cylinder(at+Vector3.UP*0.3,0.028,0.6,_material("#e84a4a") if remaining % 1000 == 0 else pale,-1.0,8)
		var label := Label3D.new()
		label.text = str(remaining)
		label.position = at+Vector3.UP*0.78
		label.font_size = 40
		label.pixel_size = 0.009
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = Color("ffffff")
		label.outline_modulate = Color("c0392b")
		label.outline_size = 10
		_environment_root.add_child(label)

func _course_marker(meters: float, text_value: String, pale: Material, dark: Material) -> void:
	var inside: Vector3 = geometry.point(meters,0.0)
	var outside: Vector3 = geometry.point(meters,geometry.track_width)
	_beam(inside+Vector3.UP*0.068,outside+Vector3.UP*0.068,0.03,pale)
	for at in [inside+(inside-outside).normalized()*0.2,outside+(outside-inside).normalized()*0.2]:
		_cylinder(at+Vector3.UP*0.55,0.035,1.1,pale,-1.0,10)
		var disc := _cylinder(at+Vector3.UP*1.15,0.17,0.03,_material("#e8463f") if text_value=="GOAL" else dark,-1.0,20)
		disc.look_at(disc.position+(outside-inside).normalized(),Vector3.UP)
		disc.rotate_object_local(Vector3.RIGHT,PI*0.5)
	var label := Label3D.new()
	label.text = text_value
	label.position = outside+Vector3.UP*1.55
	label.font_size = 46
	label.pixel_size = 0.012
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color("ffffff")
	label.outline_modulate = Color("c0392b") if text_value=="GOAL" else Color("2b3f63")
	label.outline_size = 12
	_environment_root.add_child(label)

func _build_infield() -> void:
	var pale := _material("#e9e2cf")
	var water := _material("#4aa8d8", 0.2)
	# Checkerboard-mown lawn, walking paths and a pond in the centre of the oval.
	for stripe in range(13):
		_box(Vector3(-43.0 + float(stripe) * 7.0, 0.10, 0.0), Vector3(7.0, 0.025, 34.0), _material("#6fb84d" if stripe % 2 == 0 else "#7cc457"))
	_box(Vector3(-8.0, 0.125, -4.0), Vector3(75.0, 0.035, 1.1), pale)
	_box(Vector3(-30.0, 0.13, 0.0), Vector3(1.1, 0.035, 38.0), pale)
	var pond := _cylinder(Vector3(35.0, 0.125, 4.0), 8.0, 0.035, water, -1.0, 36)
	pond.scale.z = 1.55
	var pond_bank := _cylinder(Vector3(35.0, 0.105, 4.0), 8.65, 0.035, _material("#d8cfae"), -1.0, 36)
	pond_bank.scale.z = 1.53
	for index in range(5):
		var stone := _sphere(Vector3(28.0 + float(index) * 3.0, 0.28, 14.1 + sin(float(index)) * 0.8), Vector3(1.4, 0.8, 1.0), _material("#c9c6bd"))
		stone.rotation.y = float(index) * 1.2
	_box(Vector3(-11.0, 1.3, -11.0), Vector3(12.0, 2.6, 5.0), _material("#f4f1ea"))
	_box(Vector3(-11.0, 2.84, -11.0), Vector3(13.5, 0.4, 6.6), _material("#2f6fb5"))
	for index in range(4):
		_box(Vector3(-15.5 + float(index) * 3.0, 1.43, -8.45), Vector3(1.8, 1.3, 0.08), _material("#8fc8ef", 0.2))
	for at in [Vector3(-9.0, 0.0, 8.0), Vector3(2.0, 0.0, 9.0)]:
		_cylinder(at + Vector3.UP * 1.8, 0.07, 3.6, _material("#f4f6f8"))
		_cylinder(at + Vector3.UP * 3.55, 2.8, 0.9, _material("#ff8fa3"), 0.0, 8)
		_cylinder(at + Vector3.UP * 0.78, 1.1, 0.15, _material("#c89b6d"), -1.0, 12)
	for index in range(9):
		_tree(Vector3(-57.0 + float(index % 3) * 5.0, 0.0, -11.0 + float(index / 3) * 9.0), 0.72 + _rng.randf() * 0.32)
	for x_value in [-20.0, -2.0, 16.0]:
		_box(Vector3(x_value, 0.30, 18.0), Vector3(7.0, 0.6, 1.5), _material("#f4efe2"))
		for flower in range(7):
			_sphere(Vector3(x_value - 2.7 + float(flower) * 0.9, 0.80, 18.0), Vector3(1.0, 0.9, 1.0), _material(["#ff7a9a", "#ffd45c", "#ffffff"][flower % 3]))

func _build_stadium() -> void:
	var concrete := _material("#d3dae3")
	var steel := _material("#c9d2dc", 0.4)
	var navy := _material("#26406e")
	var accent := _material("#3fa7e0")
	var glass := _material("#8fc8ef", 0.2)
	var crowd: ShaderMaterial = _shader("crowd", CROWD_SHADER)
	# Main grandstand: three raked crowd tiers, glazed suites and a cantilever roof.
	for tier in range(9):
		var depth: float = -46.5 - float(tier) * 1.25
		_box(Vector3(0.0, 0.45 + float(tier) * 0.78, depth), Vector3(118.0, 0.9 + float(tier) * 1.56, 1.3), crowd)
	_box(Vector3(0.0, 7.9, -57.8), Vector3(118.0, 2.2, 1.2), glass)
	_box(Vector3(0.0, 9.15, -57.6), Vector3(119.0, 0.3, 1.8), concrete)
	for tier in range(5):
		var depth: float = -59.0 - float(tier) * 1.2
		_box(Vector3(0.0, 9.6 + float(tier) * 0.7, depth), Vector3(112.0, 0.8 + float(tier) * 1.4, 1.2), crowd)
	_box(Vector3(0.0, 6.6, -63.5), Vector3(120.0, 13.2, 3.0), _material("#aebfd3"))
	_box(Vector3(0.0, 16.4, -56.0), Vector3(124.0, 0.45, 20.0), _material("#5b79a8"))
	_box(Vector3(0.0, 16.1, -45.9), Vector3(124.0, 1.0, 0.35), navy)
	_box(Vector3(0.0, 15.45, -45.85), Vector3(124.0, 0.25, 0.3), accent)
	for x_value in [-56.0, -37.0, -18.5, 0.0, 18.5, 37.0, 56.0]:
		_box(Vector3(x_value, 8.0, -64.5), Vector3(0.9, 16.0, 0.9), steel)
		_beam(Vector3(x_value, 16.0, -64.5), Vector3(x_value, 16.5, -47.0), 0.18, steel)
	# Front rail, banners and a low trackside apron.
	_box(Vector3(0.0, 0.55, -45.6), Vector3(118.0, 1.1, 0.3), concrete)
	for index in range(8):
		var x_value: float = -52.5 + float(index) * 15.0
		_box(Vector3(x_value, 0.62, -45.42), Vector3(13.0, 0.75, 0.08), navy if index % 2 == 0 else accent)
		if index % 2 == 1:
			continue
		var sponsor := Label3D.new()
		sponsor.text = "HORIZON CUP" if index % 4 == 0 else "TWINKLE PARK"
		sponsor.position = Vector3(x_value, 0.64, -45.36)
		sponsor.font_size = 56
		sponsor.pixel_size = 0.010
		sponsor.modulate = Color("ffffff")
		sponsor.outline_size = 0
		_environment_root.add_child(sponsor)
	# Opposite terraces stay low so they never hide the race from the camera.
	for tier in range(3):
		_box(Vector3(-17.0, 0.4 + float(tier) * 0.48, 48.0 + float(tier) * 1.8), Vector3(70.0, 0.8 + float(tier) * 0.96, 1.7), crowd)
	# Giant infield screen ("course vision") with a framed display.
	_box(Vector3(15.0, 5.0, -19.2), Vector3(16.0, 6.4, 0.6), navy)
	_box(Vector3(15.0, 5.1, -18.86), Vector3(15.0, 5.5, 0.08), _material("#163a7a"))
	_box(Vector3(15.0, 8.35, -19.2), Vector3(16.4, 0.35, 0.7), accent)
	for x_value in [9.0, 21.0]:
		_box(Vector3(x_value, 1.0, -19.2), Vector3(0.6, 2.0, 0.6), steel)
	var screen_label := Label3D.new()
	screen_label.text = "HORIZON CUP\n✦  G I  ✦\nTWINKLE PARK"
	screen_label.position = Vector3(15.0, 5.1, -18.78)
	screen_label.font_size = 96
	screen_label.pixel_size = 0.012
	screen_label.modulate = Color("fff3b0")
	screen_label.outline_modulate = Color("e84393")
	screen_label.outline_size = 10
	_environment_root.add_child(screen_label)
	for at in [Vector3(-66.0, 0.0, -60.0), Vector3(66.0, 0.0, -60.0), Vector3(-62.0, 0.0, 57.0), Vector3(63.0, 0.0, 54.0)]:
		_cylinder(at + Vector3.UP * 12.5, 0.3, 25.0, steel, 0.18, 8)
		_box(at + Vector3.UP * 25.0, Vector3(6.0, 1.8, 0.6), navy)
		for bulb in range(5):
			_box(at + Vector3(-2.0 + float(bulb), 25.0, 0.34), Vector3(0.7, 0.9, 0.08), _material("#fffbe6"))

func _tree(at: Vector3, size_value: float) -> void:
	_cylinder(at + Vector3.UP * 1.5 * size_value, 0.3 * size_value, 3.0 * size_value, _material("#8a6a4a"), 0.18 * size_value, 7)
	_sphere(at + Vector3.UP * 4.0 * size_value, Vector3(4.2, 4.6, 4.1) * size_value, _material("#3f9445"))
	_sphere(at + Vector3(0.9, 5.2, 0.4) * size_value, Vector3(3.0, 3.2, 3.0) * size_value, _material("#5cb456"))
	_sphere(at + Vector3(-0.8, 4.8, -0.6) * size_value, Vector3(2.6, 2.6, 2.6) * size_value, _material("#4ea64c"))

func _build_scenery() -> void:
	for index in range(42):
		var t: float = float(index) / 42.0
		var at: Vector3 = _oval_point(t, 53.0 + _rng.randf_range(-2.5, 4.0))
		if at.z < -44.0 and absf(at.x) < 66.0:
			continue
		_tree(at, _rng.randf_range(1.0, 1.7))
	var towers: Array[String] = ["#dfe8f2", "#c8d8ea", "#f2efe8", "#b9cde3"]
	for index in range(18):
		var x_value: float = -145.0 + float(index) * 17.0
		var height_value: float = _rng.randf_range(11.0, 29.0)
		var z_value: float = -105.0 - _rng.randf_range(0.0, 26.0)
		_box(Vector3(x_value, height_value * 0.5, z_value), Vector3(_rng.randf_range(8.0, 13.0), height_value, 9.0), _material(towers[index % towers.size()]))
		_box(Vector3(x_value, height_value + 0.2, z_value), Vector3(10.0, 0.4, 10.0), _material("#9fb3c8"))
	for index in range(12):
		var angle: float = float(index) * TAU / 12.0
		var hill := _sphere(Vector3(cos(angle) * 340.0, 2.0, sin(angle) * 320.0), Vector3(195.0, 76.0 + _rng.randf() * 24.0, 160.0), _material("#8fbf86" if index % 2 == 0 else "#9dc99a"))
		hill.rotation.y = _rng.randf() * TAU
	# Festival flags in bright primary colours.
	var flags: Array[String] = ["#e84a5f", "#ffd45c", "#3fa7e0", "#5cc98a"]
	for index in range(8):
		var at := Vector3(-48.0 + float(index) * 14.0, 0.0, -69.0)
		_cylinder(at + Vector3.UP * 9.0, 0.09, 18.0, _material("#f4f6f8"), -1.0, 6)
		_box(at + Vector3(1.2, 16.6, 0.0), Vector3(2.5, 2.8, 0.06), _material(flags[index % flags.size()]))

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
	# TV-style broadcast shot of a shared field: track the selected runner's
	# group rather than shrinking every runner to fit the whole strung-out field.
	var group_center: float = NAN
	if _camera_mode == 0 and _last_states.size() > 2:
		for state_value in _last_states:
			if int(state_value.get("id", 0)) == _focus_id and str(state_value.get("simulation_mode", "")) == "field":
				group_center = float(state_value.get("distance", 0.0))
	for state_value in _last_states:
		var state: Dictionary = state_value
		if _camera_mode == 1 and int(state.get("id", 0)) != _focus_id:
			continue
		if not is_nan(group_center) and absf(float(state.get("distance", 0.0)) - group_center) > BROADCAST_GROUP_METERS:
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
