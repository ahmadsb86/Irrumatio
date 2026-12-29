class_name BuyCard
extends Control

## One cell of the buy screen: an item (model icon, name, price, how many are
## queued) or an empty "coming soon" cell. It draws the state it is given and
## reports clicks; it knows no credits or rules. Owning peer only.

signal pressed(item: String)
signal refund_pressed(item: String)

enum State { SOON, AVAILABLE, TOO_EXPENSIVE, MAXED, OWNED }

## Sizes below are in design units; `unit` turns them into pixels.
const PAD := 12.0
const FOOTER := 29.0
const NAME_SIZE := 14.0
const PRICE_SIZE := 16.0
const COUNT_SIZE := 24.0
const SOON_SIZE := 11.5
const COIN_RADIUS := 6.5
const TOP_LINE := 2.0
const ENDLESS_SIZE := Vector2(30, 13)
## Half a capital's height as a share of the font size, to centre text on a line.
const HALF_CAPITAL := 0.36
const SVG_SIDE := 24.0
const INFINITY_POINTS := 48

## Like HudStyle's icon shader, but keeping more of the model's shading.
const ICON_SHADER := """
shader_type canvas_item;
varying vec4 tint;
void vertex() {
	tint = COLOR;
}
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(vec3(mix(0.42, 0.97, smoothstep(0.0, 0.85, lum))), c.a) * tint;
}
"""

const FILL := Color(1.0, 1.0, 1.0, 0.055)
const FILL_HOVER := Color(1.0, 1.0, 1.0, 0.075)
const FILL_QUEUED := Color(HudStyle.ACCENT, 0.18)
const FILL_SOON := Color(1.0, 1.0, 1.0, 0.018)
const FILL_FOOTER := Color(0.0, 0.0, 0.0, 0.2)
const BORDER := Color(1.0, 1.0, 1.0, 0.2)
const BORDER_HOVER := Color(1.0, 1.0, 1.0, 0.65)
const BORDER_SOON := Color(1.0, 1.0, 1.0, 0.09)
const TEXT_SOON := Color(HudStyle.TEXT, 0.42)
const PRICE_DENIED := Color(HudStyle.DANGER, 0.95)
const COIN_DIM := 0.5
const ICON_DIM := Color(1.0, 1.0, 1.0, 0.28)

const HOVER_TIME := 0.1
const HOVER_GROW := 0.07
## How much of the hover light a card you can't afford still gets.
const DEAR_HOVER := 0.35
const PRESS_SCALE := 0.965
const PRESS_TIME := 0.16
const DENY_SHAKE := 5.0
const DENY_TIME := 0.28
const DENY_WAVES := 3.0

static var _icon_material: ShaderMaterial

## Empty for a "coming soon" cell.
var item := ""
var title := ""
var state := State.SOON
var count := 0
## Bought once and kept: an infinity sign stands where others show how many.
var endless := false
## Icon square's side as a share of the card's height, and how it is turned.
var icon_share := 1.0
var icon_turn := 0.0

var _unit := 1.0
var _price := ""
var _icon: TextureRect
var _hover := 0.0
var _deny := 0.0
var _hover_tween: Tween
var _press_tween: Tween


## An item for sale; `share` and `turn` (degrees) fit its icon to the card.
static func for_item(p_item: String, p_title: String, price: int, share: float, turn: float = 0.0) -> BuyCard:
	var card := BuyCard.new()
	card.item = p_item
	card.title = p_title
	card.state = State.AVAILABLE
	card.icon_share = share
	card.icon_turn = turn
	card._price = str(price)
	return card


