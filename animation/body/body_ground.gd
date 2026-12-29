class_name BodyGround
extends RefCounted

## Feels for the ground under another player's figure, for its feet and its climbing.
## Visual only: asks the physics where the built pieces are and changes nothing.

const MASK := 8
## The ground is looked for from this far above a spot to this far below (metres).
const PROBE_UP := 0.2
const PROBE_DOWN := 0.5
## How far ahead (metres) tells whether the ground rises.
const AHEAD := 0.12
## This much up for each metre along is a full climb.
const STEEP := 0.6

var _player: Player


func _init(player: Player) -> void:
	_player = player


## How high the ground under `spot` is; where there is none in reach, `spot` itself
## less the reach, so nothing stands on air.
func under(spot: Vector3) -> float:
	var hit := _probe(spot)
	return (hit["position"] as Vector3).y if not hit.is_empty() else spot.y - PROBE_DOWN


## 0..1, how much the player runs uphill. Its velocity doesn't tell: on a ramp it stays flat.
func climb(feet: Vector3) -> float:
	var way := Vector3(_player.sync_velocity.x, 0.0, _player.sync_velocity.z)
	if way.length() < 0.5:
		return 0.0
	var here := _probe(feet)
	var there := _probe(feet + way.normalized() * AHEAD)
	if here.is_empty() or there.is_empty():
		return 0.0
	var rise := (there["position"] as Vector3).y - (here["position"] as Vector3).y
	return clampf(rise / AHEAD / STEEP, 0.0, 1.0)


func _probe(spot: Vector3) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(spot + Vector3.UP * PROBE_UP, spot + Vector3.DOWN * PROBE_DOWN, MASK)
	return _player.get_world_3d().direct_space_state.intersect_ray(ray)
