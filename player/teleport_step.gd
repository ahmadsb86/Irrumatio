class_name TeleportStep
extends RefCounted

## Teleports the local player when it presses the teleport key standing on a connected
## piece of its team, or over it in the air: at once, to the connected piece most in line
## with where it looks. Only the position changes, so height, speed, flight, facing and
## hops carry on. The key can go down early and be held: it takes the player through the
## first piece it comes over, once a press. Runs on the owning peer after each movement
## step, since that peer decides where its player is; it sends no RPCs, the synced
## position does the rest.

## Furthest from the tile's middle to arrive: the whole footprint is on it.
const MAX_OFFSET := 0.5 - GridBody.HALF_WIDTH

var player: Player
## This press of the key has already taken the player through a piece.
var _used := false


func _init(p_player: Player) -> void:
	player = p_player


## Call every physics frame, after movement.
func tick() -> void:
	if not player.movement.keys.key(PlayerInput.TELEPORT_KEY):
		_used = false
		return
	if _used or player.movement.respawn_left > 0.0 or player.player_input.blocked():
		return
	var world := TeleportWorld.of(player.get_tree())
	var cell := world.cell_under(player.global_position + Vector3.DOWN * GridBody.FEET_BELOW_ORIGIN)
	var team := SeedLayout.team_of(str(player.name).to_int())
	var look := TeleportRules.flat(-player.global_basis.z)
	var goal := world.destination(cell, team, look)
	if goal:
		_used = true
		_go(cell, goal.cell)
		world.hopped.emit(world.link_near(cell, goal.cell, team))


func _go(from: Vector3, to: Vector3) -> void:
	var offset := player.global_position - from
	offset.x = clampf(offset.x, -MAX_OFFSET, MAX_OFFSET)
	offset.z = clampf(offset.z, -MAX_OFFSET, MAX_OFFSET)
	player.global_position = to + offset
