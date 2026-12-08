class_name ChargeBar
extends Control

## How charged the bat throw is, a small bar under the crosshair, shown only
## while right click is held. Owning peer only; it draws PlayerInput.charge().

const BAR_SIZE := Vector2(120, 8)
## Gap below the centre of the screen, as a share of the screen height
## (just under the hit-box corners).
const BELOW_CENTRE := 0.19
const BACK_COLOR := Color(0.0, 0.0, 0.0, 0.5)
const LOW_COLOR := Color(1.0, 0.85, 0.3)
const FULL_COLOR := Color(1.0, 0.35, 0.1)
const OUTLINE_COLOR := Color(1.0, 1.0, 1.0, 0.6)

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
	draw_rect(Rect2(origin, Vector2(BAR_SIZE.x * share, BAR_SIZE.y)), LOW_COLOR.lerp(FULL_COLOR, share))
	draw_rect(Rect2(origin, BAR_SIZE), OUTLINE_COLOR, false, 1.0)
