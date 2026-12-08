class_name AiShaping
extends RefCounted

## Small checks behind the trainer's "shaping" rewards: standing close to a
## cliff, and looking at the opponent. Pure reads of the local scene (physics
## rays), no networking. Used by AiMatchStats on the AI's own peer.

## How close (metres) the body's edge may come to a drop before it counts.
const EDGE_MARGIN := 0.1
## The player's collision cylinder radius (player.tscn).
const BODY_RADIUS := 0.2
## How far down a probe looks for ground; deeper than this is a cliff.
const DROP_DEPTH := 1.5
## Probes start this far above the player's origin, which sits a little below
## the top of the floor it stands on (a ray starting inside a floor misses it).
const PROBE_LIFT := 0.6
const PROBES := 8
## Looking at the opponent: within this angle of the camera's aim (cos 20 deg).
const LOOK_COS := 0.94
const GROUND_MASK := 8


## True when the player stands within EDGE_MARGIN of a drop on any side.
static func near_edge(me: Player) -> bool:
	if not me.is_on_floor():
		return false
	var space := me.get_world_3d().direct_space_state
	var reach := BODY_RADIUS + EDGE_MARGIN
	var origin := me.global_position + Vector3.UP * PROBE_LIFT
	for i in PROBES:
		var angle := TAU * i / PROBES
		var top := origin + Vector3(cos(angle), 0.0, sin(angle)) * reach
		var query := PhysicsRayQueryParameters3D.create(
			top, top + Vector3.DOWN * (PROBE_LIFT + DROP_DEPTH), GROUND_MASK
		)
		if space.intersect_ray(query).is_empty():
			return true
	return false


## True when the camera aims at the opponent's eyes (and nothing blocks the view).
static func looking_at(me: Player, opponent: Player) -> bool:
	var to_them := opponent.camera.global_position - me.camera.global_position
	if to_them.length_squared() < 0.0001:
		return true
	var aim := -me.camera.global_basis.z
	return aim.dot(to_them.normalized()) >= LOOK_COS and AiSenses.can_see(me, opponent)
