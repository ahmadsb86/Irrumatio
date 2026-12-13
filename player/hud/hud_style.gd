class_name HudStyle
extends RefCounted

## Shared look of the HUD, in the spirit of tactical shooters: square frosted
## glass panels, 1 px lines, a mint accent, a light DIN-style font with spaced-out
## capitals for labels, soft shadows instead of outlines. Owning peer only
## (it only builds Control nodes and draws text).

const ACCENT := Color(0.45, 0.88, 0.72)
const TEXT := Color(0.93, 0.94, 0.92)
const TEXT_DIM := Color(0.93, 0.94, 0.92, 0.55)
const DANGER := Color(1.0, 0.28, 0.34)
## Heavy hits (stun ring, hit direction, knockback vignette) use purple instead of red.
const HEAVY := Color(0.68, 0.32, 1.0)
## An impulse grenade's push (hit direction arc).
const IMPULSE := Color(0.3, 0.7, 1.0)
const WARN := Color(0.96, 0.8, 0.45)
const GOOD := ACCENT
## Pure black in a glass-material item marks "glass here" (see GLASS_SHADER);
## its alpha is how much glass covers (modulate still fades it).
const PANEL_BG := Color(0.0, 0.0, 0.0, 1.0)
const PANEL_BORDER := Color(1.0, 1.0, 1.0, 0.22)
const GLASS_TINT := Color(0.86, 0.95, 0.92)
const GLASS_TINT_SHARE := 0.1
const ACCENT_TINT_SHARE := 0.22
## Big numbers (respawn countdown): bold and narrow, Bahnschrift's condensed width.
const DISPLAY_WEIGHT := 700
const DISPLAY_WIDTH := 75
const SHADOW := Color(0.0, 0.0, 0.0, 0.55)
## Bahnschrift is DIN-like and ships with Windows; elsewhere the engine font.
const FONT_NAMES: PackedStringArray = ["Bahnschrift", "Segoe UI", "Arial"]
const REGULAR := 400
const SEMIBOLD := 600
const LIGHT := 300
## Extra pixels between letters of small capital labels.
const CAPS_SPACING := 2
const HOST_PEER := 1

const ICON_SHADER := """
shader_type canvas_item;
varying vec4 tint;
void vertex() {
	tint = COLOR;
}
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	float shade = mix(0.62, 1.0, clamp(lum * 1.8, 0.0, 1.0));
	COLOR = vec4(vec3(shade), c.a) * tint;
}
"""

## Frosted glass: black pixels show the blurred, dimmed game behind them with
## a light tint; any other colour draws as usual, so borders and bars drawn by
## the same item stay crisp. Children don't inherit it, so text is untouched.
const GLASS_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec3 tint = vec3(1.0);
uniform float tint_share = 0.1;
uniform float darken = 0.32;
uniform float blur_lod = 3.0;
void fragment() {
	vec4 c = COLOR;
	float solid = clamp(max(c.r, max(c.g, c.b)) * 16.0, 0.0, 1.0);
	vec3 back = textureLod(screen_tex, SCREEN_UV, blur_lod).rgb;
	vec3 glass = mix(back * (1.0 - darken), tint, tint_share);
	COLOR = vec4(mix(glass, c.rgb, solid), c.a);
}
"""

static var _fonts: Dictionary[String, Font] = {}
static var _icon_material: ShaderMaterial
static var _glass_materials: Dictionary[bool, ShaderMaterial] = {}


## The HUD font at this weight, with `spacing` extra pixels between letters.
static func font(weight: int = REGULAR, spacing: int = 0) -> Font:
	var key := "%d|%d" % [weight, spacing]
	if not _fonts.has(key):
		var system := SystemFont.new()
		system.font_names = FONT_NAMES
		system.font_weight = weight
		var variation := FontVariation.new()
		variation.base_font = system
		variation.spacing_glyph = spacing
		_fonts[key] = variation
	return _fonts[key]


## A label in the HUD font with a soft drop shadow.
static func label(font_size: int, color: Color = TEXT, weight: int = REGULAR, spacing: int = 0) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", font(weight, spacing))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", SHADOW)
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l


## A small, spaced-out capital label ("HEALTH", "SPEED").
static func caps(font_size: int, color: Color = TEXT_DIM) -> Label:
	return label(font_size, color, SEMIBOLD, CAPS_SPACING)


## Flat, square, translucent box used behind HUD groups.
static func panel_box(border: Color = PANEL_BORDER, bg: Color = PANEL_BG) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(1)
	box.content_margin_left = 10.0
	box.content_margin_right = 12.0
	box.content_margin_top = 5.0
	box.content_margin_bottom = 5.0
	return box


static func panel(border: Color = PANEL_BORDER) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.material = glass_material()
	p.add_theme_stylebox_override("panel", panel_box(border))
	return p


## The frosted glass material; `accent` tints it mint (a selected slot).
static func glass_material(accent: bool = false) -> ShaderMaterial:
	if not _glass_materials.has(accent):
		var shader := Shader.new()
		shader.code = GLASS_SHADER
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("tint", ACCENT if accent else GLASS_TINT)
		mat.set_shader_parameter("tint_share", ACCENT_TINT_SHARE if accent else GLASS_TINT_SHARE)
		_glass_materials[accent] = mat
	return _glass_materials[accent]


## Bold condensed font for big numbers.
static func display_font() -> Font:
	var key := "display"
	if not _fonts.has(key):
		var system := SystemFont.new()
		system.font_names = FONT_NAMES
		system.font_weight = DISPLAY_WEIGHT
		var variation := FontVariation.new()
		variation.base_font = system
		variation.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("width"): DISPLAY_WIDTH}
		_fonts[key] = variation
	return _fonts[key]


## Material that turns a rendered model icon into a flat grey silhouette.
static func icon_material() -> ShaderMaterial:
	if _icon_material == null:
		var shader := Shader.new()
		shader.code = ICON_SHADER
		_icon_material = ShaderMaterial.new()
		_icon_material.shader = shader
	return _icon_material


## Draws `text` centred on `centre_x` with a soft shadow (for _draw users).
static func draw_text(
	canvas: CanvasItem,
	text: String,
	centre_x: float,
	baseline: float,
	font_size: int,
	color: Color,
	weight: int,
	spacing: int = 0
) -> void:
	var f := font(weight, spacing)
	var width := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var at := Vector2(centre_x - width * 0.5, baseline)
	canvas.draw_string(f, at + Vector2(0, 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(SHADOW, color.a))
	canvas.draw_string(f, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


## Short display name for a player node (named after its peer id).
static func player_name(player: Node, me: Node) -> String:
	if player == me:
		return "You"
	var id := str(player.name).to_int()
	if id == HOST_PEER:
		return "Host"
	return "Player %03d" % (id % 1000)
