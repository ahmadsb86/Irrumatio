class_name HealthBar
extends Control

## The local player's health, bottom left: a flat panel with a large number,
## a HEALTH label, the current knockback multiplier
## (PlayerHealth.knockback_multiplier) and a bar split into one-hit segments
## whose lost part fades out behind it. A quick red flash and small shake on
## damage; the bar turns red and pulses at low health. Owning peer only; it
## only shows PlayerHealth.current, which the server sets.

## Panel corner, from the bottom-left of the screen.
const PANEL_POS := Vector2(22, -80)
const PANEL_SIZE := Vector2(290, 58)
const NUMBER_SIZE := 38
const BAR_RECT := Rect2(92, 36, 182, 6)
const SEGMENT_GAP := 3.0
const TRACK_COLOR := Color(1.0, 1.0, 1.0, 0.12)
const GHOST_COLOR := Color(1.0, 1.0, 1.0, 0.45)
## The lost part waits this long, then drains at GHOST_SPEED health per second.
const GHOST_DELAY := 0.35
const GHOST_SPEED := 90.0
const SHAKE_TIME := 0.2
const SHAKE_PIXELS := 3.0
const FLASH_TIME := 0.35
const LOW_HEALTH := 30.0
const PULSE_SPEED := 6.0
## One bat hit's worth of health per segment.
const SEGMENTS := int(PlayerHealth.MAX_HEALTH / PlayerHealth.HIT_DAMAGE)

var _shown := -1.0
var _ghost := PlayerHealth.MAX_HEALTH
var _ghost_wait := 0.0
var _shake := 0.0
var _flash := 0.0
var _time := 0.0
var _number: Label
var _title: Label
var _knockback: Label


func _init() -> void:
	name = "HealthBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	material = HudStyle.glass_material()
	_number = HudStyle.label(NUMBER_SIZE, HudStyle.TEXT, HudStyle.SEMIBOLD)
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_number.size = Vector2(70, 46)
	add_child(_number)
	_title = HudStyle.caps(10)
	_title.text = "HEALTH"
	add_child(_title)
	_knockback = HudStyle.caps(10)
	_knockback.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_knockback.size = Vector2(120, 14)
	add_child(_knockback)


## Call once per frame.
func update(health: float, delta: float) -> void:
	_time += delta
	if not is_equal_approx(health, _shown):
		if _shown >= 0.0 and health < _shown:
			_shake = SHAKE_TIME
			_flash = FLASH_TIME
			_ghost_wait = GHOST_DELAY
		if health > _ghost:
			_ghost = health  # healed or respawned: nothing to drain
		_shown = health
		_number.text = str(ceili(health))
		_knockback.text = "KNOCKBACK ×%.1f" % PlayerHealth.knockback_multiplier(health)
	if _ghost_wait > 0.0:
		_ghost_wait -= delta
	else:
		_ghost = move_toward(_ghost, _shown, GHOST_SPEED * delta)
	_shake = maxf(_shake - delta, 0.0)
	_flash = maxf(_flash - delta, 0.0)
	var low := _shown <= LOW_HEALTH
	_number.add_theme_color_override("font_color", HudStyle.DANGER if low else HudStyle.TEXT)
	var multiplier_color := HudStyle.WARN if PlayerHealth.knockback_multiplier(_shown) > 1.5 else HudStyle.TEXT_DIM
	_knockback.add_theme_color_override("font_color", multiplier_color)
	var origin := _origin()
	_number.position = origin + Vector2(8, 5)
	_title.position = origin + Vector2(BAR_RECT.position.x, 14)
	_knockback.position = origin + Vector2(BAR_RECT.end.x - _knockback.size.x, 14)
	queue_redraw()


func _origin() -> Vector2:
	var shake := Vector2.ZERO
	if _shake > 0.0:
		var strength := SHAKE_PIXELS * _shake / SHAKE_TIME
		shake = Vector2(randf_range(-strength, strength), randf_range(-strength, strength))
	return Vector2(PANEL_POS.x, size.y + PANEL_POS.y) + shake


func _draw() -> void:
	var origin := _origin()
	var box := HudStyle.panel_box()
	if _flash > 0.0:
		box.bg_color = box.bg_color.lerp(Color(HudStyle.DANGER, 0.5), _flash / FLASH_TIME)
	box.draw(get_canvas_item(), Rect2(origin, PANEL_SIZE))
	var low := _shown <= LOW_HEALTH
	var accent := HudStyle.DANGER if low else HudStyle.ACCENT
	if low:
		accent.a = lerpf(0.4, 1.0, 0.5 + 0.5 * sin(_time * PULSE_SPEED))
	draw_rect(Rect2(origin, Vector2(2, PANEL_SIZE.y)), accent)  # left edge marker

	var fill := HudStyle.DANGER if low else HudStyle.TEXT
	var bar := Rect2(origin + BAR_RECT.position, BAR_RECT.size)
	var segment_width := (bar.size.x - SEGMENT_GAP * (SEGMENTS - 1)) / SEGMENTS
	var per_segment := PlayerHealth.MAX_HEALTH / SEGMENTS
	for i in SEGMENTS:
		var seg := Rect2(
			bar.position + Vector2(i * (segment_width + SEGMENT_GAP), 0), Vector2(segment_width, bar.size.y)
		)
		draw_rect(seg, TRACK_COLOR)
		var ghost_share := clampf((_ghost - i * per_segment) / per_segment, 0.0, 1.0)
		draw_rect(Rect2(seg.position, Vector2(seg.size.x * ghost_share, seg.size.y)), GHOST_COLOR)
		var share := clampf((_shown - i * per_segment) / per_segment, 0.0, 1.0)
		draw_rect(Rect2(seg.position, Vector2(seg.size.x * share, seg.size.y)), fill)
