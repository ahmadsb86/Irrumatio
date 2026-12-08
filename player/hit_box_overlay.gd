class_name HitBoxOverlay
extends Control

## Outline of the bat's hit rectangle (MeleeHitArea.screen_box) in the centre
## of the screen. Owning peer only; shown while the bat is held.

const COLOR := Color(1.0, 1.0, 1.0, 0.35)
const LINE_WIDTH := 1.5


func _init() -> void:
	name = "HitBoxOverlay"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)


func _draw() -> void:
	draw_rect(MeleeHitArea.screen_box(size), COLOR, false, LINE_WIDTH)
