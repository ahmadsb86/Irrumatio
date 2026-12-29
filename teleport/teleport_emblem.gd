class_name TeleportEmblem
extends MeshInstance3D

## The solid shape on top of a teleport marker: an X (cross), a + (ortho) or a
## square ring (zone), extruded, bevelled and with a thin dark rim, so it reads on
## any background. The shader turns it to the camera, upright as the camera sees
## it (an X never looks like a +), with a small sway that shows its thickness.
## mesh_of() and held_material() are the same shape standing still, for the hand
## and the icons. Purely visual, every peer.

const WORLD_RENDER_LAYER := 1
## From the middle to the end of an arm: the X may be longer, since its arms don't
## point straight at the floor above. ARM is half an arm's width (metres).
const ORTHO_REACH := 0.138
const CROSS_REACH := 0.16
const ARM := 0.034
## Half the outer and inner side of the zone's ring.
const RING_OUTER := 0.122
const RING_INNER := 0.07
const HALF_DEPTH := 0.028
const BEVEL := 0.011
const RIM := 0.009
## The shader moves the vertices, so the engine can't know the real bounds.
const CULL_MARGIN := 0.4
## A flat pole end can't reach into the notch, and must not touch the rim.
const NOTCH_GAP := 0.012
const EDGE_GAP := 0.002
const PART_BODY := Color(0.0, 0.0, 0.0)
const PART_RIM := Color(1.0, 0.0, 0.0)

## Close to the camera a piece dissolves, since players stand right in it.
## Shared by every part of a marker (`seen` 0 = gone, 1 = solid).
const FADE_CODE := """
const float GONE_AT = 0.3;
const float SOLID_AT = 0.4;
float seen_from(float gap) {
	return smoothstep(GONE_AT, SOLID_AT, gap);
}
bool dissolved(vec2 pixel, float seen) {
	return seen < 0.999 && seen <= fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}
"""

## SEE_THROUGH is defined in the copy that previews use.
const SHADER := """
render_mode unshaded, shadows_disabled, skip_vertex_transform, depth_draw_always;
uniform vec3 color : source_color = vec3(1.0);
uniform float turns = 1.0;
uniform float linked = 0.0;
uniform float strength = 1.0;
uniform float kick = 0.0;
const vec3 DARK = vec3(0.004, 0.009, 0.012);
const vec3 SUN = vec3(-0.38, 0.72, 0.58);
const float SWAY = 0.2;
// Further off than this (metres) it grows with the distance, so its shape still
// reads across the arena. Its depth and sway don't: the beams stay in front.
const float GROW_FROM = 4.0;
const float GROW_MOST = 2.2;
varying float rim;
varying float shade;
varying float out_from_core;
varying float seen;
void vertex() {
	rim = COLOR.r;
	out_from_core = length(VERTEX.xy);
	vec3 middle = MODEL_MATRIX[3].xyz;
	vec3 to_camera = CAMERA_POSITION_WORLD - middle;
	mat3 turn = mat3(1.0);
	mat3 facing = mat3(MODEL_MATRIX);
	seen = 1.0;
	if (turns > 0.5) {
		seen = seen_from(length(to_camera));
		float grown = clamp(length(to_camera) / GROW_FROM, 1.0, GROW_MOST);
		// The tip circles, so some of the side always shows.
		float phase = TIME * 1.1 + middle.x * 1.7 + middle.z * 2.3;
		float yaw = sin(phase) * SWAY / grown;
		float pitch = cos(phase) * SWAY * 0.7 / grown;
		mat3 yawed = mat3(vec3(cos(yaw), 0.0, -sin(yaw)), vec3(0.0, 1.0, 0.0), vec3(sin(yaw), 0.0, cos(yaw)));
		mat3 pitched = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, cos(pitch), sin(pitch)), vec3(0.0, -sin(pitch), cos(pitch)));
		turn = pitched * yawed;
		vec3 ahead = normalize(to_camera);
		vec3 right = normalize(cross(INV_VIEW_MATRIX[1].xyz, ahead));
		facing = mat3(right * grown, cross(ahead, right) * grown, ahead) * length(MODEL_MATRIX[0].xyz);
	}
	vec3 normal = turn * NORMAL;
	shade = max(dot(normal, normalize(SUN)), 0.0);
	VERTEX = (VIEW_MATRIX * vec4(middle + facing * (turn * VERTEX), 1.0)).xyz;
	NORMAL = normalize(mat3(VIEW_MATRIX) * (facing * normal));
}
void fragment() {
	float breath = 0.5 + 0.5 * sin(TIME * 3.0);
	float lit = max(linked, kick);
	vec3 dyed = mix(mix(vec3(dot(color, vec3(0.3, 0.6, 0.1))), color, 0.75) * 0.55, color, lit);
	float shine = exp(-max(out_from_core - 0.045, 0.0) * 26.0) * linked * (0.3 + 0.2 * breath);
	vec3 body = dyed * (0.36 + 1.1 * shade) * (1.0 + 0.12 * breath * linked);
	body = mix(body, vec3(1.0), clamp(shine + 0.7 * kick, 0.0, 1.0));
	ALBEDO = mix(body, DARK, rim);
#ifdef SEE_THROUGH
	ALPHA = strength * seen;
#else
	if (dissolved(FRAGCOORD.xy, seen)) {
		discard;
	}
#endif
}
"""

