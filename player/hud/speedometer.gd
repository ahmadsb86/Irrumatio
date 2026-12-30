class_name Speedometer
extends Control

## Bottom, right of the hotbar: horizontal speed in miles per hour and a thin bar
## (white, amber at FAST, red at VERY_FAST, the old readout's thresholds) and
## a bunny-hop streak that flashes mint on every new hop. The speed is how
## fast the body really moved (PlayerMovement.measured_speed), not its velocity,
## which stays high while running into a wall. Owning peer only; it only reads
## PlayerMovement.

const PANEL_SIZE := Vector2(172, 58)
const BOTTOM_MARGIN := 22.0
## Left edge, right of the centre: just past the hotbar's slots.
const RIGHT_OF_CENTRE := (Hotbar.SLOT_SIZE.x + Hotbar.GAP) * Hotbar.SLOT_COUNT * 0.5 + Hotbar.GAP
## The world is in metres, and speeds in metres per second.
const MPH := 2.23694
const NUMBER_SIZE := 24
const UNIT_SIZE := 11
const UNIT_GAP := 4.0
const BAR_MAX_SPEED := 12.0
const FAST := 3.5
const VERY_FAST := 7.0
const BAR_HEIGHT := 3.0
const SMOOTHING := 12.0
const FLASH_TIME := 0.35
## A smaller change of speed moves the bar by about a tenth of a pixel.
const UNSEEN := 0.01
const TRACK_COLOR := Color(1.0, 1.0, 1.0, 0.12)

var _speed := 0.0
var _bhops := 0
var _flash := 0.0
## As last drawn.
var _drawn_speed := -1.0
var _drawn_size := Vector2.ZERO
var _drawn_color := Color.TRANSPARENT
var _number: Label
var _unit: Label
var _streak: Label


func _init() -> void:
	name = "Speedometer"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	material = HudStyle.glass_material()
	_number = HudStyle.label(NUMBER_SIZE, HudStyle.TEXT, HudStyle.SEMIBOLD)
	add_child(_number)
	_unit = HudStyle.small(UNIT_SIZE)
	_unit.text = "mph"
	add_child(_unit)
	_streak = HudStyle.label(15, HudStyle.ACCENT, HudStyle.SEMIBOLD)
	_streak.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_streak.size = Vector2(76, 20)
	add_child(_streak)


## Call once per frame.
func update(delta: float, measured_speed: float, bhop_count: int) -> void:
	var target := measured_speed
	_speed = lerpf(_speed, target, 1.0 - exp(-SMOOTHING * delta))
	var busy := _flash > 0.0 or bhop_count != _bhops or size != _drawn_size
	if bhop_count > _bhops:
		_flash = FLASH_TIME
	_bhops = bhop_count
	_flash = maxf(_flash - delta, 0.0)
	if not busy and absf(_speed - _drawn_speed) < UNSEEN:
		return
	_drawn_speed = _speed
	_drawn_size = size
	var origin := _origin()
	_number.text = "%.1f" % (_speed * MPH)
	if _color(_speed) != _drawn_color:
		_drawn_color = _color(_speed)
		_number.add_theme_color_override("font_color", _drawn_color)
	_number.position = origin + Vector2(12, 9)
	# On the number's baseline, just after it.
	var number_size := _number.get_minimum_size()
	var drop := (
		_number.get_theme_font("font").get_ascent(NUMBER_SIZE) - _unit.get_theme_font("font").get_ascent(UNIT_SIZE)
	)
	_unit.position = (_number.position + Vector2(number_size.x + UNIT_GAP, drop)).round()
	_streak.visible = _bhops > 0
	_streak.text = "Bhop ×%d" % _bhops
	_streak.modulate = Color.WHITE.lerp(Color(2.0, 2.0, 2.0), _flash / FLASH_TIME)
	_streak.position = origin + Vector2(PANEL_SIZE.x - _streak.size.x - 12, 16)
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
