class_name BricksChip
extends CreditsChip

## Over the credits: how many bricks you have, the money for builds. Same panel
## as CreditsChip with a violet block for the coin, so the two are told apart by
## shape and colour. Owning peer only; it only shows the number it is told.

const BRICK := Color(0.72, 0.52, 1.0)
const BRICK_SIDE := Color(0.47, 0.27, 0.86)
const BRICK_SHADE := Color(0.29, 0.14, 0.58)
const GAP := 6.0
const HALF_WIDTH := 0.88  # of a hexagon standing on its point


## The sign for bricks everywhere: a block seen from a corner. `flash` (0..1) whitens it.
static func draw_brick(canvas: CanvasItem, centre: Vector2, radius: float, flash: float = 0.0) -> void:
	var x := radius * HALF_WIDTH
	var y := radius * 0.5
	var top := centre + Vector2(0, -radius)
	var bottom := centre + Vector2(0, radius)
	var left := centre + Vector2(-x, -y)
	var right := centre + Vector2(x, -y)
	var low_left := centre + Vector2(-x, y)
	var low_right := centre + Vector2(x, y)
	canvas.draw_colored_polygon([top, right, centre, left], BRICK.lerp(Color.WHITE, flash))
	canvas.draw_colored_polygon([left, centre, bottom, low_left], BRICK_SIDE.lerp(Color.WHITE, flash))
	canvas.draw_colored_polygon([centre, right, low_right, bottom], BRICK_SHADE.lerp(Color.WHITE, flash))


func _init() -> void:
	super()
	name = "BricksChip"


func _sign_color() -> Color:
	return BRICK


func _draw_sign(centre: Vector2, flash: float) -> void:
	draw_brick(self, centre, COIN_RADIUS, flash)


func _raised() -> float:
	return PANEL_SIZE.y + GAP
