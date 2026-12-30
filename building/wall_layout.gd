class_name WallLayout
extends RefCounted

## The brown walls of the starting arena, which players run along (WallRun). Pure data,
## no networking: every peer has the same ones, and nobody can build, break or move them.
## They stand on the planes between the grid's cells, so they take no building spot, and
## are a little smaller than the cells they span, so floors slip under, over and past them.
## Five streaks, each one solid block 2 or 3 cells long and 1 tall.

const THICKNESS := 0.2
## Kept free at each end of a streak (metres), so 3 cells make a wall 2.7 long.
const END_GAP := 0.15
## Kept free above the floor below and below the floor above. Those floors' tops are 1 m
## apart and a floor is GridBody.SLAB thick, so this leaves a wall 0.7 tall in the middle.
const FLOOR_GAP := 0.1
## The spans of cell edges the streaks on the host's half stand on: one along the outside
## behind a mint, and a higher one further in. The far half has the same, turned half a
## circle about the middle, like the mints. A span's y is the top of the floors below it.
const HOST_SPANS: Array[AABB] = [
	AABB(Vector3(7.5, -1, 7.5), Vector3(3, 1, 0)),
	AABB(Vector3(5.5, 0, -2.5), Vector3(2, 1, 0)),
]
## Across the very middle, the highest: high enough to walk under from the lower floors.
const MIDDLE_SPAN := AABB(Vector3(11.5, 1, -1.5), Vector3(0, 1, 3))


## Every streak as one box (none in the dev runs on the old line, which replay without them).
static func streaks() -> Array[AABB]:
	var out: Array[AABB] = []
	if not SeedLayout.with_line:
		for span in HOST_SPANS:
			var box := fitted(span)
			out.append(box)
			out.append(turned(box))
		out.append(fitted(MIDDLE_SPAN))
	return out


## The wall that stands on a span of cell edges.
static func fitted(span: AABB) -> AABB:
	var way := along(span)
	var across := way.cross(Vector3.UP).abs()
	var low := span.position + way * END_GAP + Vector3.UP * FLOOR_GAP - across * THICKNESS * 0.5
	var high := span.end - way * END_GAP - Vector3.UP * (FLOOR_GAP + GridBody.SLAB) + across * THICKNESS * 0.5
	return AABB(low, high - low)


## The same box on the other team's half.
static func turned(box: AABB) -> AABB:
	var far := box.end
	return AABB(Vector3(SeedLayout.LINE_LENGTH - 1 - far.x, box.position.y, -far.z), box.size)


## The way a streak runs: +X or +Z.
static func along(box: AABB) -> Vector3:
	return Vector3.RIGHT if box.size.x > box.size.z else Vector3.BACK


## Where a streak `length` long (its ends a little short of the cells')
## crosses from one cell to the next, measured from its middle.
static func cell_edges(length: float) -> Array[float]:
	var out: Array[float] = []
	for i in range(1, roundi(length)):
		out.append(i - roundi(length) * 0.5)
	return out
