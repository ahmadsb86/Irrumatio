class_name HealthBar
extends Control

## The local player's health, bottom left: the KayKit Dummy's head, the health
## number, a bar whose lost part drains away behind it, and how much further
## hits now knock you (PlayerHealth.knockback_multiplier). The panel shakes and
## flashes on damage and pulses at low health. Owning peer only; it only shows
## PlayerHealth.current, which the server sets.

const PORTRAIT_MODEL := preload("res://Assets/Characters/Dummy.glb")
## Panel corner, from the bottom-left of the screen.
const PANEL_POS := Vector2(22, -94)
const PANEL_SIZE := Vector2(330, 72)
const PORTRAIT_SIZE := 56.0
const BAR_RECT := Rect2(76, 42, 240, 14)
const BACK_COLOR := Color(0.0, 0.0, 0.0, 0.55)
const FULL_COLOR := Color(0.3, 0.9, 0.4)
const EMPTY_COLOR := Color(0.95, 0.2, 0.15)
const GHOST_COLOR := Color(1.0, 0.92, 0.75, 0.85)
## The lost part waits this long, then drains at GHOST_SPEED health per second.
const GHOST_DELAY := 0.35
const GHOST_SPEED := 90.0
const SHAKE_TIME := 0.25
const SHAKE_PIXELS := 6.0
const FLASH_TIME := 0.3
const LOW_HEALTH := 30.0
const PULSE_SPEED := 6.0
## Ticks split the bar into one bat hit's worth each.
const SEGMENTS := int(PlayerHealth.MAX_HEALTH / PlayerHealth.HIT_DAMAGE)

var _shown := -1.0
var _ghost := PlayerHealth.MAX_HEALTH
var _ghost_wait := 0.0
var _shake := 0.0
var _flash := 0.0
var _time := 0.0
var _portrait: Texture2D
var _number: Label
var _detail: Label


func _init() -> void:
	name = "HealthBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_portrait = IconRenderer.render(self, PORTRAIT_MODEL, 128, 20.0, -5.0, 0.42)
	_number = HudStyle.label(26, HudStyle.TEXT)
	add_child(_number)
	_detail = HudStyle.label(12, HudStyle.TEXT_DIM)
	add_child(_detail)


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
		var multiplier := PlayerHealth.knockback_multiplier(health)
		_detail.text = "/ %d      knockback x%.1f" % [PlayerHealth.MAX_HEALTH, multiplier]
	if _ghost_wait > 0.0:
		_ghost_wait -= delta
	else:
		_ghost = move_toward(_ghost, _shown, GHOST_SPEED * delta)
	_shake = maxf(_shake - delta, 0.0)
	_flash = maxf(_flash - delta, 0.0)
	var origin := _origin()
	_number.position = origin + Vector2(BAR_RECT.position.x, 2)
	_detail.position = origin + Vector2(BAR_RECT.position.x + 46, 14)
	queue_redraw()


func _origin() -> Vector2:
	var shake := Vector2.ZERO
	if _shake > 0.0:
		var strength := SHAKE_PIXELS * _shake / SHAKE_TIME
		shake = Vector2(randf_range(-strength, strength), randf_range(-strength, strength))
	return Vector2(PANEL_POS.x, size.y + PANEL_POS.y) + shake


func _draw() -> void:
	var origin := _origin()
	var share := clampf(_shown / PlayerHealth.MAX_HEALTH, 0.0, 1.0)
	var low := _shown <= LOW_HEALTH
	var pulse := 0.5 + 0.5 * sin(_time * PULSE_SPEED) if low else 0.0
	var border := HudStyle.PANEL_BORDER
	if low:
		border = Color(HudStyle.DANGER, lerpf(0.25, 0.9, pulse))
	HudStyle.panel_box(border).draw(get_canvas_item(), Rect2(origin, PANEL_SIZE))

	var portrait_pos := origin + Vector2(10, (PANEL_SIZE.y - PORTRAIT_SIZE) * 0.5)
	var portrait_rect := Rect2(portrait_pos, Vector2.ONE * PORTRAIT_SIZE)
	draw_rect(portrait_rect, Color(1, 1, 1, 0.06))
	var tint := Color.WHITE.lerp(HudStyle.DANGER, _flash / FLASH_TIME)
	draw_texture_rect(_portrait, portrait_rect, false, tint)

	var bar := Rect2(origin + BAR_RECT.position, BAR_RECT.size)
	draw_rect(bar, BACK_COLOR)
	var ghost_share := clampf(_ghost / PlayerHealth.MAX_HEALTH, 0.0, 1.0)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ghost_share, bar.size.y)), GHOST_COLOR)
	var fill := EMPTY_COLOR.lerp(FULL_COLOR, share)
	if low:
		fill = fill.lerp(Color.WHITE, pulse * 0.25)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), fill)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y * 0.4)), Color(1, 1, 1, 0.18))
	for i in range(1, SEGMENTS):
		var x := bar.position.x + bar.size.x * float(i) / SEGMENTS
		draw_line(Vector2(x, bar.position.y), Vector2(x, bar.end.y), Color(0, 0, 0, 0.45), 2.0)
	if _flash > 0.0:
		draw_rect(bar, Color(1, 1, 1, 0.5 * _flash / FLASH_TIME))
	draw_rect(bar, Color(1, 1, 1, 0.25), false, 1.0)
