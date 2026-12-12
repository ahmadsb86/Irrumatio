class_name AiNav
extends RefCounted

## The macro bot's walk graph: an exact copy of rl/nav.py for one player.
## A box of cells (WINDOW) around the cell under its feet; a cell holding a
## floor or a ramp is a node. Moves: floor to the floor beside it, or one layer
## down past an open edge (one way); floor and ramp at either ramp end; ramp to
## the ramp continuing it. Breadth-first search gives step counts. Runs on the
## AI's own machine only, never sends or receives RPCs.

const HALF := Vector3i(6, 3, 3)
const SIZE := Vector3i(13, 7, 7)
const STEPS := 24
const FAR := 255
const FEET_DROP := 0.5
const AXES: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
const UP := Vector3i(0, 1, 0)

## Window cell index (Vector3i, 0..SIZE-1) of world cell (0, 0, 0) is -origin.
var origin := Vector3i.ZERO
## World cell -> [kind, rdir] for pieces inside the window.
var cells: Dictionary = {}


static func base_cell(pos: Vector3) -> Vector3i:
	return Vector3i(roundi(pos.x), roundi(pos.y - FEET_DROP), roundi(pos.z))


## pieces: [[x, y, z, kind, rdir, ...], ...] (AiSenses.pieces).
static func around(pos: Vector3, pieces: Array) -> AiNav:
	var nav := AiNav.new()
	nav.origin = base_cell(pos) - HALF
	for piece: Array in pieces:
		var c := Vector3i(int(piece[0]), int(piece[1]), int(piece[2]))
		if nav.inside(c):
			nav.cells[c] = [int(piece[3]), int(piece[4])]
	return nav


func inside(c: Vector3i) -> bool:
	var i := c - origin
	return i.x >= 0 and i.y >= 0 and i.z >= 0 and i.x < SIZE.x and i.y < SIZE.y and i.z < SIZE.z


## Order of a cell in the window, for tie-breaks (rl/nav.py flattens x, y, z).
func flat(c: Vector3i) -> int:
	var i := c - origin
	return (i.x * SIZE.y + i.y) * SIZE.z + i.z


func has_any(c: Vector3i) -> bool:
	return cells.has(c)


## A floor a body can stand on: a ramp in the cell above fills that space
## (its wedge rises from this floor's level), so such a floor is no node.
func is_floor(c: Vector3i) -> bool:
	return cells.has(c) and int(cells[c][0]) == AiObs.KIND_FLOOR and not is_ramp(c + UP)


func is_ramp(c: Vector3i) -> bool:
	return cells.has(c) and int(cells[c][0]) == AiObs.KIND_RAMP


func ramp_dir(c: Vector3i) -> int:
	return int(cells[c][1]) if is_ramp(c) else -1


## [node (Vector3i world cell), on (bool)]: the piece under the feet, or a ramp
## in the cell above that.
func node_of(pos: Vector3) -> Array:
	var c := base_cell(pos)
	var here := inside(c) and has_any(c)
	if here:
		return [c, true]
	var up := c + UP
	if inside(c) and inside(up) and is_ramp(up):
		return [up, true]
	return [c, false]


## Nodes one move from c (forward), or one move to it (backward).
func neighbours(c: Vector3i, forward: bool) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if is_floor(c):
		for a: Vector3i in AXES:
			_add(out, c + a, is_floor(c + a))
			if forward:
				_add(out, c + a - UP, not has_any(c + a) and is_floor(c + a - UP))
			else:
				_add(out, c - a + UP, is_floor(c - a + UP) and not has_any(c + UP))
		for r in 4:
			var e: Vector3i = AXES[r]
			_add(out, c - e, ramp_dir(c - e) == r)
			_add(out, c + e + UP, ramp_dir(c + e + UP) == r)
	elif is_ramp(c):
		var r := ramp_dir(c)
		var e: Vector3i = AXES[r]
		_add(out, c + e, is_floor(c + e))
		_add(out, c - e - UP, is_floor(c - e - UP))
		_add(out, c + e + UP, ramp_dir(c + e + UP) == r)
		_add(out, c - e - UP, ramp_dir(c - e - UP) == r)
	return out


func _add(out: Array[Vector3i], c: Vector3i, ok: bool) -> void:
	if ok and inside(c) and not out.has(c):
		out.append(c)


## Moves from `start` to every node (world cell -> int), within STEPS.
func distances(start: Vector3i, forward: bool = true) -> Dictionary:
	var dist := {start: 0}
	var front: Array[Vector3i] = [start]
	for i in range(1, STEPS + 1):
		var nxt: Array[Vector3i] = []
		for c: Vector3i in front:
			for n: Vector3i in neighbours(c, forward):
				if not dist.has(n):
					dist[n] = i
					nxt.append(n)
		if nxt.is_empty():
			break
		front = nxt
	return dist


## Where a body stands on node c: the cell's x and z, at standing height.
func centre(c: Vector3i) -> Vector3:
	var y := float(c.y) + FEET_DROP - (0.5 if is_ramp(c) else 0.0)
	return Vector3(c.x, y, c.z)
