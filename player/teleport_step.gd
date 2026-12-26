class_name TeleportStep
extends RefCounted

## Teleports the local player when it steps on a connected piece of its team:
## at once, to the connected piece most in line with where it looks. Only the
## position changes, so speed, flight, facing and hops carry on. It must leave the
## tile it arrived on before that one takes it anywhere, or it would bounce
## back. Runs on the owning peer after each movement step, since that peer
## decides where its player is; it sends no RPCs, the synced position does the rest.

## Feet this close (metres) to a floor's top stand on it.
const STAND_EPS := 0.02
## Furthest from the tile's middle to arrive: the whole footprint is on it.
const MAX_OFFSET := 0.5 - GridBody.HALF_WIDTH

var player: Player
## The floor last stood on, spent until the player leaves its column; null after that.
var _spent: Variant = null


func _init(p_player: Player) -> void:
	player = p_player


## Call every physics frame, after movement.
func tick() -> void:
	if player.movement.respawn_left > 0.0:
		return
	var column := TeleportRules.flat(player.global_position.round())
	var feet := player.global_position.y - GridBody.FEET_BELOW_ORIGIN
	var cell := Vector3(column.x, roundf(feet), column.y)
	if not player.movement.on_floor() or absf(feet - cell.y) > STAND_EPS:
		# In the air, or still held up by the ramp or ledge it comes down from.
		if _spent != null and TeleportRules.flat(_spent as Vector3) != column:
			_spent = null
		return
	if cell == _spent:
		return
	_spent = cell
	var world := TeleportWorld.of(player.get_tree())
	var team := SeedLayout.team_of(str(player.name).to_int())
	var look := TeleportRules.flat(-player.global_basis.z)
	var goal := world.destination(cell, team, look)
	if goal:
		_go(cell, goal.cell)
		world.hopped.emit(world.link_near(cell, goal.cell, team))


func _go(from: Vector3, to: Vector3) -> void:
	var offset := player.global_position - from
	offset.x = clampf(offset.x, -MAX_OFFSET, MAX_OFFSET)
	offset.z = clampf(offset.z, -MAX_OFFSET, MAX_OFFSET)
	player.global_position = to + offset
	_spent = to
