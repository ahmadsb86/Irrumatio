class_name BuyHeader
extends Control

## Top strip of the buy screen: the credits balance on the left, a thin line
## under it, and while waiting to respawn the seconds left on the right, with
## the line draining in mint. Owning peer only; it draws what it is given.

## Sizes in design units; `_unit` turns them into pixels.
const NUMBER_SIZE := 40.0
const GLYPH_RADIUS := 12.0
const GLYPH_GAP := 12.0
const LINE_HEIGHT := 2.0
const LINE_COLOR := Color(1.0, 1.0, 1.0, 0.16)
const FLASH_TIME := 0.35

var _unit := 1.0
var _credits := 0
var _respawn_left := 0.0
## What this countdown started at: what a full line stands for.
var _respawn_total := 0.0
var _flash := 0.0
var _flash_tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Places the strip; the line runs along its bottom edge.
func place(rect: Rect2, unit: float) -> void:
	position = rect.position
	size = rect.size
	_unit = unit
	queue_redraw()


## `flash` lights the number up in mint for a moment.
func set_credits(credits: int, flash: bool) -> void:
	_credits = credits
	if _flash_tween:
		_flash_tween.kill()
	_set_flash(0.0)
	if flash:
		_flash_tween = create_tween()
		_flash_tween.tween_method(_set_flash, 1.0, 0.0, FLASH_TIME)


## Seconds until the respawn, 0 when not waiting.
func set_respawn_left(left: float) -> void:
	if left == _respawn_left:
		return
	if left > _respawn_left:
		_respawn_total = left  # a new countdown, or one started over
	_respawn_left = left
	queue_redraw()


func _draw() -> void:
	var line_height := maxf(1.0, roundf(LINE_HEIGHT * _unit))
	var middle := (size.y - line_height) * 0.5
	var radius := GLYPH_RADIUS * _unit
	CreditsChip.draw_coin(self, Vector2(radius, middle), radius)
	var number_left := radius * 2.0 + GLYPH_GAP * _unit
	_draw_number(str(_credits), number_left, middle, HudStyle.TEXT.lerp(HudStyle.ACCENT, _flash))
	var thin := maxf(1.0, roundf(line_height * 0.5))
	draw_rect(Rect2(0.0, size.y - thin, size.x, thin), LINE_COLOR)
	if _respawn_left <= 0.0:
		return
	var share := _respawn_left / _respawn_total
	draw_rect(Rect2(0.0, size.y - line_height, size.x * share, line_height), HudStyle.ACCENT)
	var seconds := str(ceili(_respawn_left))
	var width := HudStyle.display_font().get_string_size(seconds, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size()).x
	_draw_number(seconds, size.x - width, middle, HudStyle.ACCENT)


func _draw_number(text: String, left: float, middle: float, color: Color) -> void:
	var at := Vector2(left, middle + _font_size() * BuyCard.HALF_CAPITAL).round()
	draw_string(HudStyle.display_font(), at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size(), color)


func _font_size() -> int:
	return roundi(NUMBER_SIZE * _unit)


func _set_flash(value: float) -> void:
	_flash = value
	queue_redraw()
