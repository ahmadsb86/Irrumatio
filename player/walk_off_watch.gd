class_name WalkOffWatch
extends RefCounted

## Server only: notices from a player's synced height that it walked off and is back where it
## stood (WalkOff, which the owning peer decides), so the server can hand out the bat and what was
## bought. It needs no RPC. A fall that leads to the spawn isn't one: respawning hands out its own.

## Nothing to stand on is this low. Well above where the owner turns back (RESPAWN_Y), so
## a few lost position updates don't hide a fall.
const BELOW_ALL := PlayerMovement.RESPAWN_Y * 0.5

var _low := false


## Call every physics tick. True once, when the player is up again.
func came_back(height: float, respawning: bool) -> bool:
	var was_low := _low
	_low = height < BELOW_ALL and not respawning
	return was_low and not _low and not respawning
