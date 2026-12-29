class_name HintDiagram
extends RefCounted

## Tiny line drawings of what a button does, for ToolHintPanel. What the button
## makes or moves is mint, everything around it dim white. Drawn with canvas
## calls, no text and no textures. Owning peer only.

enum Kind {
	LIGHT,
	HEAVY,
	BAT_THROW,
	FLOOR,
	RAMP,
	SMOKE_THROW,
	SMOKE_DROP,
	IMPULSE,
	REACH_CROSS,
	REACH_ORTHO,
	REACH_ZONE,
	LIFT,
	NEXT_KIND
}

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
const DASH_STEPS := 15
const CIRCLE_POINTS := 20

## The two edges of a floor tile seen in isometric: away to the right, and towards the viewer.
const TILE_AWAY := Vector2(16, -8)
const TILE_NEAR := Vector2(16, 8)
const RAMP_RISE := Vector2(0, -11)

const FIGURE_HEAD := 2.6
const GRID_CELLS := 5
const GRID_PITCH := 7
const GRID_CELL := Vector2(6, 6)
const GRID_CENTRE := Vector2i(2, 2)
const MARK_HALF := 5.5


## Draws `kind` with its top left corner at `at`. Call from the canvas item's _draw.
static func draw(canvas: CanvasItem, kind: Kind, at: Vector2) -> void:
	match kind:
		Kind.LIGHT, Kind.HEAVY, Kind.BAT_THROW:
			_draw_swing(canvas, kind, at)
		Kind.FLOOR, Kind.RAMP, Kind.LIFT:
			_draw_build(canvas, kind, at)
		Kind.SMOKE_THROW, Kind.SMOKE_DROP, Kind.IMPULSE:
			_draw_grenade(canvas, kind, at)
		Kind.REACH_CROSS, Kind.REACH_ORTHO, Kind.REACH_ZONE:
			_draw_reach(canvas, kind, at)
		Kind.NEXT_KIND:
			_draw_next_kind(canvas, at)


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
		_arrow(canvas, at + Vector2(51, 32), at + Vector2(51, 8), HudStyle.ACCENT)


static func _draw_grenade(canvas: CanvasItem, kind: Kind, at: Vector2) -> void:
	if kind == Kind.SMOKE_THROW:
		_dashed_arc(canvas, at + Vector2(3, 33), at + Vector2(16, -8), at + Vector2(34, 20))
		_cloud(canvas, at + Vector2(47, 26), 0.62)
	elif kind == Kind.SMOKE_DROP:
		_cloud(canvas, at + Vector2(32, 20), 1.0)
		_figure(canvas, at + Vector2(32, 20), 0.0, HudStyle.TEXT)
	else:
		var hit := at + Vector2(24, 35)
		_line(canvas, [at + Vector2(6, 37), at + Vector2(58, 37)], HudStyle.TEXT_DIM)
		_dashed_arc(canvas, at + Vector2(3, 16), at + Vector2(15, 4), hit + Vector2(-3, -7))
		for degrees: int in [-165, -125, -90, -15]:
			var ray := Vector2.from_angle(deg_to_rad(degrees))
			_line(canvas, [hit + ray * 4.0, hit + ray * 10.0], HudStyle.ACCENT)
		_figure(canvas, at + Vector2(39, 18), 0.7, HudStyle.TEXT)
		_arrow(canvas, at + Vector2(48, 20), at + Vector2(60, 8), HudStyle.ACCENT)


## Top-down grid: the piece in the middle, and the cells it connects to.
static func _draw_reach(canvas: CanvasItem, kind: Kind, at: Vector2) -> void:
	var side := GRID_CELLS * GRID_PITCH - (GRID_PITCH - GRID_CELL.x)
	var corner := at + ((SIZE - Vector2(side, side)) * 0.5).floor()
	for y in GRID_CELLS:
		for x in GRID_CELLS:
			var off := (Vector2i(x, y) - GRID_CENTRE).abs()
			var lit := off.x == off.y
			if kind == Kind.REACH_ORTHO:
				lit = off.x == 0 or off.y == 0
			elif kind == Kind.REACH_ZONE:
				lit = maxi(off.x, off.y) == 1
			var color := Color(HudStyle.ACCENT, 0.45) if lit else DIM_FILL
			if off == Vector2i.ZERO:
				color = HudStyle.ACCENT
			canvas.draw_rect(Rect2(corner + Vector2(x, y) * GRID_PITCH, GRID_CELL), color)


## The three mint kinds in a row, with an arrow looping from the last back to the first.
static func _draw_next_kind(canvas: CanvasItem, at: Vector2) -> void:
	var cross := at + Vector2(11, 14)
	var plus := at + Vector2(32, 14)
	var square := at + Vector2(53, 14)
	var diagonal := Vector2(MARK_HALF, MARK_HALF) * 0.9
	var mirrored := Vector2(diagonal.x, -diagonal.y)
	_line(canvas, [cross - diagonal, cross + diagonal], HudStyle.ACCENT, 2.0)
	_line(canvas, [cross - mirrored, cross + mirrored], HudStyle.ACCENT, 2.0)
	_line(canvas, [plus - Vector2(MARK_HALF, 0), plus + Vector2(MARK_HALF, 0)], HudStyle.TEXT_DIM)
	_line(canvas, [plus - Vector2(0, MARK_HALF), plus + Vector2(0, MARK_HALF)], HudStyle.TEXT_DIM)
	canvas.draw_rect(Rect2(square - Vector2(5, 5), Vector2(10, 10)), HudStyle.TEXT_DIM, false, LINE)
	_line(canvas, [at + Vector2(53, 25), at + Vector2(53, 33), at + Vector2(12, 33)], HudStyle.TEXT_DIM)
	_arrow(canvas, at + Vector2(11, 33), at + Vector2(11, 24), HudStyle.TEXT_DIM)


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


## A stick person centred on `centre`, tipped over by `lean` radians.
static func _figure(canvas: CanvasItem, centre: Vector2, lean: float, color: Color) -> void:
	var pose := Transform2D(lean, centre)
	canvas.draw_circle(pose * Vector2(0, -7), FIGURE_HEAD, color, true, -1.0, true)
	_line(canvas, pose * PackedVector2Array([Vector2(0, -4), Vector2(0, 3)]), color)
	_line(canvas, pose * PackedVector2Array([Vector2(-4, 1), Vector2(0, -3), Vector2(4, 1)]), color)
	_line(canvas, pose * PackedVector2Array([Vector2(-3, 9), Vector2(0, 3), Vector2(3, 9)]), color)


## A puffy cloud, about 46 x 34 px at `scale` 1. The puffs are merged so only the outer edge is drawn.
static func _cloud(canvas: CanvasItem, centre: Vector2, scale: float) -> void:
	var shape := _arc_points(centre, 12.0 * scale, 0.0, TAU)
	var puffs: Array[Vector3] = [
		Vector3(-13, 6, 9),
		Vector3(-10, -6, 8),
		Vector3(1, -9, 8),
		Vector3(11, -5, 8),
		Vector3(14, 6, 9),
		Vector3(0, 8, 9)
	]
	for puff in puffs:
		var circle := _arc_points(centre + Vector2(puff.x, puff.y) * scale, puff.z * scale, 0.0, TAU)
		shape = Geometry2D.merge_polygons(shape, circle)[0]
	canvas.draw_colored_polygon(shape, FILL)
	_outline(canvas, shape, HudStyle.ACCENT, LINE)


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
