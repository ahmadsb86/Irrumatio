class_name HudStyle
extends RefCounted

## Shared look of the HUD, in the spirit of tactical shooters: square frosted
## glass panels, 1 px lines, a mint accent, all caps text with no shadow or outline.
## Text is written in normal case in the code and turned into capitals here and in
## MenuKit. Owning peer only (it only builds Control nodes and draws).

const ACCENT := Color(0.45, 0.88, 0.72)
const TEXT := Color(0.93, 0.94, 0.92)
const TEXT_DIM := Color(0.93, 0.94, 0.92, 0.7)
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
## The game's text font, shipped with it so it looks the same on every PC
## (weights 1 to 1000). Also the project's default font, so text that skips
## HudStyle still matches. Licenses are next to the fonts.
const TYPEFACE: FontFile = preload("res://fonts/SofiaSansSemiCondensed.ttf")
## The narrower cut, for a few big words and numbers.
const DISPLAY_FACE: FontFile = preload("res://fonts/SofiaSansCondensed.ttf")
const DISPLAY_WEIGHT := 600
const REGULAR := 400
const SEMIBOLD := 600
const LIGHT := 300
const HOST_PEER := 1
## Keeps the soft edge of a very sharp corner (draw_shape) from shooting out.
const MITER_LIMIT := 0.35
## Extra pixels between the letters of small labels and buttons: capitals need some air.
const CAPS_SPACING := 1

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

## The same without the blur (set_plain_glass): as dark over the picture, with the same tint.
const PLAIN_GLASS_SHADER := """
shader_type canvas_item;
uniform vec3 tint = vec3(1.0);
uniform float tint_share = 0.1;
uniform float darken = 0.32;
void fragment() {
	vec4 c = COLOR;
	float solid = clamp(max(c.r, max(c.g, c.b)) * 16.0, 0.0, 1.0);
	float cover = 1.0 - (1.0 - tint_share) * (1.0 - darken);
	vec3 sheet = tint * tint_share / cover;
	COLOR = vec4(mix(sheet, c.rgb, solid), c.a * mix(cover, 1.0, solid));
}
"""

static var _glass: Shader
static var _plain_glass := false
static var _fonts: Dictionary[String, Font] = {}
static var _icon_material: ShaderMaterial
static var _glass_materials: Dictionary[bool, ShaderMaterial] = {}


## The HUD font at this weight, with `spacing` extra pixels between letters.
static func font(weight: int = REGULAR, spacing: int = 0) -> Font:
	return _cut(TYPEFACE, weight, spacing)


static func _cut(face: FontFile, weight: int, spacing: int) -> Font:
	var key := "%s|%d|%d" % [face.resource_path, weight, spacing]
	if not _fonts.has(key):
		var variation := FontVariation.new()
		variation.base_font = face
		variation.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("weight"): weight}
		variation.spacing_glyph = spacing
		_fonts[key] = variation
	return _fonts[key]


## A label in the HUD font, in capitals.
static func label(font_size: int, color: Color = TEXT, weight: int = REGULAR, spacing: int = 0) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", font(weight, spacing))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.uppercase = true
	return l


## A small, quiet label ("Speed").
static func small(font_size: int, color: Color = TEXT_DIM) -> Label:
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
		var mat := ShaderMaterial.new()
		mat.shader = _glass_shader()
		mat.set_shader_parameter("tint", ACCENT if accent else GLASS_TINT)
		mat.set_shader_parameter("tint_share", ACCENT_TINT_SHARE if accent else GLASS_TINT_SHARE)
		_glass_materials[accent] = mat
	return _glass_materials[accent]


## With `plain`, panels are dark see-through sheets that don't blur what is behind them: for
## the blur, the whole picture is copied and made smaller every frame.
static func set_plain_glass(plain: bool) -> void:
	_plain_glass = plain
	_glass_shader().code = PLAIN_GLASS_SHADER if plain else GLASS_SHADER


static func _glass_shader() -> Shader:
	if _glass == null:
		_glass = Shader.new()
		_glass.code = PLAIN_GLASS_SHADER if _plain_glass else GLASS_SHADER
	return _glass


## Narrow font for big words and numbers (title, winner, countdowns).
static func display_font() -> Font:
	return _cut(DISPLAY_FACE, DISPLAY_WEIGHT, 0)


## Material that turns a rendered model icon into a flat grey silhouette.
static func icon_material() -> ShaderMaterial:
	if _icon_material == null:
		var shader := Shader.new()
		shader.code = ICON_SHADER
		_icon_material = ShaderMaterial.new()
		_icon_material.shader = shader
	return _icon_material


## Draws `text` in capitals, centred on `centre_x` (for _draw users).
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
	var caps := text.to_upper()
	var width := f.get_string_size(caps, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	canvas.draw_string(
		f, Vector2(centre_x - width * 0.5, baseline), caps, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color
	)


## A filled shape with smooth edges. The engine's own polygons have stepped ones, so
## this one stops half a pixel early and fades out over the next.
static func draw_shape(canvas: CanvasItem, corners: PackedVector2Array, color: Color) -> void:
	var half := 0.5 / maxf(canvas.get_global_transform().get_scale().x, 0.01)
	if Geometry2D.is_polygon_clockwise(corners):
		half = -half
	var count := corners.size()
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	for i in count:
		var before := corners[(i + count - 1) % count].direction_to(corners[i]).orthogonal()
		var after := corners[i].direction_to(corners[(i + 1) % count]).orthogonal()
		var middle := (before + after).normalized()
		var out := middle * half / maxf(middle.dot(after), MITER_LIMIT)
		inner.append(corners[i] - out)
		outer.append(corners[i] + out)
	canvas.draw_colored_polygon(inner, color)
	var clear := Color(color, 0.0)
	for i in count:
		var next := (i + 1) % count
		canvas.draw_polygon([inner[i], inner[next], outer[next], outer[i]], [color, color, clear, clear])


## Short display name for a player node (named after its peer id).
static func player_name(player: Node, me: Node) -> String:
	if player == me:
		return "You"
	var id := str(player.name).to_int()
	if id == HOST_PEER:
		return "Host"
	return "Player %03d" % (id % 1000)
