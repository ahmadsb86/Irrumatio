class_name HitBoxOverlay
extends Control

## Corner brackets of the bat's hit rectangle (MeleeHitArea.screen_box) in the
## centre of the screen. Only the corners are drawn so the box doesn't hide
## what's in it. Owning peer only; shown while the bat is held.

const COLOR := Color(1.0, 1.0, 1.0, 0.35)
const LINE_WIDTH := 1.5
## Length of each corner arm, as a share of the box's shorter side.
const CORNER_SHARE := 0.2


func _init() -> void:
	name = "HitBoxOverlay"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)


func _draw() -> void:
	var box := MeleeHitArea.screen_box(size)
	var arm := minf(box.size.x, box.size.y) * CORNER_SHARE
	var corners: Array[Vector2] = [
		box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)
	]
	for corner in corners:
		# Each arm points from the corner toward the box's centre along one axis.
		var inward := (box.get_center() - corner).sign()
		draw_line(corner, corner + Vector2(inward.x * arm, 0.0), COLOR, LINE_WIDTH)
		draw_line(corner, corner + Vector2(0.0, inward.y * arm), COLOR, LINE_WIDTH)
