class_name TeleportEmblem
extends MeshInstance3D

## The shape on top of a teleport marker, a plump clay solid in the team's colour:
## an X (cross), a + (ortho) or a square ring (zone), edged in a darker shade. The
## shader turns it to the camera, upright as the camera sees it (an X never looks
## like a +), with a small sway that shows its thickness; the sun lights it like all
## clay. mesh_of() and held_material() are the same shape standing still, for the
## hand and the icons. Purely visual, every peer.

const WORLD_RENDER_LAYER := 1
## models/src/teleport_*.scad. White in them is dyed in the team's colour.
const MESHES: Dictionary[String, ArrayMesh] = {
	TeleportPiece.CROSS: preload("res://models/teleport_cross.obj"),
	TeleportPiece.ORTHO: preload("res://models/teleport_ortho.obj"),
	TeleportPiece.ZONE: preload("res://models/teleport_zone.obj"),
}
## The shader moves the vertices, so the engine can't know the real bounds.
const CULL_MARGIN := 0.4
## The light on the hand leaves its face in the shade.
const HELD_LIGHT := 0.45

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
// Further off than this (metres) the shape and its core grow with the distance, so
// they still read across the arena.
const float GROW_FROM = 4.0;
const float GROW_MOST = 2.2;
float grown_at(float gap) {
	return clamp(gap / GROW_FROM, 1.0, GROW_MOST);
}
// The models are painted lighter than they should look; this gives deep edges and
// dark wood. Colours written out in these shaders are linear, not sRGB.
vec3 clay_of(vec3 painted) {
	return pow(painted, vec3(4.4));
}
"""

## SEE_THROUGH is defined in the copy that previews use.
const SHADER := """
render_mode diffuse_lambert_wrap, specular_disabled, shadows_disabled, skip_vertex_transform, depth_draw_always;
uniform vec3 color : source_color = vec3(1.0);
uniform float turns = 1.0;
uniform float linked = 0.0;
uniform float strength = 1.0;
uniform float kick = 0.0;
// Its own light when connected, enough to show the team's colour in the shade.
uniform float own_light = 0.38;
const vec3 WARM = vec3(1.0, 0.61, 0.22);
const float SWAY = 0.2;
varying vec2 at;
varying float seen;
void vertex() {
	COLOR.rgb = clay_of(COLOR.rgb);
	at = VERTEX.xy;
	vec3 middle = MODEL_MATRIX[3].xyz;
	vec3 to_camera = CAMERA_POSITION_WORLD - middle;
	mat3 turn = mat3(1.0);
	mat3 facing = mat3(MODEL_MATRIX);
	seen = 1.0;
	if (turns > 0.5) {
		// Only its width grows, not its depth or sway: the beams stay in front.
		float grown = grown_at(length(to_camera));
		vec3 ahead = normalize(to_camera);
		seen = seen_from(length(to_camera));
		if (IN_SHADOW_PASS) {
			// Its shadow is the shape as the sun sees it.
			grown = 1.0;
			ahead = INV_VIEW_MATRIX[2].xyz;
			seen = 1.0;
		}
		// The tip circles, so some of the side always shows.
		float phase = TIME * 1.1 + middle.x * 1.7 + middle.z * 2.3;
		float yaw = sin(phase) * SWAY / grown;
		float pitch = cos(phase) * SWAY * 0.7 / grown;
		mat3 yawed = mat3(vec3(cos(yaw), 0.0, -sin(yaw)), vec3(0.0, 1.0, 0.0), vec3(sin(yaw), 0.0, cos(yaw)));
		mat3 pitched = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, cos(pitch), sin(pitch)), vec3(0.0, -sin(pitch), cos(pitch)));
		turn = pitched * yawed;
		vec3 up = IN_SHADOW_PASS ? vec3(0.0, 1.0, 0.0) : INV_VIEW_MATRIX[1].xyz;
		vec3 right = normalize(cross(up, ahead));
		facing = mat3(right * grown, cross(ahead, right) * grown, ahead) * length(MODEL_MATRIX[0].xyz);
	}
	VERTEX = (VIEW_MATRIX * vec4(middle + facing * (turn * VERTEX), 1.0)).xyz;
	NORMAL = normalize(mat3(VIEW_MATRIX) * (facing * (turn * NORMAL)));
}
void fragment() {
	float lit = max(linked, kick);
	// A loose piece is dry, dull clay without any light of its own.
	vec3 dry = mix(vec3(dot(color, vec3(0.3, 0.6, 0.1))), color, 0.7) * 0.46;
	vec3 clay = mix(dry, color, lit) * COLOR.rgb;
	float breath = 0.5 + 0.5 * sin(TIME * 3.0);
	float warmth = exp(-max(length(at) - 0.045, 0.0) * 34.0) * linked * (0.22 + 0.1 * breath);
	ALBEDO = clay;
	ROUGHNESS = 1.0;
	EMISSION = clay * mix(0.2, own_light, lit) + WARM * warmth * COLOR.rgb + vec3(1.0, 0.83, 0.61) * kick * 0.6;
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
static var _held: ShaderMaterial

var _look: ShaderMaterial


static func make(kind: String, color: Color) -> TeleportEmblem:
	var emblem := TeleportEmblem.new()
	emblem.mesh = mesh_of(kind)
	emblem.layers = WORLD_RENDER_LAYER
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
	cast_shadow = shadow_of(strength)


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


## Previews cast no shadow.
static func shadow_of(strength: float) -> GeometryInstance3D.ShadowCastingSetting:
	return SHADOW_CASTING_SETTING_ON if strength >= 1.0 else SHADOW_CASTING_SETTING_OFF


## The lit look without turning or fading, in the viewer's own colour.
static func held_material() -> ShaderMaterial:
	if _held == null:
		_held = ShaderMaterial.new()
		_held.shader = shader_of(_shaders, SHADER, false)
		_held.set_shader_parameter("color", HudStyle.ACCENT)
		_held.set_shader_parameter("turns", 0.0)
		_held.set_shader_parameter("linked", 1.0)
		_held.set_shader_parameter("own_light", HELD_LIGHT)
	return _held


## The shape in the XY plane round the origin, its face toward +Z.
static func mesh_of(kind: String) -> ArrayMesh:
	return MESHES[kind]
