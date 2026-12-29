class_name CreditsChip
extends Control

## Bottom right: how many credits you have, as a coin (the one stamped on mint
## tiles) and a number. On a change the number runs to the new value,
## the coin hops and both flash: orange for a gain, red for spending. Owning
## peer only; it only shows the number it is told and never sends RPCs.
## BricksChip is the same panel for bricks, above it.

## Same height and bottom line as the health bar, hotbar and speedometer. It
## widens to the left when the number needs it.
const PANEL_SIZE := Vector2(118, 58)
const MARGIN := 22.0
const NUMBER_SIZE := 28
const COIN := Color(1.0, 0.62, 0.14)
const COIN_DARK := Color(0.42, 0.2, 0.03)
const COIN_CENTRE := Vector2(31, 29)
const COIN_RADIUS := 14.0
## Seconds a change takes to run through, however big.
const TICK_TIME := 0.35
const HOP := 5.0
## Below this radius (pixels) a coin's inner ring would only blur it.
const RING_FROM := 8.0
const COIN_GAP := 16.0
const RIGHT_GAP := 14.0

var _credits := -1
var _from := 0
## 1 at a change, down to 0 when it has played.
var _change := 0.0
var _number: Label


## The sign for credits everywhere: the coin stamped on mint tiles. `flash`
## (0..1) whitens it.
static func draw_coin(
	canvas: CanvasItem, centre: Vector2, radius: float, flash: float = 0.0, alpha: float = 1.0
) -> void:
	var dark := Color(COIN_DARK, alpha)
	canvas.draw_circle(centre, radius, Color(COIN.lerp(Color.WHITE, flash), alpha), true, -1.0, true)
	if radius >= RING_FROM:
		canvas.draw_circle(centre, radius * 0.76, dark, false, radius * 0.107, true)
	var hole := Vector2.ONE * radius * 0.5
	canvas.draw_rect(Rect2(centre - hole * 0.5, hole), dark)


func _init() -> void:
	name = "CreditsChip"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(_refresh)


func _ready() -> void:
	material = HudStyle.glass_material()
	_number = HudStyle.label(NUMBER_SIZE, HudStyle.TEXT, HudStyle.SEMIBOLD)
	add_child(_number)
	_refresh()


## Call whenever it may have changed, or every frame.
func update(credits: int) -> void:
	if credits == _credits:
		return
	var first := _credits < 0
	_from = credits if first else _shown()
	_credits = credits
	_change = 0.0 if first else 1.0
	_refresh()


func _process(delta: float) -> void:
	if _change <= 0.0:
		return
	_change = maxf(_change - delta / TICK_TIME, 0.0)
	_refresh()


# The number on screen now, on its way from _from to _credits.
func _shown() -> int:
	return roundi(lerpf(_credits, _from, _change * _change))


func _flash_color() -> Color:
	return _sign_color() if _credits >= _from else HudStyle.DANGER


func _sign_color() -> Color:
	return COIN


func _draw_sign(centre: Vector2, flash: float) -> void:
	draw_coin(self, centre, COIN_RADIUS, flash)


# How far the panel sits above the HUD's bottom line.
func _raised() -> float:
	return 0.0


func _refresh() -> void:
	queue_redraw()
	if _number == null:
		return
	_number.text = str(maxi(_shown(), 0))
	_number.add_theme_color_override("font_color", HudStyle.TEXT.lerp(_flash_color(), _change))
	_number.size = _number.get_combined_minimum_size()
	var panel := _panel()
	_number.position = panel.end - Vector2(RIGHT_GAP, PANEL_SIZE.y * 0.5) - _number.size * Vector2(1.0, 0.5)


func _panel() -> Rect2:
	var needed := COIN_CENTRE.x + COIN_RADIUS + COIN_GAP + _number.size.x + RIGHT_GAP
	var box := Vector2(maxf(PANEL_SIZE.x, needed), PANEL_SIZE.y)
	return Rect2(size - Vector2(MARGIN, MARGIN + _raised()) - box, box)


func _draw() -> void:
	var panel := _panel()
	var border := HudStyle.PANEL_BORDER.lerp(_flash_color(), _change)
	HudStyle.panel_box(border).draw(get_canvas_item(), panel)
	var hop := sin(_change * PI) * HOP if _credits >= _from else 0.0
	var centre := panel.position + COIN_CENTRE - Vector2(0.0, hop)
	_draw_sign(centre, _change * 0.5)