static var _shaders: Dictionary[bool, Shader] = {}
static var _meshes: Dictionary[String, ArrayMesh] = {}
static var _held: ShaderMaterial

var _look: ShaderMaterial


static func make(kind: String, color: Color) -> TeleportEmblem:
	var emblem := TeleportEmblem.new()
	emblem.mesh = mesh_of(kind)
	emblem.layers = WORLD_RENDER_LAYER
	emblem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	emblem.extra_cull_margin = CULL_MARGIN
	emblem._look = ShaderMaterial.new()
	emblem._look.shader = shader_of(_shaders, SHADER, false)
	emblem._look.set_shader_parameter("color", color)
	emblem.material_override = emblem._look
	return emblem


func set_look(linked: bool, strength := 1.0) -> void:
	_look.shader = shader_of(_shaders, SHADER, strength < 1.0)
	_look.set_shader_parameter("linked", 1.0 if linked else 0.0)
	_look.set_shader_parameter("strength", strength)


## How much of a flash is left (1 = just now, 0 = none).
func set_kick(amount: float) -> void:
	_look.set_shader_parameter("kick", amount)


## The solid or the see-through (previews) build of `code`, kept in `cache`.
static func shader_of(cache: Dictionary[bool, Shader], code: String, see_through: bool) -> Shader:
	if not cache.has(see_through):
		var define := "#define SEE_THROUGH\n" if see_through else ""
		cache[see_through] = Shader.new()
		cache[see_through].code = "shader_type spatial;\n" + define + FADE_CODE + code
	return cache[see_through]


## The lit look without turning or fading, in the viewer's own colour.
static func held_material() -> ShaderMaterial:
	if _held == null:
		_held = ShaderMaterial.new()
		_held.shader = shader_of(_shaders, SHADER, false)
		_held.set_shader_parameter("color", HudStyle.ACCENT)
		_held.set_shader_parameter("turns", 0.0)
		_held.set_shader_parameter("linked", 1.0)
	return _held


## The shape in the XY plane round the origin, its face toward +Z.
static func mesh_of(kind: String) -> ArrayMesh:
	if not _meshes.has(kind):
		var loops := _outline(kind)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		# The rim is a slightly larger copy turned inside out: only the part
		# that sticks out behind the body shows.
		_add_solid(st, loops, RIM, 0.0, PART_RIM)
		_add_solid(st, loops, 0.0, BEVEL, PART_BODY)
		_meshes[kind] = st.commit()
	return _meshes[kind]


## How far below the middle a pole meets the shape: at its lower edge, or in the
## notch between the X's legs.
static func stem_of(kind: String) -> float:
	match kind:
		TeleportPiece.CROSS:
			return (ARM + RIM) * sqrt(2.0) + NOTCH_GAP
		TeleportPiece.ORTHO:
			return ORTHO_REACH + RIM + EDGE_GAP
	return RING_OUTER + RIM + EDGE_GAP


