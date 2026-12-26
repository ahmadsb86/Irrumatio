class_name TeleportTileFx
extends MeshInstance3D

## The mark of a teleport piece on its floor: its shape (cross, ortho or zone)
## glowing in the team's colour. A connected piece breathes, a loose one is dim.
## flash() lights it up as someone comes through. Purely visual, every peer.

const WORLD_RENDER_LAYER := 1
## How far it lies above the floor.
const LIFT := 0.006
const FLASH_TIME := 0.45
const POP_TIME := 0.2
## Glyph numbers in the shader.
const SHAPES: Dictionary[String, int] = {TeleportPiece.CROSS: 0, TeleportPiece.ORTHO: 1, TeleportPiece.ZONE: 2}

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
uniform vec3 color : source_color = vec3(1.0);
uniform int shape = 0;
uniform float linked = 0.0;
uniform float strength = 1.0;
uniform float kick = 0.0;
const float WIDTH = 0.042;
varying vec2 at;
void vertex() {
	at = VERTEX.xz;
}
float bars(vec2 p, float reach) {
	vec2 q = abs(p);
	float d = min(q.x, q.y);
	return max(d - WIDTH, max(q.x, q.y) - reach);
}
void fragment() {
	float d;
	if (shape == 0) {
		d = bars(mat2(vec2(0.7071, 0.7071), vec2(-0.7071, 0.7071)) * at, 0.44);
	} else if (shape == 1) {
		d = bars(at, 0.36);
	} else {
		vec2 q = abs(at);
		float box = max(q.x, q.y);
		d = min(abs(box - 0.3) - WIDTH, box - 0.09);
	}
	float edge = 0.5 - max(abs(at.x), abs(at.y));
	float frame = abs(edge - 0.045) - 0.012;
	float soft = fwidth(at.x) + fwidth(at.y);
	float line = 1.0 - smoothstep(0.0, soft, min(d, frame));
	float dark = 1.0 - smoothstep(0.012, 0.012 + soft, min(d, frame));
	float breath = 0.5 + 0.5 * sin(TIME * 3.0);
	float halo = exp(-max(d, 0.0) * 13.0) * linked * (0.4 + 0.2 * breath);
	float plate = 0.34 * step(0.0, edge) + kick * 0.6;
	vec3 lit = mix(color, vec3(1.0), 0.12 * linked * breath + 0.7 * kick);
	vec3 base = mix(vec3(0.02, 0.04, 0.05), color, clamp(halo + kick, 0.0, 1.0));
	ALBEDO = mix(mix(base, vec3(0.02, 0.04, 0.05), dark), lit * mix(0.62, 1.0, linked), line);
	ALPHA = clamp(max(max(plate, dark * 0.75), max(halo, line)), 0.0, 1.0) * strength;
}
"""

static var _shader: Shader
static var _plane: PlaneMesh

var _look: ShaderMaterial
var _flash: Tween


static func make(kind: String, color: Color) -> TeleportTileFx:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
		_plane = PlaneMesh.new()
		_plane.size = Vector2.ONE
		_plane.center_offset = Vector3.UP * LIFT
	var fx := TeleportTileFx.new()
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
	var tween := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "scale", Vector3.ONE, POP_TIME)


func flash() -> void:
	if _flash:
		_flash.kill()
	_flash = create_tween()
	_flash.tween_method(_set_kick, 1.0, 0.0, FLASH_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _set_kick(amount: float) -> void:
	_look.set_shader_parameter("kick", amount)
