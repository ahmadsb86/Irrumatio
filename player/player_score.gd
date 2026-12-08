class_name PlayerScore
extends RefCounted

## The scoring rule, as pure maths: a player scores by standing on the
## opponent's spawn floor. The server runs it on each player's synced position
## (player.gd _server_check_score); it never sends or receives RPCs.

## A floor's top is at its cell's y + 0.5 and a standing player's origin rests
## about 0.38 above the cell's y (measured in game). The window is generous because the server's copy of
## a remote player lags, but low enough that jumping over the floor doesn't score.
const STAND_MIN := 0.2
const STAND_MAX := 0.7
## Landing, not mid-jump: the vertical speed is near zero.
const MAX_VERTICAL_SPEED := 0.5


static func stands_on(floor_cell: Vector3, position: Vector3, vertical_speed: float) -> bool:
	var offset := position - floor_cell
	return (
		absf(offset.x) <= 0.5
		and absf(offset.z) <= 0.5
		and offset.y >= STAND_MIN
		and offset.y <= STAND_MAX
		and absf(vertical_speed) <= MAX_VERTICAL_SPEED
	)
