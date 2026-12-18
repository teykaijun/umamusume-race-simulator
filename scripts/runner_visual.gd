extends Node3D
## Original procedural anime-style runner. Every shape is generated here; no
## Umamusume (Cygames) models, textures or character designs are used.
##
## Look: smooth swept/ellipsoid geometry with per-vertex colours, a two-band
## cel shader with tinted (never grey) shadows, rim light, a hair "angel ring"
## and a distance-limited inverted-hull outline. Faces are drawn by a decal
## shader (large gradient irises, lash line, highlights, brows, mouth, blush).
##
## Pose depends only on replay time/distance, never render delta, and does not
## modify the race state or simulation results.

const THIGH_LENGTH: float = 0.46
const SHIN_LENGTH: float = 0.46
const HIP_HEIGHT: float = 0.96
const ANKLE_HEIGHT: float = 0.105

# Shading kinds are stored in vertex alpha and decoded by the toon shader.
const KIND_CLOTH: float = 1.0
const KIND_SKIN: float = 0.85
const KIND_FACE: float = 0.7
const KIND_HAIR: float = 0.55
const KIND_HAIR_PLAIN: float = 0.4
const KIND_METAL: float = 0.25
const KIND_DARK: float = 0.1

const HEAD_RADII := Vector3(0.128, 0.14, 0.135)
const CHIN_CENTER := Vector3(0.0, -0.07, -0.035)
const CHIN_RADII := Vector3(0.086, 0.076, 0.086)
const EYE_COLORS: Array[String] = ["#3d7be0", "#c2453f", "#2e9d76", "#a35ad6", "#d08a2a", "#3aa7c8", "#d2577f", "#6d8f2f"]
const SKIN_TONES: Array[String] = ["#f9d2bc", "#f6c9b0", "#f3c2a6", "#fad9c8"]

const TOON_SHADER := """
shader_type spatial;
render_mode cull_back, depth_draw_opaque;
uniform vec3 cloth_shade : source_color = vec3(0.70, 0.68, 0.88);
uniform vec3 skin_shade : source_color = vec3(0.98, 0.74, 0.72);
uniform vec3 hair_shade : source_color = vec3(0.62, 0.60, 0.84);
uniform float band = 0.02;
uniform float rim_strength = 0.32;
uniform float ring_height = 0.085;
varying float v_kind;
varying vec3 v_local;
// Vertex colours arrive already passed through _linear() on the CPU, which
// Compatibility shows as intended. Forward+ and Mobile light in linear space,
// so they apply the curve once more; that keeps all three renderers alike.
vec3 to_linear(vec3 c) { return mix(pow((c + vec3(0.055)) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045))); }
void vertex() {
	v_kind = COLOR.a;
	if (!OUTPUT_IS_SRGB) { COLOR.rgb = to_linear(COLOR.rgb); }
	v_local = VERTEX;
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - facing, 4.0) * rim_strength;
	vec3 glow = mix(COLOR.rgb, vec3(1.0, 0.98, 0.94), 0.55) * rim;
	if (v_kind > 0.5 && v_kind < 0.62) {
		// Angel-ring highlight: a head-height band, strongest toward the camera.
		float ring = smoothstep(0.03, 0.0, abs(v_local.y - ring_height)) * pow(facing, 1.6);
		glow += mix(COLOR.rgb, vec3(1.0), 0.65) * ring * 0.42;
	}
	EMISSION = glow;
}
void light() {
	float ndl = dot(NORMAL, LIGHT);
	float shadow = smoothstep(0.2, 0.62, ATTENUATION);
	vec3 shade = cloth_shade;
	float soft = band;
	if (v_kind > 0.78 && v_kind < 0.92) { shade = skin_shade; }
	else if (v_kind > 0.62 && v_kind < 0.78) { shade = mix(skin_shade, vec3(1.0), 0.35); soft = -0.32; }
	else if (v_kind > 0.3 && v_kind < 0.62) { shade = hair_shade; }
	// Linear lighting shows the full shade tint; soften it to match the cel look.
	if (!OUTPUT_IS_SRGB) { shade = mix(shade, vec3(1.0), 0.38); }
	float lit = smoothstep(soft - 0.035, soft + 0.035, ndl) * shadow;
	DIFFUSE_LIGHT += mix(shade, vec3(1.0), lit) * LIGHT_COLOR / PI;
	if (v_kind < 0.3) {
		vec3 h = normalize(LIGHT + VIEW);
		SPECULAR_LIGHT += step(0.93, dot(NORMAL, h)) * lit * LIGHT_COLOR / PI * (v_kind > 0.18 ? 0.9 : 0.25);
	}
}
"""

