class_name ChargeBar
extends Control

## How charged the bat throw is, a thin mint line under the crosshair that turns
## white when full, shown only
## while right click is held. Owning peer only; it draws PlayerInput.charge().

const BAR_SIZE := Vector2(110, 3)
## Gap below the centre of the screen, as a share of the screen height
## (just under the hit-box corners).
const BELOW_CENTRE := 0.19
const BACK_COLOR := Color(1.0, 1.0, 1.0, 0.15)
const FILL_COLOR := HudStyle.ACCENT
const FULL_COLOR := HudStyle.TEXT
const TICK_COLOR := Color(1.0, 1.0, 1.0, 0.6)

var _shown := -1.0


func _init() -> void:
	name = "ChargeBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)


## Call once per frame with the charge (0..1), or a negative value when not charging.
func update(charge: float) -> void:
	visible = charge >= 0.0
	if visible and not is_equal_approx(charge, _shown):
		_shown = charge
		queue_redraw()


func _draw() -> void:
	var share := clampf(_shown, 0.0, 1.0)
	var origin := Vector2((size.x - BAR_SIZE.x) * 0.5, size.y * (0.5 + BELOW_CENTRE))
	draw_rect(Rect2(origin, BAR_SIZE), BACK_COLOR)
	var fill := FULL_COLOR if share >= 1.0 else FILL_COLOR
	draw_rect(Rect2(origin, Vector2(BAR_SIZE.x * share, BAR_SIZE.y)), fill)
	for x: float in [origin.x - 1.0, origin.x + BAR_SIZE.x]:  # end ticks frame the track
		draw_rect(Rect2(Vector2(x, origin.y - 2.0), Vector2(1.0, BAR_SIZE.y + 4.0)), TICK_COLOR)
