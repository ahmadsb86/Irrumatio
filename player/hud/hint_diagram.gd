class_name HintDiagram
extends RefCounted

## Tiny line drawings of what a button does, for ToolHintPanel. What the button
## makes or moves is mint, everything around it dim white. Drawn with canvas
## calls, no text and no textures. Owning peer only.

enum Kind { LIGHT, HEAVY, BAT_THROW, FLOOR, RAMP, THROW, PLACE, LIFT }

## Every drawing is made in this box and fits inside it.
const SIZE := Vector2(64, 40)
const LINE := 1.5
## Mint surfaces are see-through, so the outline carries the shape.
const FILL := Color(HudStyle.ACCENT, 0.28)
const DIM_FILL := Color(HudStyle.TEXT_DIM, 0.1)
const TRAIL := Color(HudStyle.ACCENT, 0.18)

const BAT_GRIP_HALF := 0.9
const BAT_TIP_HALF := 2.8
const ARROW_HEAD := 4.5
const ARROW_SPREAD := 0.65
const BALL_RADIUS := 5.0
const DASH_STEPS := 15
const CIRCLE_POINTS := 20

## The two edges of a floor tile seen in isometric: away to the right, and towards the viewer.
const TILE_AWAY := Vector2(16, -8)
const TILE_NEAR := Vector2(16, 8)
const RAMP_RISE := Vector2(0, -11)


## Draws `kind` with its top left corner at `at`. Call from the canvas item's _draw.
static func draw(canvas: CanvasItem, kind: Kind, at: Vector2) -> void:
	match kind:
		Kind.LIGHT, Kind.HEAVY, Kind.BAT_THROW:
			_draw_swing(canvas, kind, at)
		Kind.FLOOR, Kind.RAMP, Kind.PLACE, Kind.LIFT:
			_draw_build(canvas, kind, at)
		Kind.THROW:
			_draw_throw(canvas, at)


static func _draw_swing(canvas: CanvasItem, kind: Kind, at: Vector2) -> void:
	if kind == Kind.LIGHT:
		_bat(canvas, at + Vector2(5, 20), at + Vector2(39, 20))
		_arrow(canvas, at + Vector2(45, 20), at + Vector2(60, 20), HudStyle.TEXT_DIM)
	elif kind == Kind.HEAVY:
		var hands := at + Vector2(30, 34)
		var from := deg_to_rad(-170)
		var to := deg_to_rad(-28)
		var wedge := _arc_points(hands, 29.0, from, to)
		wedge.append_array(_arc_points(hands, 17.0, to, from))
		canvas.draw_colored_polygon(wedge, TRAIL)
		_line(canvas, _arc_points(hands, 29.0, from, to - 0.12), HudStyle.TEXT_DIM)
		_bat(canvas, hands, hands + Vector2.from_angle(to) * 29.0)
	else:
		_dashed_arc(canvas, at + Vector2(3, 35), at + Vector2(20, -4), at + Vector2(42, 13))
		_bat(canvas, at + Vector2(43, 9), at + Vector2(58, 25))


static func _draw_build(canvas: CanvasItem, kind: Kind, at: Vector2) -> void:
	if kind == Kind.FLOOR:
		var tile := at + Vector2(8, 24)
		_tile(canvas, tile, TILE_AWAY, false)
		_tile(canvas, tile + TILE_AWAY, TILE_AWAY, true)
	elif kind == Kind.RAMP:
		var tile := at + Vector2(8, 29)
		var low := tile + TILE_AWAY + TILE_NEAR
		var high := low + TILE_AWAY + RAMP_RISE
		_tile(canvas, tile, TILE_AWAY, false)
		# The upright and base under the ramp's near side are what make it read as sloped, not flat.
		_line(canvas, [low, low + TILE_AWAY, high], HudStyle.TEXT_DIM)
		_tile(canvas, tile + TILE_AWAY, TILE_AWAY + RAMP_RISE, true)
	else:
		_tile(canvas, at + Vector2(6, 30), TILE_AWAY, false)
		_tile(canvas, at + Vector2(6, 12), TILE_AWAY, true)
		var top := at + Vector2(51, 8)
		var bottom := at + Vector2(51, 32)
		if kind == Kind.LIFT:
			_arrow(canvas, bottom, top, HudStyle.ACCENT)
		else:
			_arrow(canvas, top, bottom, HudStyle.ACCENT)