const OUTLINE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;
uniform float width = 0.0085;
uniform float max_pixels = 2.3;
vec3 to_linear(vec3 c) { return mix(pow((c + vec3(0.055)) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045))); }
void vertex() {
	if (!OUTPUT_IS_SRGB) { COLOR.rgb = to_linear(COLOR.rgb); }
	vec4 view_position = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec3 view_normal = (MODELVIEW_MATRIX * vec4(NORMAL * width, 0.0)).xyz;
	vec4 clip = PROJECTION_MATRIX * view_position;
	vec2 direction = (PROJECTION_MATRIX * vec4(view_normal, 0.0)).xy;
	float pixels = length(direction) / max(clip.w, 0.001) * VIEWPORT_SIZE.y * 0.5;
	float allowed = max_pixels * VIEWPORT_SIZE.y / 900.0;
	clip.xy += direction * min(1.0, allowed / max(pixels, 0.0001));
	POSITION = clip;
}
void fragment() {
	vec3 line = COLOR.rgb * vec3(0.34, 0.30, 0.36);
	if (COLOR.a > 0.62 && COLOR.a < 0.92) { line = COLOR.rgb * vec3(0.55, 0.34, 0.30); }
	ALBEDO = line;
}
"""

# UV2.x: 0 eye, 0.25 brow, 0.5 mouth, 0.75 blush. UV2.y: -1 left, 1 right.
const FACE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;
varying vec2 v_feature;
void vertex() { v_feature = UV2; }
vec3 to_linear(vec3 c) { return mix(pow((c + vec3(0.055)) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045))); }
float ellipse(vec2 p, vec2 c, vec2 r) { vec2 d = (p - c) / r; return dot(d, d); }
void fragment() {
	vec2 uv = UV;
	float side = v_feature.y;
	vec3 color = vec3(1.0);
	float alpha = 0.0;
	if (v_feature.x < 0.12) {
		vec2 p = vec2(side > 0.0 ? uv.x : 1.0 - uv.x, uv.y);
		float shape = ellipse(p, vec2(0.5, 0.56), vec2(0.47, 0.42));
		float lid_curve = 0.16 + 0.42 * pow(abs(p.x - 0.42) * 1.9, 2.0);
		float lid = smoothstep(0.1, 0.0, abs(p.y - lid_curve) - 0.04 - p.x * 0.04) * step(0.05, p.x) * step(p.x, 0.98);
		float flick = step(ellipse(p, vec2(0.95, 0.5), vec2(0.07, 0.11)), 1.0);
		if (shape < 1.0 && p.y > lid_curve) {
			alpha = 1.0;
			color = vec3(0.98, 0.97, 1.0);
			float iris = ellipse(p, vec2(0.47, 0.6), vec2(0.31, 0.39));
			if (iris < 1.0) {
				vec3 dark = COLOR.rgb * 0.32;
				vec3 bright = min(COLOR.rgb * 1.45 + vec3(0.08), vec3(1.0));
				color = mix(dark, bright, smoothstep(0.25, 0.95, p.y));
				color = mix(color, dark * 0.7, smoothstep(0.62, 1.0, iris));
				if (ellipse(p, vec2(0.47, 0.6), vec2(0.13, 0.19)) < 1.0) { color = dark * 0.45; }
				if (ellipse(p, vec2(0.47, 0.86), vec2(0.2, 0.07)) < 1.0) { color = mix(color, bright * 1.1, 0.6); }
			}
			if (ellipse(p, vec2(0.36, 0.42), vec2(0.11, 0.12)) < 1.0) { color = vec3(1.0); }
			if (ellipse(p, vec2(0.6, 0.74), vec2(0.05, 0.05)) < 1.0) { color = vec3(1.0); }
		}
		if (lid > 0.5 || (flick > 0.5)) { alpha = 1.0; color = vec3(0.14, 0.09, 0.12); }
		if (abs(p.y - 0.97) < 0.025 && abs(p.x - 0.55) < 0.25) { alpha = 1.0; color = vec3(0.45, 0.28, 0.28); }
	} else if (v_feature.x < 0.37) {
		vec2 p = vec2(side > 0.0 ? uv.x : 1.0 - uv.x, uv.y);
		float arc = 0.62 - 0.36 * (1.0 - pow(abs(p.x - 0.45) * 2.0, 2.0));
		if (abs(p.y - arc) < 0.17 * (1.0 - p.x * 0.6)) { alpha = 1.0; color = COLOR.rgb; }
	} else if (v_feature.x < 0.62) {
		float mouth = abs(uv.y - (0.6 - 0.3 * pow((uv.x - 0.5) * 2.0, 2.0)));
		if (mouth < 0.1 && abs(uv.x - 0.5) < 0.42) { alpha = 1.0; color = vec3(0.55, 0.24, 0.27); }
	} else {
		float d = ellipse(uv, vec2(0.5), vec2(0.5));
		if (d < 1.0) {
			alpha = 0.55 * (1.0 - d);
			color = vec3(1.0, 0.55, 0.6);
			if (abs(fract(uv.x * 3.0) - 0.5) < 0.09 && abs(uv.y - 0.5) < 0.28) { alpha = 0.6; color = vec3(0.95, 0.45, 0.5); }
		}
	}
	if (alpha < 0.02) { discard; }
	ALBEDO = OUTPUT_IS_SRGB ? color : to_linear(color);
	ALPHA = alpha;
}
"""

