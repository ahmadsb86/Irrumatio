class_name ChargeBar
extends Control

## How charged the bat throw is, a thin mint line under the crosshair that turns
## white when full, thicker for a moment as it gets there. Shown only while right
## click is held. Owning peer only; it draws PlayerInput.charge().

const BAR_SIZE := Vector2(110, 3)
## Gap below the centre of the screen, as a share of the screen height
## (just under the hit-box corners).
const BELOW_CENTRE := 0.19
const BACK_COLOR := Color(1.0, 1.0, 1.0, 0.15)
const FILL_COLOR := HudStyle.ACCENT
const FULL_COLOR := HudStyle.TEXT
const TICK_COLOR := Color(1.0, 1.0, 1.0, 0.6)
## Pixels the line gains as the charge becomes full, and the seconds it takes to settle back.
const FULL_THICKER := 3.0
const FULL_TIME := 0.22

var _shown := -1.0
## Seconds since the charge became full.
var _full_age := INF


func _init() -> void:
	name = "ChargeBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)
	set_process(false)


## Call once per frame with the charge (0..1), or a negative value when not charging.
func update(charge: float) -> void:
	visible = charge >= 0.0
	if not visible:
		_shown = -1.0  # the next charge starts anew
	elif not is_equal_approx(charge, _shown):
		if charge >= 1.0:
			_full_age = 0.0
			set_process(true)
		_shown = charge
		queue_redraw()


# Runs only while the line settles after filling up.
func _process(delta: float) -> void:
	_full_age += delta
	set_process(_full_age < FULL_TIME)
	queue_redraw()


## How much thicker than usual the line is now, in pixels.
func thicker() -> float:
	return FULL_THICKER * (1.0 - FeelEase.out_cubic(_full_age / FULL_TIME)) if _shown >= 1.0 else 0.0


func _draw() -> void:
	var share := clampf(_shown, 0.0, 1.0)
	var origin := Vector2((size.x - BAR_SIZE.x) * 0.5, size.y * (0.5 + BELOW_CENTRE))
	draw_rect(Rect2(origin, BAR_SIZE), BACK_COLOR)
	var fill := FULL_COLOR if share >= 1.0 else FILL_COLOR
	var line := Rect2(origin, Vector2(BAR_SIZE.x * share, BAR_SIZE.y))
	draw_rect(line.grow_individual(0.0, thicker() * 0.5, 0.0, thicker() * 0.5), fill)
	for x: float in [origin.x - 1.0, origin.x + BAR_SIZE.x]:  # end ticks frame the track
		draw_rect(Rect2(Vector2(x, origin.y - 2.0), Vector2(1.0, BAR_SIZE.y + 4.0)), TICK_COLOR)
