class_name WallLayout
extends RefCounted

## The brown walls of the starting arena, which players run along (WallRun). Pure data,
## no networking: every peer has the same ones, and nobody can build, break or move them.
## They stand on the lines between the grid's cells, so they take no building spot.
## Five streaks, each one solid block 2 or 3 cells long.

const HEIGHT := 1.5
const THICKNESS := 0.2
## The streaks on the host's half: one along the outside behind a mint, and a higher one
## further in. The far half has the same, turned half a circle about the middle, like the mints.
const HOST_STREAKS: Array[AABB] = [
	AABB(Vector3(7.5, -1.25, 7.4), Vector3(3, HEIGHT, THICKNESS)),
	AABB(Vector3(5.5, -0.5, -2.6), Vector3(2, HEIGHT, THICKNESS)),
]
## Across the very middle, the highest: high enough to walk under from the lowest floors.
const MIDDLE_STREAK := AABB(Vector3(11.4, 0.25, -1.5), Vector3(THICKNESS, HEIGHT, 3))


## Every streak as one box (none in the dev runs on the old line, which replay without them).
static func streaks() -> Array[AABB]:
	var out: Array[AABB] = []
	if not SeedLayout.with_line:
		for box in HOST_STREAKS:
			out.append(box)
			out.append(turned(box))
		out.append(MIDDLE_STREAK)
	return out


## The same box on the other team's half.
static func turned(box: AABB) -> AABB:
	var far := box.end
	return AABB(Vector3(SeedLayout.LINE_LENGTH - 1 - far.x, box.position.y, -far.z), box.size)


## The way a streak runs: +X or +Z.
static func along(box: AABB) -> Vector3:
	return Vector3.RIGHT if box.size.x > box.size.z else Vector3.BACK


## Where a streak `length` long crosses from one cell to the next, measured from its middle.
static func cell_edges(length: float) -> Array[float]:
	var out: Array[float] = []
	for i in range(1, roundi(length)):
		out.append(i - roundi(length) * 0.5)
	return out
