class_name HitBoxOverlay
extends Control

## Corner brackets of the bat's hit rectangle (MeleeHitArea.screen_box) in the
## centre of the screen. Only the corners are drawn so the box doesn't hide
## what's in it. They turn red while an opponent is in reach (set_in_range).
## Owning peer only; shown while the bat is held.

const COLOR := Color(1.0, 1.0, 1.0, 0.35)
const IN_RANGE_COLOR := Color(1.0, 0.28, 0.34, 0.9)
## How fast the colour follows (per second, exponential).
const FADE_SPEED := 18.0
const LINE_WIDTH := 1.5
## Length of each corner arm, as a share of the box's shorter side.
const CORNER_SHARE := 0.2

## 0 = white, 1 = red; follows whether an opponent is in reach.
var heat := 0.0


func _init() -> void:
	name = "HitBoxOverlay"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)


## Call once per frame with whether a swing now would hit an opponent.
func set_in_range(in_range: bool, delta: float) -> void:
	var target := 1.0 if in_range else 0.0
	if is_equal_approx(heat, target):
		return
	heat = lerpf(heat, target, 1.0 - exp(-FADE_SPEED * delta))
	if absf(heat - target) < 0.01:
		heat = target
	queue_redraw()


func current_color() -> Color:
	return COLOR.lerp(IN_RANGE_COLOR, heat)


func _draw() -> void:
	var box := MeleeHitArea.screen_box(size)
	var arm := minf(box.size.x, box.size.y) * CORNER_SHARE
	var color := current_color()
	var corners: Array[Vector2] = [
		box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)
	]
	for corner in corners:
		# Each arm points from the corner toward the box's centre along one axis.
		var inward := (box.get_center() - corner).sign()
		draw_line(corner, corner + Vector2(inward.x * arm, 0.0), color, LINE_WIDTH)
		draw_line(corner, corner + Vector2(0.0, inward.y * arm), color, LINE_WIDTH)