const AURA_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.45, 0.8, 1.0, 1.0);
uniform float clock = 0.0;
uniform float strength = 0.0;
void fragment() {
	float height = UV.y;
	float streak = pow(abs(sin(UV.x * 37.7 + clock * 0.7) * sin(UV.x * 13.0 - clock * 1.3)), 3.0);
	float rise = fract(height * 2.0 + clock * 1.6);
	float fade = smoothstep(1.0, 0.25, height) * smoothstep(0.0, 0.08, 1.0 - height);
	float band = smoothstep(0.0, 0.25, rise) * smoothstep(1.0, 0.6, rise);
	ALBEDO = tint.rgb * (0.12 + streak * 1.5 + band * 0.35) * fade * strength;
}
"""

static var _shared: Dictionary = {}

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
var _aura: MeshInstance3D
var _aura_material: ShaderMaterial
var _name_label: Label3D
var _skill_label: Label3D
var _selected: bool = false
var _builders: Dictionary = {}
var _face_builders: Dictionary = {}
var _pattern: int = 0
var _jersey: Color
var _trim: Color
var _accent: Color


static func _shader_material(key: String, code: String) -> ShaderMaterial:
	if _shared.has(key) and is_instance_valid(_shared[key]):
		return _shared[key]
	var shader := Shader.new()
	shader.code = code
	var material := ShaderMaterial.new()
	material.shader = shader
	_shared[key] = material
	return material


static func body_material() -> ShaderMaterial:
	if _shared.has("body") and is_instance_valid(_shared["body"]):
		return _shared["body"]
	var material := _shader_material("body", TOON_SHADER)
	material.next_pass = _shader_material("outline", OUTLINE_SHADER)
	return material


func _fx_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return material


func _pivot(parent: Node3D, at: Vector3, node_name: String) -> Node3D:
	var node := Node3D.new()
	node.name = node_name
	node.position = at
	parent.add_child(node)
	return node


func _builder(pivot: Node3D) -> SurfaceTool:
	var key: int = pivot.get_instance_id()
	if not _builders.has(key):
		var builder := SurfaceTool.new()
		builder.begin(Mesh.PRIMITIVE_TRIANGLES)
		_builders[key] = [pivot, builder]
	return _builders[key][1]


func _face_builder(pivot: Node3D) -> SurfaceTool:
	var key: int = pivot.get_instance_id()
	if not _face_builders.has(key):
		var builder := SurfaceTool.new()
		builder.begin(Mesh.PRIMITIVE_TRIANGLES)
		_face_builders[key] = [pivot, builder]
	return _face_builders[key][1]


static func _linear(color: Color, kind: float) -> Color:
	var value: Color = color.srgb_to_linear()
	value.a = kind
	return value


func _tri(builder: SurfaceTool, points: Array, normals: Array, color: Color) -> void:
	# Orient every triangle so its winding agrees with the supplied normals.
	var a: Vector3 = points[0]
	var b: Vector3 = points[1]
	var c: Vector3 = points[2]
	var order: Array = [0, 1, 2]
	if (b - a).cross(c - a).dot(normals[0] + normals[1] + normals[2]) > 0.0:
		order = [0, 2, 1]
	for index in order:
		builder.set_color(color)
		builder.set_uv(Vector2.ZERO)
		builder.set_normal(normals[index])
		builder.add_vertex(points[index])


func _sweep(pivot: Node3D, points: PackedVector3Array, radii: PackedFloat32Array, color: Variant, kind: float, flatten: float = 1.0, up_hint: Vector3 = Vector3.FORWARD, segments: int = 12, double_sided: bool = false, wave: float = 0.0) -> void:
	# A tapered tube along a polyline. `color` is a Color or a Callable(pos)->Color
	# evaluated per quad so patterns have crisp edges. `wave` adds pleats.
	var builder: SurfaceTool = _builder(pivot)
	var count: int = points.size()
	var rings: Array = []
	var ring_normals: Array = []
	for index in range(count):
		var tangent: Vector3 = (points[mini(index + 1, count - 1)] - points[maxi(index - 1, 0)]).normalized()
		var normal: Vector3 = (up_hint - tangent * up_hint.dot(tangent))
		if normal.length_squared() < 0.0001:
			normal = Vector3.UP - tangent * tangent.y
		normal = normal.normalized()
		var binormal: Vector3 = tangent.cross(normal).normalized()
		var ring: Array = []
		var ring_normal: Array = []
		for segment in range(segments):
			var angle: float = TAU * float(segment) / float(segments)
			var pleat: float = 1.0 + wave * absf(sin(angle * 6.0))
			var offset: Vector3 = (cos(angle) * normal * flatten + sin(angle) * binormal) * radii[index] * pleat
			ring.append(points[index] + offset)
			ring_normal.append((cos(angle) * normal / maxf(flatten, 0.05) + sin(angle) * binormal).normalized())
		rings.append(ring)
		ring_normals.append(ring_normal)
	for index in range(count - 1):
		for segment in range(segments):
			var next: int = (segment + 1) % segments
			var quad: Array = [rings[index][segment], rings[index][next], rings[index + 1][segment], rings[index + 1][next]]
			var normals: Array = [ring_normals[index][segment], ring_normals[index][next], ring_normals[index + 1][segment], ring_normals[index + 1][next]]
			var centre: Vector3 = (quad[0] + quad[1] + quad[2] + quad[3]) * 0.25
			var quad_color: Color = _linear(color.call(centre) if color is Callable else color, kind)
			_tri(builder, [quad[0], quad[2], quad[1]], [normals[0], normals[2], normals[1]], quad_color)
			_tri(builder, [quad[1], quad[2], quad[3]], [normals[1], normals[2], normals[3]], quad_color)
			if double_sided:
				var inside: Color = quad_color.darkened(0.25)
				inside.a = kind
				var inner: Array = []
				for vertex_index in range(4):
					inner.append(quad[vertex_index] - normals[vertex_index] * 0.004)
				var flipped: Array = [-normals[0], -normals[2], -normals[1]]
				_tri(builder, [inner[0], inner[2], inner[1]], flipped, inside)
				_tri(builder, [inner[1], inner[2], inner[3]], [-normals[1], -normals[2], -normals[3]], inside)
	# Close blunt ends with a fan so outlines stay continuous.
	for end in [0, count - 1]:
		if radii[end] < 0.002 or double_sided:
			continue
		var direction: Vector3 = (points[end] - points[1 if end == 0 else count - 2]).normalized()
		var tip: Vector3 = points[end] + direction * radii[end] * 0.55
		var end_color: Color = _linear(color.call(points[end]) if color is Callable else color, kind)
		for segment in range(segments):
			var next: int = (segment + 1) % segments
			_tri(builder, [rings[end][segment], rings[end][next], tip], [ring_normals[end][segment].lerp(direction, 0.5).normalized(), ring_normals[end][next].lerp(direction, 0.5).normalized(), direction], end_color)


func _ellipsoid(pivot: Node3D, center: Vector3, radii: Vector3, color: Variant, kind: float, segments: int = 14, rings: int = 9, cut: Callable = Callable()) -> void:
	var builder: SurfaceTool = _builder(pivot)
	var grid: Array = []
	var normals: Array = []
	for ring in range(rings + 1):
		var theta: float = PI * float(ring) / float(rings)
		var row: Array = []
		var normal_row: Array = []
		for segment in range(segments + 1):
			var phi: float = TAU * float(segment) / float(segments)
			var unit := Vector3(sin(theta) * cos(phi), cos(theta), sin(theta) * sin(phi))
			row.append(center + unit * radii)
			normal_row.append(Vector3(unit.x / radii.x, unit.y / radii.y, unit.z / radii.z).normalized())
		grid.append(row)
		normals.append(normal_row)
	for ring in range(rings):
		for segment in range(segments):
			var quad: Array = [grid[ring][segment], grid[ring][segment + 1], grid[ring + 1][segment], grid[ring + 1][segment + 1]]
			var centre: Vector3 = (quad[0] + quad[1] + quad[2] + quad[3]) * 0.25
			if cut.is_valid() and bool(cut.call(centre)):
				continue
			var quad_normals: Array = [normals[ring][segment], normals[ring][segment + 1], normals[ring + 1][segment], normals[ring + 1][segment + 1]]
			var quad_color: Color = _linear(color.call(centre) if color is Callable else color, kind)
			if quad[0].distance_squared_to(quad[1]) > 0.0000001:
				_tri(builder, [quad[0], quad[2], quad[1]], [quad_normals[0], quad_normals[2], quad_normals[1]], quad_color)
			if quad[2].distance_squared_to(quad[3]) > 0.0000001:
				_tri(builder, [quad[1], quad[2], quad[3]], [quad_normals[1], quad_normals[2], quad_normals[3]], quad_color)


static func _face_z(x: float, y: float) -> float:
	# Front (−Z) surface of the head ∪ chin volume at face coordinates x, y.
	var best: float = 0.0
	var head: float = 1.0 - pow(x / HEAD_RADII.x, 2.0) - pow(y / HEAD_RADII.y, 2.0)
	if head > 0.0:
		best = minf(best, -HEAD_RADII.z * sqrt(head))
	var chin: float = 1.0 - pow(x / CHIN_RADII.x, 2.0) - pow((y - CHIN_CENTER.y) / CHIN_RADII.y, 2.0)
	if chin > 0.0:
		best = minf(best, CHIN_CENTER.z - CHIN_RADII.z * sqrt(chin))
	return best


func _decal(pivot: Node3D, origin: Vector3, center: Vector2, size: Vector2, feature: float, side: float, color: Color) -> void:
	# A small grid projected onto the face so features hug its curvature.
	var builder: SurfaceTool = _face_builder(pivot)
	const STEPS: int = 4
	var grid: Array = []
	for row in range(STEPS + 1):
		var line: Array = []
		for column in range(STEPS + 1):
			var uv := Vector2(float(column) / STEPS, float(row) / STEPS)
			var x: float = center.x + (uv.x - 0.5) * size.x
			var y: float = center.y + (0.5 - uv.y) * size.y
			line.append([Vector3(x, y, _face_z(x, y) - 0.0035) - origin, uv])
		grid.append(line)
	for row in range(STEPS):
		for column in range(STEPS):
			var corners: Array = [grid[row][column], grid[row][column + 1], grid[row + 1][column], grid[row + 1][column + 1]]
			for index in [0, 1, 2, 1, 3, 2]:
				builder.set_color(color.srgb_to_linear())
				builder.set_uv(corners[index][1])
				builder.set_uv2(Vector2(feature, side))
				builder.set_normal(Vector3.BACK * -1.0)
				builder.add_vertex(corners[index][0])


func _hash(salt: int) -> int:
	return absi(hash(str(runner_id * 7919 + salt)))


func _jersey_color(at: Vector3) -> Color:
	# Original racing-silk inspired patterns (hoops, sash, chevron, braces, panels).
	var collar: bool = at.y > 0.175
	if collar:
		return _trim
	match _pattern:
		0:
			if absf(fposmod(at.y + 0.2, 0.11) - 0.055) < 0.02:
				return _trim
		1:
			if absf(at.x * 0.95 + at.y - 0.02) < 0.036:
				return _trim
		2:
			if absf(at.y + 0.02 - absf(at.x) * 0.9) < 0.026 or absf(at.y - 0.08 - absf(at.x) * 0.9) < 0.026:
				return _trim
		3:
			if absf(absf(at.x) - 0.06) < 0.018 and at.y > -0.2:
				return _accent
		_:
			if absf(at.x) > 0.095:
				return _trim
	if at.y < -0.2:
		return _accent
	return _jersey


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
	_builders.clear()
	_face_builders.clear()
	runner_id = int(data.get("id", 0))
	_phase = float(runner_id) * 1.618
	var color := Color(str(data.get("color", "#ee7b96")))
	var hair_color := Color(str(data.get("hair", "#765044")))
	# Bright, saturated anime palette; very dark source hair keeps a blue cast.
	if hair_color.get_luminance() < 0.12:
		hair_color = hair_color.lerp(Color("2b2d48"), 0.55)
	hair_color = Color.from_hsv(hair_color.h, minf(hair_color.s * 1.12, 1.0), maxf(hair_color.v, 0.24))
	_jersey = color
	_trim = Color("fbfaf4")
	_accent = Color.from_hsv(fposmod(color.h + 0.5, 1.0), 0.55, 0.42) if color.get_luminance() > 0.55 else color.darkened(0.45)
	_pattern = _hash(3) % 5
	var style: int = int(data.get("hair_style", _hash(11) % 5))
	var eye_color := Color(EYE_COLORS[_hash(5) % EYE_COLORS.size()])
	var skin := Color(SKIN_TONES[_hash(7) % SKIN_TONES.size()])
	var hair_light: Color = hair_color.lightened(0.16)
	var navy := Color("2c3763")
	var sock_band: Color = color
	var blaze: bool = _hash(13) % 3 == 0
	var ear_cover_side: float = -1.0 if _hash(17) % 2 == 0 else 1.0

	_body = _pivot(self, Vector3(0.0, HIP_HEIGHT, 0.0), "MotionRoot")
	_hips = _pivot(_body, Vector3.ZERO, "Hips")
	_chest = _pivot(_body, Vector3(0.0, 0.30, 0.0), "Shoulders")

	# Torso: slim waist, gentle chest, narrow shoulders; jersey pattern per runner.
	var jersey: Callable = _jersey_color
	_sweep(_chest, PackedVector3Array([Vector3(0, -0.29, 0.005), Vector3(0, -0.2, 0.0), Vector3(0, -0.1, -0.004), Vector3(0, 0.0, -0.006), Vector3(0, 0.1, 0.0), Vector3(0, 0.17, 0.004), Vector3(0, 0.215, 0.006)]),
		PackedFloat32Array([0.118, 0.105, 0.104, 0.121, 0.13, 0.122, 0.078]), jersey, KIND_CLOTH, 0.68, Vector3.FORWARD, 14)
	_ellipsoid(_chest, Vector3(0.0, 0.035, -0.045), Vector3(0.105, 0.07, 0.065), jersey, KIND_CLOTH, 12, 7)
	# Sailor-style collar and a ribbon tie in the accent colour.
	_sweep(_chest, PackedVector3Array([Vector3(0, 0.185, 0.008), Vector3(0, 0.24, 0.004)]), PackedFloat32Array([0.085, 0.052]), _trim, KIND_CLOTH, 0.82, Vector3.FORWARD, 12)
	for side in [-1.0, 1.0]:
		_ellipsoid(_chest, Vector3(side * 0.03, 0.165, -0.092), Vector3(0.032, 0.02, 0.012), _accent, KIND_CLOTH, 8, 5)
	_ellipsoid(_chest, Vector3(0.0, 0.14, -0.098), Vector3(0.018, 0.045, 0.01), _accent, KIND_CLOTH, 6, 5)
	# Number cloth on the back, readable from the chase camera.
	_ellipsoid(_chest, Vector3(0.0, -0.02, 0.071), Vector3(0.078, 0.088, 0.012), _trim, KIND_CLOTH, 10, 6)
	_sweep(_chest, PackedVector3Array([Vector3(0, 0.215, -0.004), Vector3(0, 0.34, -0.016)]), PackedFloat32Array([0.04, 0.036]), skin, KIND_SKIN, 0.95, Vector3.FORWARD, 10)

	# Hips: dark spats and a pleated skirt with an accent hem.
	_ellipsoid(_hips, Vector3(0.0, -0.035, 0.0), Vector3(0.13, 0.095, 0.098), navy, KIND_CLOTH, 12, 7)
	var skirt_color: Callable = func(at: Vector3) -> Color: return _accent if at.y < -0.12 else _trim
	_sweep(_hips, PackedVector3Array([Vector3(0, 0.03, 0.0), Vector3(0, -0.06, 0.0), Vector3(0, -0.15, 0.004)]), PackedFloat32Array([0.122, 0.165, 0.205]), skirt_color, KIND_CLOTH, 0.86, Vector3.FORWARD, 24, true, 0.07)

	# Head and face.
	_head = _pivot(_chest, Vector3(0.0, 0.43, -0.018), "Head")
	_ellipsoid(_head, Vector3.ZERO, HEAD_RADII, skin, KIND_FACE, 18, 12)
	_ellipsoid(_head, CHIN_CENTER, CHIN_RADII, skin, KIND_FACE, 14, 9)
	for side in [-1.0, 1.0]:
		var eye_center := Vector2(side * 0.047, -0.03)
		var eye_origin := Vector3(eye_center.x, eye_center.y, _face_z(eye_center.x, eye_center.y))
		var eye := _pivot(_head, eye_origin, "EyeLeft" if side < 0.0 else "EyeRight")
		_decal(eye, eye_origin, eye_center, Vector2(0.064, 0.074), 0.0, side, eye_color)
		_eyes.append(eye)
		_decal(_head, Vector3.ZERO, Vector2(side * 0.05, 0.027), Vector2(0.05, 0.018), 0.25, side, hair_color.darkened(0.3))
		_decal(_head, Vector3.ZERO, Vector2(side * 0.072, -0.072), Vector2(0.042, 0.02), 0.75, side, Color.WHITE)
	_decal(_head, Vector3.ZERO, Vector2(0.0, -0.1), Vector2(0.03, 0.012), 0.5, 1.0, Color.WHITE)

	# Hair cap with a face opening, bangs that follow the forehead and side locks.
	var cap_cut: Callable = func(at: Vector3) -> bool: return at.z < -0.03 and at.y < 0.072
	_ellipsoid(_head, Vector3(0.0, 0.014, 0.01), Vector3(0.142, 0.156, 0.15), hair_color, KIND_HAIR, 18, 12, cap_cut)
	var bang_count: int = 7
	for index in range(bang_count):
		var t: float = float(index) / float(bang_count - 1) * 2.0 - 1.0
		var x: float = t * 0.1
		var tip_y: float = 0.005 + absf(t) * 0.03 + (0.012 if index % 2 == 1 else 0.0)
		var root := Vector3(x * 0.8, 0.13, _face_z(x * 0.8, 0.09) - 0.02)
		var middle := Vector3(x, 0.07, _face_z(x, 0.07) - 0.016)
		var tip := Vector3(x * 1.08, tip_y, _face_z(x * 1.08, tip_y) - 0.01)
		var lock_color: Color = Color("f6f4ee") if blaze and index == bang_count / 2 else (hair_light if index % 2 == 0 else hair_color)
		_sweep(_head, PackedVector3Array([root, middle, tip]), PackedFloat32Array([0.032, 0.026, 0.0]), lock_color, KIND_HAIR_PLAIN, 0.4, Vector3.FORWARD, 8)
	for side in [-1.0, 1.0]:
		_sweep(_head, PackedVector3Array([Vector3(side * 0.112, 0.08, -0.05), Vector3(side * 0.13, -0.04, -0.07), Vector3(side * 0.122, -0.15, -0.065), Vector3(side * 0.105, -0.22, -0.05)]),
			PackedFloat32Array([0.034, 0.03, 0.022, 0.0]), hair_color, KIND_HAIR_PLAIN, 0.45, Vector3(side, 0.0, 0.0), 8)

	# Horse ears on top of the head; one may wear an original ear cover.
	for side in [-1.0, 1.0]:
		var ear := _pivot(_head, Vector3(side * 0.082, 0.118, 0.012), "EarLeft" if side < 0.0 else "EarRight")
		var ear_points := PackedVector3Array([Vector3(0, -0.01, 0), Vector3(side * 0.012, 0.05, 0.004), Vector3(side * 0.022, 0.11, 0.008), Vector3(side * 0.03, 0.155, 0.01)])
		if side == ear_cover_side:
			_sweep(ear, ear_points, PackedFloat32Array([0.05, 0.054, 0.038, 0.0]), func(at: Vector3) -> Color: return _trim if at.y < 0.025 else color, KIND_CLOTH, 0.62, Vector3.FORWARD, 10)
			_ellipsoid(ear, Vector3(side * 0.01, 0.03, -0.04), Vector3(0.022, 0.022, 0.012), _accent, KIND_CLOTH, 8, 5)
		else:
			_sweep(ear, ear_points, PackedFloat32Array([0.043, 0.047, 0.032, 0.0]), hair_color, KIND_HAIR_PLAIN, 0.5, Vector3.FORWARD, 10)
			_sweep(ear, PackedVector3Array([Vector3(0, 0.005, -0.012), Vector3(side * 0.012, 0.05, -0.016), Vector3(side * 0.02, 0.1, -0.012), Vector3(side * 0.026, 0.135, -0.008)]),
				PackedFloat32Array([0.026, 0.03, 0.02, 0.0]), Color("ffd3da"), KIND_SKIN, 0.35, Vector3.FORWARD, 8)
		_ears.append(ear)

	# Hairstyle variants: high ponytail, twin tails, bob, long straight, side braid.
	var pony_at: Vector3 = [Vector3(0.0, 0.1, 0.13), Vector3(0.0, 0.07, 0.11), Vector3(0.0, -0.06, 0.12), Vector3(0.0, -0.02, 0.13), Vector3(0.1, 0.02, 0.1)][style]
	_ponytail = _pivot(_head, pony_at, "Ponytail")
	var tip_at := Vector3(0.0, -0.2, 0.07)
	if style == 2:
		tip_at = Vector3(0.0, -0.06, 0.02)
	_hair_tip = _pivot(_ponytail, tip_at, "HairTip")
	match style:
		0:
			_ellipsoid(_ponytail, Vector3(0.0, 0.0, 0.0), Vector3(0.04, 0.035, 0.035), color, KIND_CLOTH, 8, 5)
			_sweep(_ponytail, PackedVector3Array([Vector3(0, 0, 0.01), Vector3(0, -0.07, 0.07), Vector3(0, -0.2, 0.07)]), PackedFloat32Array([0.05, 0.075, 0.07]), hair_color, KIND_HAIR_PLAIN, 0.6, Vector3.BACK, 10)
			_sweep(_hair_tip, PackedVector3Array([Vector3(0, 0.0, 0.0), Vector3(0, -0.14, 0.01), Vector3(0, -0.3, -0.01)]), PackedFloat32Array([0.07, 0.06, 0.0]), hair_light, KIND_HAIR_PLAIN, 0.6, Vector3.BACK, 10)
		1:
			for side in [-1.0, 1.0]:
				_ellipsoid(_ponytail, Vector3(side * 0.12, 0.02, -0.04), Vector3(0.03, 0.03, 0.03), color, KIND_CLOTH, 8, 5)
				_sweep(_ponytail, PackedVector3Array([Vector3(side * 0.13, 0.02, -0.03), Vector3(side * 0.17, -0.08, 0.0), Vector3(side * 0.16, -0.2, 0.03)]), PackedFloat32Array([0.035, 0.055, 0.05]), hair_color, KIND_HAIR_PLAIN, 0.6, Vector3(side, 0, 0), 10)
				_sweep(_hair_tip, PackedVector3Array([Vector3(side * 0.16, 0.0, -0.04), Vector3(side * 0.15, -0.13, -0.03), Vector3(side * 0.12, -0.26, -0.04)]), PackedFloat32Array([0.05, 0.042, 0.0]), hair_light, KIND_HAIR_PLAIN, 0.6, Vector3(side, 0, 0), 10)
		2:
			_sweep(_ponytail, PackedVector3Array([Vector3(0, 0.08, -0.02), Vector3(0, -0.02, 0.01), Vector3(0, -0.08, 0.0)]), PackedFloat32Array([0.13, 0.125, 0.09]), hair_color, KIND_HAIR_PLAIN, 0.42, Vector3.BACK, 12)
			_sweep(_hair_tip, PackedVector3Array([Vector3(0, 0.0, -0.01), Vector3(0, -0.05, -0.01)]), PackedFloat32Array([0.08, 0.0]), hair_light, KIND_HAIR_PLAIN, 0.42, Vector3.BACK, 12)
		3:
			_sweep(_ponytail, PackedVector3Array([Vector3(0, 0.1, -0.03), Vector3(0, -0.05, 0.02), Vector3(0, -0.2, 0.04)]), PackedFloat32Array([0.12, 0.13, 0.12]), hair_color, KIND_HAIR_PLAIN, 0.34, Vector3.BACK, 12)
			_sweep(_hair_tip, PackedVector3Array([Vector3(0, 0.0, -0.03), Vector3(0, -0.12, -0.02), Vector3(0, -0.24, -0.04)]), PackedFloat32Array([0.12, 0.1, 0.0]), hair_light, KIND_HAIR_PLAIN, 0.34, Vector3.BACK, 12)
		_:
			_ellipsoid(_ponytail, Vector3.ZERO, Vector3(0.035, 0.035, 0.035), color, KIND_CLOTH, 8, 5)
			var braid: PackedVector3Array = []
			var braid_radii: PackedFloat32Array = []
			for link in range(5):
				_ellipsoid(_ponytail, Vector3(0.02, -0.04 * float(link) - 0.03, 0.02 + 0.01 * float(link)), Vector3(0.042, 0.032, 0.04), hair_color if link % 2 == 0 else hair_light, KIND_HAIR_PLAIN, 10, 6)
			for link in range(5):
				braid.append(Vector3(0.0, -0.045 * float(link), 0.0))
				braid_radii.append(0.04 - 0.008 * float(link) if link < 4 else 0.0)
			_sweep(_hair_tip, braid, braid_radii, hair_light, KIND_HAIR_PLAIN, 0.8, Vector3.BACK, 10)
	if style != 2 and style != 3:
		# Back hair that falls to the shoulder blades.
		_sweep(_head, PackedVector3Array([Vector3(0, 0.05, 0.08), Vector3(0, -0.1, 0.13), Vector3(0, -0.24, 0.13)]), PackedFloat32Array([0.13, 0.13, 0.0]), hair_color, KIND_HAIR_PLAIN, 0.4, Vector3.BACK, 12)
	elif style == 3:
		_sweep(_head, PackedVector3Array([Vector3(0, 0.05, 0.08), Vector3(0, -0.1, 0.13), Vector3(0, -0.17, 0.14)]), PackedFloat32Array([0.13, 0.135, 0.12]), hair_color, KIND_HAIR_PLAIN, 0.38, Vector3.BACK, 12)

	# Flowing horse tail from the lower back.
	_tail = _pivot(_hips, Vector3(0.0, 0.0, 0.1), "Tail")
	_sweep(_tail, PackedVector3Array([Vector3(0, 0.02, -0.02), Vector3(0, -0.02, 0.06), Vector3(0, -0.1, 0.14)]), PackedFloat32Array([0.035, 0.052, 0.06]), hair_color, KIND_HAIR_PLAIN, 1.0, Vector3.RIGHT, 10)
	_tail_tip = _pivot(_tail, Vector3(0.0, -0.1, 0.14), "TailTip")
	_sweep(_tail_tip, PackedVector3Array([Vector3(0, 0.0, 0.0), Vector3(0, -0.12, 0.05), Vector3(0, -0.27, 0.06), Vector3(0, -0.4, 0.03)]), PackedFloat32Array([0.06, 0.068, 0.052, 0.0]), hair_light, KIND_HAIR_PLAIN, 1.0, Vector3.RIGHT, 10)

	# Arms: short sleeves with trim, slim forearms, wristbands and fists.
	for side in [-1.0, 1.0]:
		var arm := _pivot(_chest, Vector3(side * 0.158, 0.165, 0.004), "ArmLeft" if side < 0.0 else "ArmRight")
		_ellipsoid(arm, Vector3(0.0, -0.01, 0.0), Vector3(0.062, 0.058, 0.06), color, KIND_CLOTH, 10, 6)
		_sweep(arm, PackedVector3Array([Vector3(0, -0.01, 0), Vector3(0, -0.11, 0), Vector3(0, -0.13, 0)]), PackedFloat32Array([0.06, 0.056, 0.057]), func(at: Vector3) -> Color: return _trim if at.y < -0.1 else color, KIND_CLOTH, 1.0, Vector3.FORWARD, 10)
		_sweep(arm, PackedVector3Array([Vector3(0, -0.11, 0), Vector3(0, -0.2, 0), Vector3(0, -0.28, 0)]), PackedFloat32Array([0.045, 0.041, 0.035]), skin, KIND_SKIN, 1.0, Vector3.FORWARD, 10)
		var forearm := _pivot(arm, Vector3(0.0, -0.28, 0.0), "Elbow")
		_sweep(forearm, PackedVector3Array([Vector3(0, 0.01, 0), Vector3(0, -0.1, -0.004), Vector3(0, -0.2, 0)]), PackedFloat32Array([0.036, 0.035, 0.028]), skin, KIND_SKIN, 1.0, Vector3.FORWARD, 10)
		_sweep(forearm, PackedVector3Array([Vector3(0, -0.17, 0), Vector3(0, -0.205, 0)]), PackedFloat32Array([0.035, 0.034]), color, KIND_CLOTH, 1.0, Vector3.FORWARD, 10)
		_ellipsoid(forearm, Vector3(0.0, -0.245, -0.006), Vector3(0.036, 0.045, 0.04), skin, KIND_SKIN, 10, 6)
		_arms.append(arm)
		_forearms.append(forearm)
		# Legs: spats into skin, white knee socks with a colour band, shoes.
		var leg := _pivot(_hips, Vector3(side * 0.082, -0.02, 0.0), "ThighLeft" if side < 0.0 else "ThighRight")
		_sweep(leg, PackedVector3Array([Vector3(0, 0.04, 0), Vector3(0, -0.12, -0.006), Vector3(0, -0.15, -0.006), Vector3(0, -0.3, -0.004), Vector3(0, -0.46, 0)]),
			PackedFloat32Array([0.088, 0.084, 0.078, 0.068, 0.05]), func(at: Vector3) -> Color: return navy if at.y > -0.135 else skin, KIND_SKIN, 1.0, Vector3.FORWARD, 12)
		var shin := _pivot(leg, Vector3(0.0, -THIGH_LENGTH, 0.0), "Knee")
		_sweep(shin, PackedVector3Array([Vector3(0, 0.02, 0), Vector3(0, -0.07, 0.006), Vector3(0, -0.15, 0.012), Vector3(0, -0.32, 0.004), Vector3(0, -0.46, 0)]),
			PackedFloat32Array([0.05, 0.055, 0.058, 0.042, 0.034]), func(at: Vector3) -> Color: return skin if at.y > -0.06 else (sock_band if at.y > -0.11 else _trim), KIND_SKIN, 1.0, Vector3.FORWARD, 12)
		var foot := _pivot(shin, Vector3(0.0, -SHIN_LENGTH, 0.0), "Ankle")
		_ellipsoid(foot, Vector3(0.0, -0.042, -0.05), Vector3(0.056, 0.058, 0.142), func(at: Vector3) -> Color: return color if absf(at.z + 0.02) < 0.03 and at.y > -0.06 else Color("f4f5f8"), KIND_CLOTH, 12, 7)
		_ellipsoid(foot, Vector3(0.0, -0.092, -0.05), Vector3(0.052, 0.013, 0.143), Color("3a3f52"), KIND_DARK, 12, 5)
		_ellipsoid(foot, Vector3(0.0, -0.094, -0.12), Vector3(0.042, 0.011, 0.06), Color("c9ced8"), KIND_METAL, 10, 5)
		_legs.append(leg)
		_shins.append(shin)
		_feet.append(foot)

	_commit_meshes()
	_build_effects(color, data)
	set_selected(_selected)
	animate_runner(0.0, 0.0, 1.0, "")


func _commit_meshes() -> void:
	var body: ShaderMaterial = body_material()
	for key in _builders:
		var entry: Array = _builders[key]
		var instance := MeshInstance3D.new()
		instance.mesh = (entry[1] as SurfaceTool).commit()
		instance.material_override = body
		(entry[0] as Node3D).add_child(instance)
	var face: ShaderMaterial = _shader_material("face", FACE_SHADER)
	for key in _face_builders:
		var entry: Array = _face_builders[key]
		var instance := MeshInstance3D.new()
		instance.mesh = (entry[1] as SurfaceTool).commit()
		instance.material_override = face
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(entry[0] as Node3D).add_child(instance)
	_builders.clear()
	_face_builders.clear()


func _build_effects(color: Color, data: Dictionary) -> void:
	var selection_mesh := TorusMesh.new()
	selection_mesh.inner_radius = 0.44
	selection_mesh.outer_radius = 0.49
	selection_mesh.rings = 32
	selection_mesh.ring_segments = 5
	_selection = MeshInstance3D.new()
	_selection.mesh = selection_mesh
	_selection.material_override = _fx_material(Color(0.82, 0.95, 0.55, 0.9))
	_selection.position = Vector3(0.0, 0.035, 0.0)
	_selection.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_selection)
	var skill_mesh := TorusMesh.new()
	skill_mesh.inner_radius = 0.55
	skill_mesh.outer_radius = 0.6
	skill_mesh.rings = 32
	skill_mesh.ring_segments = 5
	_skill_ring = MeshInstance3D.new()
	_skill_ring.mesh = skill_mesh
	_skill_ring.material_override = _fx_material(Color(1.0, 0.86, 0.4, 0.95))
	_skill_ring.position = Vector3(0.0, 0.055, 0.0)
	_skill_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_skill_ring.visible = false
	add_child(_skill_ring)
	# Rising light column for an active skill, glow-friendly additive colours.
	var aura_mesh := CylinderMesh.new()
	aura_mesh.top_radius = 0.42
	aura_mesh.bottom_radius = 0.58
	aura_mesh.height = 2.3
	aura_mesh.radial_segments = 20
	aura_mesh.rings = 1
	aura_mesh.cap_top = false
	aura_mesh.cap_bottom = false
	_aura_material = ShaderMaterial.new()
	_aura_material.shader = (_shader_material("aura", AURA_SHADER) as ShaderMaterial).shader
	_aura_material.set_shader_parameter("tint", Color(1.0, 0.82, 0.35).lerp(color.lightened(0.4), 0.25))
	_aura = MeshInstance3D.new()
	_aura.name = "SkillAura"
	_aura.mesh = aura_mesh
	_aura.material_override = _aura_material
	_aura.position = Vector3(0.0, 1.15, 0.0)
	_aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aura.visible = false
	add_child(_aura)
	_name_label = Label3D.new()
	_name_label.text = "%02d" % (runner_id + 1)
	_name_label.position = Vector3(0.0, 2.45, 0.0)
	_name_label.pixel_size = 0.008
	_name_label.modulate = Color.WHITE
	_name_label.outline_modulate = color.darkened(0.45)
	_name_label.outline_size = 14
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.no_depth_test = true
	_name_label.fixed_size = false
	add_child(_name_label)
	# Bib number on the back cloth (rotates with the torso, faces the chase cam).
	var bib := Label3D.new()
	bib.name = "BibNumber"
	bib.text = str(runner_id + 1)
	bib.font_size = 64
	bib.pixel_size = 0.0016
	bib.modulate = Color("1f2742")
	bib.outline_size = 0
	bib.position = Vector3(0.0, -0.02, 0.0845)
	bib.double_sided = false
	bib.shaded = false
	_chest.add_child(bib)
	_skill_label = Label3D.new()
	_skill_label.position = Vector3(0.0, 2.95, 0.0)
	_skill_label.font_size = 30
	_skill_label.pixel_size = 0.008
	_skill_label.modulate = Color("fff6cf")
	_skill_label.outline_modulate = Color("8a4b0f")
	_skill_label.outline_size = 12
	_skill_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_skill_label.visible = false
	add_child(_skill_label)


func set_selected(value: bool) -> void:
	_selected = value
	if is_instance_valid(_selection):
		_selection.visible = value
	if is_instance_valid(_name_label):
		_name_label.font_size = 44 if value else 34


func _foot_target(phase: float, effort: float, fatigue: float) -> Vector3:
	# x is ankle pitch; y/z are the sagittal target above the ground.
	# A planted stance and arcing heel recovery replace marching sines.
	var stance: float = lerpf(0.42, 0.34, effort)
	var reach: float = lerpf(0.30, 0.42, effort) * (1.0 - fatigue * 0.18)
	var trailing: float = lerpf(0.36, 0.48, effort) * (1.0 - fatigue * 0.16)
	if phase < stance:
		var contact: float = phase / stance
		var toe_off: float = smoothstep(0.72, 1.0, contact)
		return Vector3(lerpf(0.14,0.0,minf(contact * 5.0,1.0)) - toe_off * 0.40, ANKLE_HEIGHT + toe_off * 0.045, lerpf(-reach,trailing,contact))
	var swing: float = (phase - stance) / (1.0 - stance)
	var heel_lift: float = lerpf(0.56,0.74,effort) * (1.0 - fatigue * 0.22)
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
	# Two flight phases per stride: the body rises after each push-off.
	var bounce: float = (1.0 - cos(cycle * 2.0 - 0.6)) * lerpf(0.022, 0.032, effort) * running
	_body.position = Vector3(0.0,HIP_HEIGHT + bounce - fatigue * 0.035 * running,0.0)
	_body.rotation = Vector3.ZERO
	_hips.rotation = Vector3(0.0,sway * 0.09 * running,0.0)
	# Forward lean grows into the final spurt; fatigue folds the posture.
	var lean: float = lerpf(0.2,0.42,effort) * running + fatigue * 0.12 * running
	_chest.rotation = Vector3(-lean,-sway * 0.12 * running,-sway * 0.03 * running)
	# Eyes stay level on the course: the head counters most of the lean.
	_head.rotation = Vector3(_chest.rotation.x * -0.72 - fatigue * 0.1 * running + sin(cycle * 2.0) * 0.018 * running,sway * 0.05 * running,-_chest.rotation.z * 0.7)
	for index in range(2):
		var side: float = -1.0 if index == 0 else 1.0
		var leg_phase: float = fposmod(cycle / TAU + float(index) * 0.5,1.0)
		_pose_leg(index,leg_phase,running,effort,fatigue)
		# Arms oppose the forward thigh; a full pump in the spurt.
		var arm_swing: float = sin(cycle + float(index) * PI + 0.65)
		var pump: float = lerpf(0.52,0.9,effort) * (1.0 - fatigue * 0.3)
		_arms[index].rotation = Vector3(lerpf(-0.06,-0.08 - arm_swing * pump,running),side * 0.05 * running,side * (0.12 + fatigue * 0.05) - side * 0.05 * running)
		_forearms[index].rotation = Vector3(lerpf(0.16,1.45 + arm_swing * 0.22 - fatigue * 0.2,running),0.0,-side * 0.18 * running)
		# Ears pin back as effort rises and droop when tired.
		_ears[index].rotation = Vector3(sin(cycle * 2.0 - 0.5 + float(index) * 0.18) * 0.06 * running + effort * 0.32 * running - fatigue * 0.15,0.0,side * (0.18 + fatigue * 0.22) + sin(cycle - float(index)) * 0.03 * running)
		var blink_clock: float = fposmod(elapsed + float(runner_id) * 0.71,4.2)
		var blink: float = 1.0 - sin(clampf((blink_clock - 3.95) / 0.18,0.0,1.0) * PI) * 0.92 if blink_clock >= 3.95 and blink_clock <= 4.13 else 1.0
		_eyes[index].scale.y = blink * (1.0 - fatigue * 0.25)
	# Tail and hair stream back with speed and lag behind the stride.
	_tail.rotation = Vector3(-0.05 - running * lerpf(0.3,0.5,effort) + sin(cycle * 2.0 - 0.8) * 0.1 * running,sin(cycle - 0.7) * 0.16 * running,sin(cycle - 0.8) * 0.12 * running)
	_tail_tip.rotation = Vector3(running * 0.12 + sin(cycle * 2.0 - 1.4) * 0.2 * running,0.0,sin(cycle - 1.3) * 0.16 * running)
	_ponytail.rotation = Vector3(-running * lerpf(0.35,0.6,effort) + sin(cycle * 2.0 - 0.9) * 0.09 * running,sin(cycle - 1.0) * 0.1 * running,sin(cycle - 0.6) * 0.1 * running)
	_hair_tip.rotation = Vector3(-running * 0.3 + sin(cycle * 2.0 - 1.6) * 0.18 * running,0.0,sin(cycle - 1.0) * 0.14 * running)
	var skill_text: String = str(active_skill) if active_skill != null else ""
	var skill_active: bool = not skill_text.is_empty() and skill_text != "false" and skill_text != "0" and skill_text != "<null>"
	_skill_ring.visible = skill_active
	_aura.visible = skill_active
	var popup_text: String = str(motion.get("skill_popup",""))
	_skill_label.visible = (skill_active or not popup_text.is_empty()) and _selected
	var display_skill: String = popup_text if not popup_text.is_empty() else skill_text
	_skill_label.text = ("✦ " if not popup_text.is_empty() else "") + (display_skill.left(45) + "…" if display_skill.length() > 46 else display_skill)
	# Effects are driven by replay time, so a paused replay freezes them too.
	var pulse: float = fposmod(elapsed * 1.6, 1.0)
	_skill_ring.scale = Vector3.ONE * (0.85 + pulse * 0.5)
	_skill_ring.position.y = 0.055
	_aura_material.set_shader_parameter("clock", fposmod(elapsed, 600.0))
	_aura_material.set_shader_parameter("strength", 0.3 if skill_active else 0.0)
