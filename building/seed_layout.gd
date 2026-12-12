class_name SeedLayout
extends RefCounted

## The starting arena every match loads with: one straight line of floors along
## +X. The two end floors are the players' spawn floors (the host spawns on the
## first, every other peer on the last). Pure data and maths, no networking:
## every peer derives the same layout and spawn from the peer id (node name).

## Floors in the line, spawn floors included. Longer = a longer race.
const LINE_LENGTH := 24
const LINE_Y := -1
## How high above its spawn floor a player appears, so it drops onto it.
const SPAWN_HEIGHT := 2.0
const HOST_PEER := 1


## Registry format: cell -> "floor" (same as BuildWorld.registry).
static func pieces() -> Dictionary:
	var out: Dictionary = {}
	for i in LINE_LENGTH:
		out[line_cell(i)] = PlacementRules.FLOOR
	return out


static func line_cell(index: int) -> Vector3:
	return Vector3(index, LINE_Y, 0)


## True for a cell the starting line occupies (not counted against the build quota).
static func is_line_cell(cell: Vector3) -> bool:
	return cell.y == LINE_Y and cell.z == 0.0 and cell.x >= 0.0 and cell.x < LINE_LENGTH


## The spawn floor of the peer with this id.
static func spawn_cell(peer_id: int) -> Vector3:
	return line_cell(0 if peer_id == HOST_PEER else LINE_LENGTH - 1)


## The floor a peer must land on to score: the other end of the line.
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
