class_name RemotePresence
extends RefCounted

## Hides another peer's player while it waits to respawn, and shows it again
## once its synced position is back at its spawn (or SHOW_TIMEOUT after the
## countdown, in case it never gets close). Body and collision both go, so
## nobody bumps into or hits a player that isn't there. Runs on peers that
## don't own the player; local only, never sends RPCs.

## A hidden player shows again once its synced position is this close (metres) to its spawn.
const SPAWN_NEAR := 1.0
const SHOW_TIMEOUT := 1.0

var _player: Player
## Seconds left of the respawn countdown while hidden (INF when shown).
var _hidden_left := INF
## The body's own collision layer, put back when it shows again.
var _layer := 0


func _init(player: Player) -> void:
	_player = player
	_layer = player.collision_layer


## The countdown (re)starts: hide for at least `seconds`.
func hide_for(seconds: float) -> void:
	_hidden_left = seconds
	_set_present(false)


## Hidden while it waits to respawn (AiSenses reads this).
func is_hidden() -> bool:
	return _hidden_left != INF


## Seconds left of the respawn countdown (0 when shown or overdue).
func respawn_left() -> float:
	return maxf(_hidden_left, 0.0) if is_hidden() else 0.0


func tick(delta: float) -> void:
	if _hidden_left == INF:
		return
	_hidden_left -= delta
	var spawn := SeedLayout.spawn_position(str(_player.name).to_int())
	var at_spawn := _player.sync_position.distance_to(spawn) < SPAWN_NEAR
	if (_hidden_left <= 0.0 and at_spawn) or _hidden_left < -SHOW_TIMEOUT:
		_hidden_left = INF
		_set_present(true)


func _set_present(present: bool) -> void:
	_player.body_mesh.visible = present
	_player.collision_layer = _layer if present else 0
