class_name TeleportStep
extends RefCounted

## Teleports the local player when its bat hits a connected piece of its team (the floor it
## stands on, which can't be broken): at once, to the connected piece most in line with where it
## looks, seen from above. Only the position changes, so speed, flight, facing and hops carry
## on, and so does height over the piece. A swing that hits a player never gets here
## (Player.perform_attack_attempt), nor do fists. Runs on the owning peer, since that peer
## decides where its player is; it sends no RPCs, the synced position does the rest.

## Furthest from the tile's middle to arrive: the whole footprint is on it.
const MAX_OFFSET := 0.5 - GridBody.HALF_WIDTH

var player: Player


func _init(p_player: Player) -> void:
	player = p_player


## A swing landed on the piece at `cell`. True when it took the player through a teleporter.
func hit(cell: Vector3) -> bool:
	if not player.has_bat:
		return false
	var world := TeleportWorld.of(player.get_tree())
	var team := SeedLayout.team_of(str(player.name).to_int())
	var goal := world.destination(cell, team, TeleportRules.flat(-player.global_basis.z))
	if goal == null:
		return false
	_go(cell, goal.cell)
	world.hopped.emit(world.link_near(cell, goal.cell, team))
	return true


func _go(from: Vector3, to: Vector3) -> void:
	var offset := player.global_position - from
	offset.x = clampf(offset.x, -MAX_OFFSET, MAX_OFFSET)
	offset.y = maxf(offset.y, GridBody.FEET_BELOW_ORIGIN)  # hit from below, it still comes out on top
	offset.z = clampf(offset.z, -MAX_OFFSET, MAX_OFFSET)
	player.global_position = to + offset
	player.movement.walk_off.stood(to, false)  # flying on from here, this is where it left
