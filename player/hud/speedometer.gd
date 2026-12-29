class_name Speedometer
extends Control

## Bottom, right of the hotbar: horizontal speed as a number and a thin bar
## (white, amber at FAST, red at VERY_FAST, the old readout's thresholds) and
## a bunny-hop streak that flashes mint on every new hop. The speed is how
## fast the body really moved (PlayerMovement.measured_speed), not its velocity,
## which stays high while running into a wall. Owning peer only; it only reads
## PlayerMovement.

const PANEL_SIZE := Vector2(150, 58)
const BOTTOM_MARGIN := 22.0
## Left edge, right of the centre: just past the hotbar's slots.
const RIGHT_OF_CENTRE := (Hotbar.SLOT_SIZE.x + Hotbar.GAP) * Hotbar.SLOT_COUNT * 0.5 + Hotbar.GAP
const BAR_MAX_SPEED := 12.0
const FAST := 3.5
const VERY_FAST := 7.0
const BAR_HEIGHT := 3.0
const SMOOTHING := 12.0
const FLASH_TIME := 0.35
const TRACK_COLOR := Color(1.0, 1.0, 1.0, 0.12)

var _speed := 0.0
var _bhops := 0
var _flash := 0.0
var _title: Label
var _number: Label
var _unit: Label
var _streak: Label


func _init() -> void:
	name = "Speedometer"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	material = HudStyle.glass_material()
	_title = HudStyle.small(12)
	_title.text = "Speed"
	add_child(_title)
	_number = HudStyle.label(24, HudStyle.TEXT, HudStyle.SEMIBOLD)
	add_child(_number)
	_unit = HudStyle.small(11)
	_unit.text = "m/s"
	add_child(_unit)
	_streak = HudStyle.small(12, HudStyle.ACCENT)
	_streak.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_streak.size = Vector2(80, 14)
	add_child(_streak)


## Call once per frame.
func update(delta: float, measured_speed: float, bhop_count: int) -> void:
	var target := measured_speed
	_speed = lerpf(_speed, target, 1.0 - exp(-SMOOTHING * delta))
	if bhop_count > _bhops:
		_flash = FLASH_TIME
	_bhops = bhop_count
	_flash = maxf(_flash - delta, 0.0)
	var origin := _origin()
	_title.position = origin + Vector2(12, 6)
	_number.text = "%.1f" % _speed
	_number.add_theme_color_override("font_color", _color(_speed))
	_number.position = origin + Vector2(12, 16)
	_unit.position = origin + Vector2(12 + _number.size.x + 4, 30)
	_streak.visible = _bhops > 0
	_streak.text = "Bhop ×%d" % _bhops
	_streak.modulate = Color.WHITE.lerp(Color(2.0, 2.0, 2.0), _flash / FLASH_TIME)
	_streak.position = origin + Vector2(PANEL_SIZE.x - _streak.size.x - 12, 6)
	queue_redraw()


func _origin() -> Vector2:
	return Vector2(size.x * 0.5 + RIGHT_OF_CENTRE, size.y - BOTTOM_MARGIN - PANEL_SIZE.y)


func _color(speed: float) -> Color:
	if speed >= VERY_FAST:
		return HudStyle.DANGER
	if speed >= FAST:
		return HudStyle.WARN
	return HudStyle.TEXT


func _draw() -> void:
	var origin := _origin()
	HudStyle.panel_box().draw(get_canvas_item(), Rect2(origin, PANEL_SIZE))
	var bar := Rect2(origin + Vector2(12, PANEL_SIZE.y - 10), Vector2(PANEL_SIZE.x - 24, BAR_HEIGHT))
	draw_rect(bar, TRACK_COLOR)
	var share := clampf(_speed / BAR_MAX_SPEED, 0.0, 1.0)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), _color(_speed))
	for mark: float in [FAST, VERY_FAST]:
		var x := bar.position.x + bar.size.x * mark / BAR_MAX_SPEED
		draw_line(Vector2(x, bar.position.y - 2), Vector2(x, bar.end.y + 2), Color(1, 1, 1, 0.35), 1.0)
