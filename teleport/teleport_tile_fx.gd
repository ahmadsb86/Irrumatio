class_name TeleportTileFx
extends MeshInstance3D

## The mark of a teleport piece on its floor: its shape (cross, ortho or zone)
## pressed into the clay and dyed in the team's colour. A connected piece has a
## little light of its own, a loose one is dull.
## flash() lights it up as someone comes through, and clay flies up (TeleportBurst). Purely visual, every peer.

const WORLD_RENDER_LAYER := 1
## How far it lies above the floor.
const LIFT := 0.006
const FLASH_TIME := 0.45
const POP_TIME := 0.2
## Glyph numbers in the shader.
const SHAPES: Dictionary[String, int] = {TeleportPiece.CROSS: 0, TeleportPiece.ORTHO: 1, TeleportPiece.ZONE: 2}

const SHADER := """
shader_type spatial;
render_mode diffuse_lambert_wrap, specular_disabled;
uniform vec3 color : source_color = vec3(1.0);
uniform int shape = 0;
uniform float linked = 0.0;
uniform float strength = 1.0;
uniform float kick = 0.0;
const float WIDTH = 0.055;
// Corners are rounded by this much, and the edge slopes down over this much.
const float ROUND = 0.02;
const float SLOPE = 0.022;
const float STEP = 0.004;
varying vec2 at;
void vertex() {
	at = VERTEX.xz;
}
float box(vec2 p, vec2 half_size) {
	vec2 q = abs(p) - half_size + ROUND;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - ROUND;
}
float bars(vec2 p, float reach) {
	return min(box(p, vec2(reach, WIDTH)), box(p, vec2(WIDTH, reach)));
}
// How far outside the mark's edge a spot is.
float mark(vec2 p) {
	if (shape == 0) {
		return bars(mat2(vec2(0.7071, 0.7071), vec2(-0.7071, 0.7071)) * p, 0.42);
	}
	if (shape == 1) {
		return bars(p, 0.36);
	}
	return max(box(p, vec2(0.35)), -box(p, vec2(0.35 - 2.0 * WIDTH)));
}
void fragment() {
	float d = mark(at);
	float soft = max(fwidth(at.x), fwidth(at.y));
	float inside = 1.0 - smoothstep(-soft, soft, d);
	// Leans the edge toward the middle, so the sun shows it is pressed in.
	float slope = smoothstep(-SLOPE - soft, -SLOPE * 0.5, d);
	vec2 out_of = vec2(mark(at + vec2(STEP, 0.0)), mark(at + vec2(0.0, STEP))) - d;
	vec2 lean = -out_of / max(length(out_of), 0.0001) * slope;
	NORMAL = normalize(mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX) * vec3(lean.x, 1.0, lean.y));
	vec3 dry = mix(vec3(dot(color, vec3(0.3, 0.6, 0.1))), color, 0.7) * 0.39;
	vec3 clay = mix(dry, color, max(linked, kick)) * mix(0.7, 0.33, slope);
	ALBEDO = clay;
	ROUGHNESS = 1.0;
	EMISSION = clay * linked * 0.17 + mix(color, vec3(1.0, 0.83, 0.61), 0.5) * kick * 0.7;
	float glow = max(1.0 - max(abs(at.x), abs(at.y)) * 2.0, 0.0);
	ALPHA = max(inside, glow * kick * 0.8) * strength;
}
"""

static var _shader: Shader
static var _plane: PlaneMesh

var _look: ShaderMaterial
var _color := Color.WHITE
var _flash: Tween


static func make(kind: String, color: Color) -> TeleportTileFx:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
		_plane = PlaneMesh.new()
		_plane.size = Vector2.ONE
		_plane.center_offset = Vector3.UP * LIFT
	var fx := TeleportTileFx.new()
	fx._color = color
	fx.mesh = _plane
	fx.layers = WORLD_RENDER_LAYER
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx._look = ShaderMaterial.new()
	fx._look.shader = _shader
	fx._look.set_shader_parameter("shape", SHAPES[kind])
	fx._look.set_shader_parameter("color", color)
	fx.material_override = fx._look
	return fx


func set_look(linked: bool, strength := 1.0) -> void:
	_look.set_shader_parameter("linked", 1.0 if linked else 0.0)
	_look.set_shader_parameter("strength", strength)


## A piece just placed grows onto its tile.
func pop_in() -> void:
	scale = Vector3(0.3, 1.0, 0.3)
	var tween := create_tween().set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "scale", Vector3.ONE, POP_TIME)
	TeleportBurst.placed(self, _color)


func flash() -> void:
	TeleportBurst.went_through(self, _color)
	if _flash:
		_flash.kill()
	_flash = create_tween()
	_flash.tween_method(_set_kick, 1.0, 0.0, FLASH_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _set_kick(amount: float) -> void:
	_look.set_shader_parameter("kick", amount)
