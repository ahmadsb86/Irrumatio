class_name TeleportBeam
extends MeshInstance3D

## The line between two connected teleport pieces, in the team's colour, low
## over the floors. A link cut by the other team shows as faint dashes. Purely
## visual, every peer; no collision.

const WORLD_RENDER_LAYER := 1
const HEIGHT := 0.07
const THICKNESS := 0.035
const CUT_THICKNESS := 0.02
const FLASH_TIME := 0.4

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
uniform vec3 color : source_color = vec3(1.0);
uniform float run = 1.0;
uniform float cut = 0.0;
uniform float strength = 1.0;
uniform float kick = 0.0;
varying float along;
void vertex() {
	along = VERTEX.z * run;
}
void fragment() {
	float wave = 0.5 + 0.5 * cos(along * 6.2832);
	float glow = 0.75 + 0.25 * wave;
	float dash = step(0.5, fract(along * 3.0));
	ALBEDO = mix(color, vec3(1.0), 0.25 * wave * (1.0 - cut) + 0.7 * kick);
	ALPHA = clamp(mix(glow, dash * 0.4, cut) + kick, 0.0, 1.0) * strength;
}
"""

static var _shader: Shader

var _look: ShaderMaterial
var _flash: Tween


static func make(from: Vector3, to: Vector3, color: Color, is_cut: bool, strength := 1.0) -> TeleportBeam:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	var beam := TeleportBeam.new()
	var width := CUT_THICKNESS if is_cut else THICKNESS
	var box := BoxMesh.new()
	box.size = Vector3(width, width, 1.0)
	beam.mesh = box
	beam.layers = WORLD_RENDER_LAYER
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam._look = ShaderMaterial.new()
	beam._look.shader = _shader
	beam._look.set_shader_parameter("color", color)
	beam._look.set_shader_parameter("run", from.distance_to(to))
	beam._look.set_shader_parameter("cut", 1.0 if is_cut else 0.0)
	beam._look.set_shader_parameter("strength", strength)
	beam.material_override = beam._look
	# Never straight up or down: linked pieces are always in different columns.
	var turned := Basis.looking_at(to - from, Vector3.UP).scaled_local(Vector3(1.0, 1.0, from.distance_to(to)))
	beam.transform = Transform3D(turned, (from + to) * 0.5 + Vector3.UP * HEIGHT)
	return beam


## Someone went through.
func flash() -> void:
	if _flash:
		_flash.kill()
	_flash = create_tween()
	_flash.tween_method(_set_kick, 1.0, 0.0, FLASH_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _set_kick(amount: float) -> void:
	_look.set_shader_parameter("kick", amount)
