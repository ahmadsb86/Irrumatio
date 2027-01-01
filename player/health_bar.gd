class_name HealthBar
extends Control

## The local player's health, bottom left: a flat panel with a large number,
## the current knockback multiplier (PlayerHealth.knockback_multiplier) and a bar
## split into one-hit segments whose lost part fades out behind it. A quick red flash and small shake on
## damage; the bar turns red at low health, and the strip down the panel's left
## edge goes from mint to yellow to red. Owning peer only; it
## only shows PlayerHealth.current, which the server sets.

## Panel corner, from the bottom-left of the screen.
const PANEL_POS := Vector2(22, -80)
const PANEL_SIZE := Vector2(290, 58)
const NUMBER_SIZE := 38
const BAR_RECT := Rect2(92, 36, 182, 7)
const KNOCKBACK_SIZE := 13
const KNOCKBACK_TOP := 11.0
## Above this the knockback text turns amber.
const STRONG_KNOCKBACK := 1.5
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
## At this and below, the strip is yellow.
const HURT_HEALTH := 60.0
const STRIP_WIDTH := 3.0
## One bat hit's worth of health per segment; the last has what is left over.
const SEGMENTS := ceili(PlayerHealth.MAX_HEALTH / PlayerHealth.HIT_DAMAGE)

var _shown := -1.0
var _ghost := PlayerHealth.MAX_HEALTH
var _ghost_wait := 0.0
var _shake := 0.0
var _flash := 0.0
var _drawn_size := Vector2.ZERO
var _number: Label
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
	_knockback = HudStyle.small(KNOCKBACK_SIZE)
	add_child(_knockback)


## Call once per frame.
func update(health: float, delta: float) -> void:
	# Asked before they fade, so the frame that ends a shake still clears it.
	var busy := _shake > 0.0 or _flash > 0.0 or size != _drawn_size
	var ghost_was := _ghost
	if not is_equal_approx(health, _shown):
		if _shown >= 0.0 and health < _shown:
			_shake = SHAKE_TIME
			_flash = FLASH_TIME
			_ghost_wait = GHOST_DELAY
		if health > _ghost:
			_ghost = health  # healed or respawned: nothing to drain
		_shown = health
		busy = true
		_number.text = str(ceili(health))
		var knockback := PlayerHealth.knockback_multiplier(health)
		_knockback.text = "Knockback ×%.1f" % knockback
		var knockback_color := HudStyle.WARN if knockback > STRONG_KNOCKBACK else HudStyle.TEXT_DIM
		_knockback.add_theme_color_override("font_color", knockback_color)
	if _ghost_wait > 0.0:
		_ghost_wait -= delta
	else:
		_ghost = move_toward(_ghost, _shown, GHOST_SPEED * delta)
	_shake = maxf(_shake - delta, 0.0)
	_flash = maxf(_flash - delta, 0.0)
	if not busy and _shake <= 0.0 and _ghost == ghost_was:
		return
	_drawn_size = size
	var low := _shown <= LOW_HEALTH
	_number.add_theme_color_override("font_color", HudStyle.DANGER if low else HudStyle.TEXT)
	var origin := _origin()
	_number.position = origin + Vector2(8, 5)
	_knockback.position = origin + Vector2(BAR_RECT.position.x, KNOCKBACK_TOP)
	queue_redraw()


func _origin() -> Vector2:
	var shake := Vector2.ZERO
	if _shake > 0.0:
		var strength := SHAKE_PIXELS * _shake / SHAKE_TIME
		shake = Vector2(randf_range(-strength, strength), randf_range(-strength, strength))
	return Vector2(PANEL_POS.x, size.y + PANEL_POS.y) + shake


static func strip_color(health: float) -> Color:
	if health <= LOW_HEALTH:
		return HudStyle.DANGER
	return HudStyle.WARN if health <= HURT_HEALTH else HudStyle.ACCENT


func _draw() -> void:
	var origin := _origin()
	var box := HudStyle.panel_box()
	if _flash > 0.0:
		box.bg_color = box.bg_color.lerp(Color(HudStyle.DANGER, 0.5), _flash / FLASH_TIME)
	box.draw(get_canvas_item(), Rect2(origin, PANEL_SIZE))
	draw_rect(Rect2(origin, Vector2(STRIP_WIDTH, PANEL_SIZE.y)), strip_color(_shown))
	var low := _shown <= LOW_HEALTH

	var fill := HudStyle.DANGER if low else HudStyle.TEXT
	var bar := Rect2(origin + BAR_RECT.position, BAR_RECT.size)
	var per_health := (bar.size.x - SEGMENT_GAP * (SEGMENTS - 1)) / PlayerHealth.MAX_HEALTH
	for i in SEGMENTS:
		var from := i * PlayerHealth.HIT_DAMAGE
		var holds := minf(PlayerHealth.HIT_DAMAGE, PlayerHealth.MAX_HEALTH - from)
		var left := from * per_health + i * SEGMENT_GAP
		var seg := Rect2(bar.position + Vector2(left, 0), Vector2(holds * per_health, bar.size.y))
		draw_rect(seg, TRACK_COLOR)
		var ghost_share := clampf((_ghost - from) / holds, 0.0, 1.0)
		draw_rect(Rect2(seg.position, Vector2(seg.size.x * ghost_share, seg.size.y)), GHOST_COLOR)
		var share := clampf((_shown - from) / holds, 0.0, 1.0)
		draw_rect(Rect2(seg.position, Vector2(seg.size.x * share, seg.size.y)), fill)