## A cell with nothing to buy yet; an empty title leaves it blank.
static func coming_soon(p_title: String = "") -> BuyCard:
	var card := BuyCard.new()
	card.title = p_title
	return card


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	if item.is_empty():
		return
	_icon = TextureRect.new()
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _icon_material == null:
		_icon_material = ShaderMaterial.new()
		_icon_material.shader = Shader.new()
		_icon_material.shader.code = ICON_SHADER
	_icon.material = _icon_material
	add_child(_icon)
	mouse_entered.connect(_fade_hover.bind(1.0))
	mouse_exited.connect(_fade_hover.bind(0.0))


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	if click.button_index == MOUSE_BUTTON_LEFT:
		if state == State.AVAILABLE:
			_bounce()
			pressed.emit(item)
		elif state == State.TOO_EXPENSIVE:
			_shake()
	elif click.button_index == MOUSE_BUTTON_RIGHT and count > 0:
		_bounce()
		refund_pressed.emit(item)


## Places the card; `unit` is how many pixels one design unit is.
func place(rect: Rect2, unit: float) -> void:
	position = rect.position
	size = rect.size
	pivot_offset = rect.size * 0.5
	_unit = unit
	if _icon:
		var side := icon_side()
		_icon.size = Vector2(side, side)
		_icon.pivot_offset = _icon.size * 0.5
		_icon.rotation_degrees = icon_turn
		_icon.position = Vector2((size.x - side) * 0.5, (size.y - FOOTER * unit - side) * 0.5)
	queue_redraw()


## The icon square's side in pixels, to render its texture at.
func icon_side() -> float:
	return roundf(size.y * icon_share)


## An icon drawn flat at the size it is shown at (`svg` is 24 units a side).
func set_svg_icon(svg: String) -> void:
	var image := Image.new()
	image.load_svg_from_string(svg, icon_side() / SVG_SIDE)
	_icon.texture = ImageTexture.create_from_image(image)


func set_icon(texture: Texture2D) -> void:
	_icon.texture = texture


func show_state(p_state: State, p_count: int) -> void:
	state = p_state
	count = p_count
	_icon.modulate = ICON_DIM if state == State.TOO_EXPENSIVE and count == 0 else Color.WHITE
	queue_redraw()


## Whether the card takes the mouse (only while the screen is open).
func set_live(on: bool) -> void:
	if item.is_empty():
		return
	mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	if not on:
		_fade_hover(0.0)


func _draw() -> void:
	var whole := Rect2(Vector2.ZERO, size)
	if state == State.SOON:
		draw_rect(whole, FILL_SOON)
		_draw_border(BORDER_SOON)
		if not title.is_empty():
			var font_size := roundi(SOON_SIZE * _unit)
			var baseline := roundf((size.y + font_size * HALF_CAPITAL * 2.0) * 0.5)
			HudStyle.draw_text(
				self, title, size.x * 0.5, baseline, font_size, TEXT_SOON, HudStyle.SEMIBOLD, HudStyle.CAPS_SPACING
			)
		return
	var lit := count > 0 or state == State.OWNED
	draw_rect(whole, FILL_QUEUED if lit else FILL)
	var glow := _hover * (DEAR_HOVER if state == State.TOO_EXPENSIVE else 1.0)
	if glow > 0.0:
		draw_rect(whole, Color(FILL_HOVER, FILL_HOVER.a * glow))
	var footer := roundf(FOOTER * _unit)
	draw_rect(Rect2(0.0, size.y - footer, size.x, footer), FILL_FOOTER)
	var border := HudStyle.ACCENT if lit else BORDER.lerp(BORDER_HOVER, glow)
	_draw_border(border.lerp(HudStyle.DANGER, _deny))
	if lit:
		draw_rect(Rect2(0.0, 0.0, size.x, roundf(TOP_LINE * _unit)), HudStyle.ACCENT)
	_draw_footer(footer, lit)
	_draw_corner()


