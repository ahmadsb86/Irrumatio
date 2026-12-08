class_name Speedometer
extends Control

## Bottom, right of the hotbar: horizontal speed as a number and a bar (green, amber at
## FAST, red at VERY_FAST, the old readout's thresholds), and a bunny-hop
## streak badge that pops on every new hop. Owning peer only; it only reads
## the player's velocity and PlayerMovement.bhop_count.

const PANEL_SIZE := Vector2(170, 64)
const BOTTOM_MARGIN := 22.0
## Left edge, right of the centre (beside the hotbar, clear of the held arm).
const RIGHT_OF_CENTRE := 96.0
const BAR_MAX_SPEED := 12.0
const FAST := 3.5
const VERY_FAST := 7.0
const BAR_HEIGHT := 6.0
const SMOOTHING := 12.0
const POP_TIME := 0.25

var _speed := 0.0
var _bhops := 0
var _pop := 0.0
var _number: Label
var _unit: Label
var _badge: Label


func _init() -> void:
	name = "Speedometer"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_number = HudStyle.label(26)
	add_child(_number)
	_unit = HudStyle.label(12, HudStyle.TEXT_DIM)
	_unit.text = "m/s"
	add_child(_unit)
	_badge = HudStyle.label(14, Color(0.45, 0.9, 1.0))
	add_child(_badge)


## Call once per frame.
func update(delta: float, velocity: Vector3, bhop_count: int) -> void:
	var target := Vector2(velocity.x, velocity.z).length()
	_speed = lerpf(_speed, target, 1.0 - exp(-SMOOTHING * delta))
	if bhop_count > _bhops:
		_pop = POP_TIME
	_bhops = bhop_count
	_pop = maxf(_pop - delta, 0.0)
	var origin := _origin()
	_number.text = "%.1f" % _speed
	_number.add_theme_color_override("font_color", _color(_speed))
	_number.position = origin + Vector2(12, 4)
	_unit.position = origin + Vector2(72, 16)
	_badge.visible = _bhops > 0
	_badge.text = "BHOP x%d" % _bhops
	_badge.pivot_offset = _badge.size * 0.5
	_badge.scale = Vector2.ONE * (1.0 + 0.5 * _pop / POP_TIME)
	_badge.position = origin + Vector2(PANEL_SIZE.x - _badge.size.x - 12, 14)
	queue_redraw()


func _origin() -> Vector2:
	return Vector2(size.x * 0.5 + RIGHT_OF_CENTRE, size.y - BOTTOM_MARGIN - PANEL_SIZE.y)


func _color(speed: float) -> Color:
	if speed >= VERY_FAST:
		return HudStyle.DANGER
	if speed >= FAST:
		return HudStyle.ACCENT
	return HudStyle.GOOD


func _draw() -> void:
	var origin := _origin()
	HudStyle.panel_box().draw(get_canvas_item(), Rect2(origin, PANEL_SIZE))
	var bar := Rect2(origin + Vector2(12, PANEL_SIZE.y - 16), Vector2(PANEL_SIZE.x - 24, BAR_HEIGHT))
	draw_rect(bar, Color(0, 0, 0, 0.5))
	var share := clampf(_speed / BAR_MAX_SPEED, 0.0, 1.0)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), _color(_speed))
	for mark: float in [FAST, VERY_FAST]:
		var x := bar.position.x + bar.size.x * mark / BAR_MAX_SPEED
		draw_line(Vector2(x, bar.position.y - 2), Vector2(x, bar.end.y + 2), Color(1, 1, 1, 0.5), 1.0)
