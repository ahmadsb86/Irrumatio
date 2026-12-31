class_name MenuBlur
extends ColorRect

## Fills the screen behind the pause menu with the game, blurred and darkened. It costs
## nothing while hidden. This machine only.

const DARKEN := 0.5
## Samples to each side of a pixel, and how far apart as a share of the screen's height:
## fewer and wider ones where frames matter more (Graphics.level).
const REACH := 2
const REACH_LIGHT := 1
const SPREAD := 0.0075
const SPREAD_LIGHT := 0.011

## Each sample is taken from a smaller copy of the screen as coarse as the samples are far
## apart, so none of the picture falls between them and it stays smooth.
const SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float darken = 0.5;
uniform int reach = 2;
uniform float spread = 0.0075;
void fragment() {
	float gap = max(spread / SCREEN_PIXEL_SIZE.y, 1.0);
	float lod = log2(gap);
	float width = float(reach) * 0.6;
	vec3 sum = vec3(0.0);
	float weights = 0.0;
	for (int y = -reach; y <= reach; y++) {
		for (int x = -reach; x <= reach; x++) {
			vec2 at = vec2(float(x), float(y));
			float weight = exp(-dot(at, at) / (2.0 * width * width));
			sum += textureLod(screen_tex, SCREEN_UV + at * gap * SCREEN_PIXEL_SIZE, lod).rgb * weight;
			weights += weight;
		}
	}
	COLOR = vec4(sum / weights * (1.0 - darken), COLOR.a);
}
"""

static var _material: ShaderMaterial


func _init() -> void:
	name = "MenuBlur"
	material = shared_material()
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	var light := Graphics.level < Graphics.Level.MEDIUM
	_material.set_shader_parameter("reach", REACH_LIGHT if light else REACH)
	_material.set_shader_parameter("spread", SPREAD_LIGHT if light else SPREAD)


## Kept for as long as the game runs, so it is only prepared once (WarmUp).
static func shared_material() -> ShaderMaterial:
	if _material == null:
		var shader := Shader.new()
		shader.code = SHADER
		_material = ShaderMaterial.new()
		_material.shader = shader
		_material.set_shader_parameter("darken", DARKEN)
	return _material


## Takes a new copy of the screen for what comes after it: glass drawn earlier (the frame
## rate display) already took the one this would read.
static func fresh_copy() -> BackBufferCopy:
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	return copy