func _draw_footer(footer: float, lit: bool) -> void:
	var middle := size.y - footer * 0.5
	var pad := roundf(PAD * _unit)
	var name_size := roundi(NAME_SIZE * _unit)
	var name_color := HudStyle.ACCENT if lit else HudStyle.TEXT
	if state == State.TOO_EXPENSIVE and not lit:
		name_color = HudStyle.TEXT_DIM
	var name_font := HudStyle.font(HudStyle.SEMIBOLD, HudStyle.CAPS_SPACING)
	_draw_line(name_font, title, Vector2(pad, middle), name_size, name_color)
	if state == State.OWNED:
		return  # nothing left to pay
	var price_color := HudStyle.TEXT
	if state == State.TOO_EXPENSIVE:
		price_color = PRICE_DENIED
	elif state == State.MAXED:
		price_color = HudStyle.TEXT_DIM
	var price_font := HudStyle.font(HudStyle.SEMIBOLD)
	var price_size := roundi(PRICE_SIZE * _unit)
	var width := price_font.get_string_size(_price, HORIZONTAL_ALIGNMENT_LEFT, -1, price_size).x
	var left := roundf(size.x - pad - width)
	_draw_line(price_font, _price, Vector2(left, middle), price_size, price_color)
	var radius := COIN_RADIUS * _unit
	var coin_alpha := 1.0 if state == State.AVAILABLE else COIN_DIM
	CreditsChip.draw_coin(self, Vector2(left - radius * 2.0, middle), radius, 0.0, coin_alpha)


## Top right: how many are queued, or an infinity sign for one that is kept.
func _draw_corner() -> void:
	var pad := roundf(PAD * _unit)
	if endless and (state == State.OWNED or count > 0):
		_draw_infinity(Vector2(size.x - pad, pad) + ENDLESS_SIZE * Vector2(-0.5, 0.5) * _unit)
	elif count > 0:
		var font := HudStyle.display_font()
		var font_size := roundi(COUNT_SIZE * _unit)
		var text := "x%d" % count
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var middle := pad + font_size * HALF_CAPITAL
		_draw_line(font, text, Vector2(roundf(size.x - pad - width), middle), font_size, HudStyle.ACCENT)


# Drawn, since the font has no such sign.
func _draw_infinity(centre: Vector2) -> void:
	var loop := PackedVector2Array()
	for i in INFINITY_POINTS + 1:
		var turn := TAU * i / INFINITY_POINTS
		loop.append(centre + Vector2(cos(turn), sin(turn * 2.0)) * ENDLESS_SIZE * 0.5 * _unit)
	draw_polyline(loop, HudStyle.ACCENT, 2.5 * _unit, true)


## `at` is the text's left edge and the middle of its capitals.
func _draw_line(font: Font, text: String, at: Vector2, font_size: int, color: Color) -> void:
	var baseline := Vector2(at.x, roundf(at.y + font_size * HALF_CAPITAL))
	var shadow := Color(HudStyle.SHADOW, HudStyle.SHADOW.a * color.a)
	draw_string(font, baseline + Vector2(0, 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, shadow)
	draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _draw_border(color: Color) -> void:
	var width := maxf(1.0, roundf(_unit))
	draw_rect(Rect2(Vector2.ZERO, size).grow(-width * 0.5), color, false, width)


func _fade_hover(to: float) -> void:
	if _hover_tween:
		_hover_tween.kill()
	_hover_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_method(_set_hover, _hover, to, HOVER_TIME)


func _set_hover(value: float) -> void:
	_hover = value
	_icon.scale = Vector2.ONE * (1.0 + HOVER_GROW * value)
	queue_redraw()


func _bounce() -> void:
	if _press_tween:
		_press_tween.kill()
	_set_deny(0.0)
	scale = Vector2.ONE * PRESS_SCALE
	_press_tween = create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_press_tween.tween_property(self, "scale", Vector2.ONE, PRESS_TIME)


## Can't afford it: the icon shakes and the border flashes red.
func _shake() -> void:
	if _press_tween:
		_press_tween.kill()
	scale = Vector2.ONE
	_press_tween = create_tween()
	_press_tween.tween_method(_set_deny, 1.0, 0.0, DENY_TIME)


func _set_deny(value: float) -> void:
	_deny = value
	var side := _icon.size.x
	var swing := sin((1.0 - value) * DENY_WAVES * TAU) * value * DENY_SHAKE * _unit
	_icon.position.x = (size.x - side) * 0.5 + swing
	queue_redraw()
