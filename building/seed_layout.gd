class_name SeedLayout
extends RefCounted

## The starting arena every match loads with: the two spawn floors, at the
## ends of a straight line along +X, each in a row of flag floors across it, the mints
## beside it and one over its middle, with nothing in
## between (players build the way across themselves). The host spawns on the first, every other peer on
## the last. Pure data and maths, no networking: every peer derives the same
## layout and spawn from the peer id (node name).

## Cells from one spawn floor to the other, both included. Longer = a longer race.
## Odd, so that one cell is the very middle.
const LINE_LENGTH := 41
const LINE_Y := -1
## How high above its spawn floor a player appears, so it drops onto it.
const SPAWN_HEIGHT := 2.0
const HOST_PEER := 1
## A team's flag stands on this many floors at once, in a row across the arena with its
## spawn floor in the middle, one every FLAG_STEP cells (so 2 leaves one cell empty).
const FLAG_FLOORS := 5
const FLAG_STEP := 2
## The mints on the host's half; the far half has the same, turned half a circle
## about the middle, so both teams have equally far to go.
const HOST_MINTS: Array[Vector3] = [Vector3(9, LINE_Y, -5), Vector3(16, LINE_Y, 6)]
## One more in the very middle, a level above the spawns: whoever fights higher up there can
## drop onto it.
const CENTRE_MINT := Vector3(LINE_LENGTH / 2, LINE_Y + 1, 0)

## Dev runs only (the host + client smoke run): start with the old full line of
## floors between the spawns, so its scripted steps have ground to stand on.
static var with_line := false


## Registry format: cell -> "floor" (same as BuildWorld.registry).
static func pieces() -> Dictionary:
	if with_line:
		return line_pieces()
	var out := {}
	for team in MatchRules.TEAMS:
		for cell in flag_cells(team):
			out[cell] = PlacementRules.FLOOR
	for cell: Vector3 in mint_cells():
		out[cell] = PlacementRules.FLOOR
	return out


## Every mint (none in the dev runs on the old line).
static func mint_cells() -> Array[Vector3]:
	var out: Array[Vector3] = []
	if not with_line:
		for cell: Vector3 in HOST_MINTS:
			out.append(cell)
			out.append(Vector3(LINE_LENGTH - 1 - cell.x, cell.y, -cell.z))
		out.append(CENTRE_MINT)
	return out


## The whole line of floors from spawn to spawn (the old starting bridge).
static func line_pieces() -> Dictionary:
	var out: Dictionary = {}
	for i in LINE_LENGTH:
		out[line_cell(i)] = PlacementRules.FLOOR
	return out


static func line_cell(index: int) -> Vector3:
	return Vector3(index, LINE_Y, 0)


## True for a cell the starting arena occupies.
static func is_seed_cell(cell: Vector3) -> bool:
	if with_line:
		return cell.y == LINE_Y and cell.z == 0.0 and cell.x >= 0.0 and cell.x < LINE_LENGTH
	return is_fixed_cell(cell)


## True for the pieces nobody can break: the flag floors (a spawn is one) and the mints.
static func is_fixed_cell(cell: Vector3) -> bool:
	return is_flag_cell(cell) or mint_cells().has(cell)


## The spawn floor of a team (team_of), where it brings the other flag.
static func team_spawn_cell(team: int) -> Vector3:
	return line_cell(0 if team == 0 else LINE_LENGTH - 1)


## The floors a team's flag stands on while it is home (in the dev runs only its spawn floor).
static func flag_cells(team: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var each_side := 0 if with_line else FLAG_FLOORS / 2
	for i in range(-each_side, each_side + 1):
		out.append(team_spawn_cell(team) + Vector3(0, 0, i * FLAG_STEP))
	return out


## True for a flag floor of either team.
static func is_flag_cell(cell: Vector3) -> bool:
	return flag_cells(0).has(cell) or flag_cells(1).has(cell)


## The spawn floor of the peer with this id.
static func spawn_cell(peer_id: int) -> Vector3:
	return line_cell(0 if peer_id == HOST_PEER else LINE_LENGTH - 1)


## The other team's spawn floor: the other end of the line.
static func opponent_spawn_cell(peer_id: int) -> Vector3:
	return spawn_cell(HOST_PEER if peer_id != HOST_PEER else HOST_PEER + 1)


## The side a peer plays on: 0 for the host's end, 1 for everyone else's
## (with more than two players the joiners share the far end as a team).
static func team_of(peer_id: int) -> int:
	return 0 if peer_id == HOST_PEER else 1


static func same_team(peer_a: int, peer_b: int) -> bool:
	return team_of(peer_a) == team_of(peer_b)


static func is_spawn_cell(cell: Vector3) -> bool:
	return cell == line_cell(0) or cell == line_cell(LINE_LENGTH - 1)


static func spawn_position(peer_id: int) -> Vector3:
	return spawn_cell(peer_id) + Vector3(0, SPAWN_HEIGHT, 0)


## Yaw that faces along the line, toward the opponent's end.
static func spawn_yaw(peer_id: int) -> float:
	return -PI / 2 if peer_id == HOST_PEER else PI / 2