# Counter-clockwise outer edge, then the hole (clockwise) if there is one.
static func _outline(kind: String) -> Array[PackedVector2Array]:
	if kind == TeleportPiece.ZONE:
		return [_square(RING_OUTER, false), _square(RING_INNER, true)]
	var is_cross := kind == TeleportPiece.CROSS
	var turn := PI * 0.25 if is_cross else 0.0
	var reach := CROSS_REACH if is_cross else ORTHO_REACH
	var plus := PackedVector2Array()
	for quarter in 4:
		for corner: Vector2 in [Vector2(reach, -ARM), Vector2(reach, ARM), Vector2(ARM, ARM)]:
			plus.append(corner.rotated(turn + quarter * PI * 0.5))
	return [plus]


static func _square(half: float, hole: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	for quarter in 4:
		out.append(Vector2(half, half).rotated((-quarter if hole else quarter) * PI * 0.5))
	return out


# Extrudes the loops, pushed outward by `grow` (which also turns the solid inside
# out), with the edges of both faces cut by `bevel`.
static func _add_solid(
	st: SurfaceTool, loops: Array[PackedVector2Array], grow: float, bevel: float, part: Color
) -> void:
	st.set_color(part)
	var inside_out := grow > 0.0
	var face := HALF_DEPTH + grow
	var tops: Array[PackedVector2Array] = []
	for loop in loops:
		var side := _pushed(loop, grow)
		var top := _pushed(loop, grow - bevel)
		tops.append(top)
		for i in side.size():
			var j := (i + 1) % side.size()
			var edge := side[j] - side[i]
			var out := Vector3(edge.y, -edge.x, 0.0).normalized()
			var wall := face - bevel
			_quad(st, _at(side[i], -wall), _at(side[j], -wall), _at(side[j], wall), _at(side[i], wall), out, inside_out)
			if bevel <= 0.0:
				continue
			for z: float in [1.0, -1.0]:
				var slope := (out + Vector3(0.0, 0.0, z)).normalized()
				var low := z * wall
				var high := z * face
				_quad(st, _at(side[i], low), _at(side[j], low), _at(top[j], high), _at(top[i], high), slope, inside_out)
	for z: float in [1.0, -1.0]:
		_add_face(st, tops, z * face, inside_out)


static func _add_face(st: SurfaceTool, loops: Array[PackedVector2Array], z: float, inside_out: bool) -> void:
	var normal := Vector3(0.0, 0.0, signf(z))
	var outer := loops[0]
	if loops.size() == 1:
		var order := Geometry2D.triangulate_polygon(outer)
		for i in range(0, order.size(), 3):
			var a := _at(outer[order[i]], z)
			_triangle(st, a, _at(outer[order[i + 1]], z), _at(outer[order[i + 2]], z), normal, inside_out)
		return
	var hole := loops[1]
	var count := outer.size()
	for i in count:
		# The hole runs the other way round, so its corners are counted backward.
		var j := (i + 1) % count
		var a := hole[(count - i) % count]
		var b := hole[(count - j) % count]
		_quad(st, _at(outer[i], z), _at(outer[j], z), _at(b, z), _at(a, z), normal, inside_out)


# Every edge moved `by` to its right (outward), corners kept sharp.
static func _pushed(loop: PackedVector2Array, by: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var count := loop.size()
	for i in count:
		var before := (loop[i] - loop[posmod(i - 1, count)]).normalized()
		var after := (loop[(i + 1) % count] - loop[i]).normalized()
		var normal := Vector2(before.y + after.y, -before.x - after.x)
		out.append(loop[i] + normal * by / (1.0 + before.dot(after)))
	return out


static func _at(point: Vector2, z: float) -> Vector3:
	return Vector3(point.x, point.y, z)


static func _quad(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, inside_out: bool
) -> void:
	_triangle(st, a, b, c, normal, inside_out)
	_triangle(st, a, c, d, normal, inside_out)


# Winds the triangle so it shows from the side `normal` points to (or the other one).
static func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, normal: Vector3, inside_out: bool) -> void:
	var clockwise := (b - a).cross(c - a).dot(normal) < 0.0
	var points: Array[Vector3] = [a, b, c]
	if clockwise == inside_out:
		points = [a, c, b]
	st.set_normal(normal)
	for point in points:
		st.add_vertex(point)