## Any grenade: a ball on its way.
static func _draw_throw(canvas: CanvasItem, at: Vector2) -> void:
	var ball := at + Vector2(52, 20)
	_dashed_arc(canvas, at + Vector2(6, 35), at + Vector2(26, -10), ball + Vector2(-5, -6))
	canvas.draw_circle(ball, BALL_RADIUS, FILL)
	_outline(canvas, _arc_points(ball, BALL_RADIUS, 0.0, TAU), HudStyle.ACCENT, LINE)


## A tapered bat with a knob at the grip.
static func _bat(canvas: CanvasItem, grip: Vector2, tip: Vector2) -> void:
	var along := grip.direction_to(tip)
	var across := along.orthogonal()
	var body: PackedVector2Array = [
		grip + across * BAT_GRIP_HALF,
		grip.lerp(tip, 0.4) + across * BAT_GRIP_HALF,
		grip.lerp(tip, 0.65) + across * BAT_TIP_HALF,
		tip + across * BAT_TIP_HALF,
		tip + along * 1.2,
		tip - across * BAT_TIP_HALF,
		grip.lerp(tip, 0.65) - across * BAT_TIP_HALF,
		grip.lerp(tip, 0.4) - across * BAT_GRIP_HALF,
		grip - across * BAT_GRIP_HALF,
	]
	canvas.draw_colored_polygon(body, HudStyle.ACCENT)
	# Filled polygons have hard edges; a thin smoothed outline hides the steps.
	_outline(canvas, body, HudStyle.ACCENT, 0.5)
	_line(canvas, [grip - across * 2.2, grip + across * 2.2], HudStyle.ACCENT)


## A floor tile from its left corner; `away` is its edge going back, tilted up for a ramp.
static func _tile(canvas: CanvasItem, left: Vector2, away: Vector2, is_new: bool) -> void:
	var corners: PackedVector2Array = [left, left + away, left + away + TILE_NEAR, left + TILE_NEAR]
	canvas.draw_colored_polygon(corners, FILL if is_new else DIM_FILL)
	_outline(canvas, corners, HudStyle.ACCENT if is_new else HudStyle.TEXT_DIM, LINE)


## A dashed flight path; `bend` pulls the curve towards it (a quadratic curve is a parabola).
static func _dashed_arc(canvas: CanvasItem, from: Vector2, bend: Vector2, to: Vector2) -> void:
	for i in range(0, DASH_STEPS, 2):
		var points := PackedVector2Array()
		for step: int in [i, i + 1]:
			var t := float(step) / DASH_STEPS
			points.append(from.lerp(bend, t).lerp(bend.lerp(to, t), t))
		_line(canvas, points, HudStyle.TEXT_DIM)


static func _arrow(canvas: CanvasItem, from: Vector2, to: Vector2, color: Color) -> void:
	var back := to.direction_to(from) * ARROW_HEAD
	_line(canvas, [from, to], color)
	_line(canvas, [to + back.rotated(ARROW_SPREAD), to, to + back.rotated(-ARROW_SPREAD)], color)


static func _arc_points(centre: Vector2, radius: float, from: float, to: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in CIRCLE_POINTS + 1:
		points.append(centre + Vector2.from_angle(lerpf(from, to, float(i) / CIRCLE_POINTS)) * radius)
	return points


static func _outline(canvas: CanvasItem, corners: PackedVector2Array, color: Color, width: float) -> void:
	var closed := corners.duplicate()
	closed.append(corners[0])
	_line(canvas, closed, color, width)


static func _line(canvas: CanvasItem, points: PackedVector2Array, color: Color, width: float = LINE) -> void:
	canvas.draw_polyline(points, color, width, true)
