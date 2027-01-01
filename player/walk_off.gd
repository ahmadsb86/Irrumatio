class_name WalkOff
extends RefCounted

## Where a player that falls below the arena goes (Haiqa, 2026-12-31): whoever just walks
## off comes back on the piece it last stood on, and only a player an enemy sent off goes
## to its spawn. Coming back changes nothing else: same health, flag, items and bricks, no
## spawn protection, so stepping off never pays. Runs on the owning peer, which moves its
## own player (like TeleportStep); it sends no RPCs. sim/cpp/movement.cpp has the same rules.
##   - An enemy's hit (bat, thrown bat, impulse) counts until the player stands again
##     once the push is over; its own impulse doesn't count.
##   - Is the piece gone, it goes to its spawn, unless it was the last to swing at it:
##     digging away one's own floor is walking off too, and leads to the nearest piece.

## Above the piece's cell (metres): a short drop onto it, also onto a ramp.
const RETURN_HEIGHT := 1.0
const NOWHERE := Vector3.INF

## An enemy's hit is behind this fall, if there is one.
var hit_off := false
## The piece last stood on.
var cell := NOWHERE
## The piece this player last swung at, until it stands on another one.
var swung_at := NOWHERE
var _hit_before_push := false


## On the ground, on the piece at `p_cell` (NOWHERE: on a wall). `settled`: no push is carrying it.
func stood(p_cell: Vector3, settled: bool) -> void:
	if settled:
		hit_off = false
	if p_cell != NOWHERE and p_cell != cell:
		cell = p_cell
		swung_at = NOWHERE


## A knockback arrived.
func pushed() -> void:
	_hit_before_push = hit_off
	hit_off = true


## That knockback was the player's own impulse grenade.
func pushed_itself() -> void:
	hit_off = _hit_before_push


## Starting a life on the spawn floor at `p_cell`.
func reset(p_cell: Vector3) -> void:
	hit_off = false
	cell = p_cell
	swung_at = NOWHERE


## The cell a fallen player comes back to, or NOWHERE for its spawn.
func way_back(registry: Dictionary) -> Vector3:
	if hit_off or cell == NOWHERE:
		return NOWHERE
	if registry.has(cell):
		return cell
	return _nearest(registry) if swung_at == cell else NOWHERE


# Ties go to the lowest x, then z, then y: the order of a registry is no rule.
func _nearest(registry: Dictionary) -> Vector3:
	var best := NOWHERE
	var best_distance := INF
	for at: Vector3 in registry:
		var distance := at.distance_squared_to(cell)
		if distance < best_distance or (distance == best_distance and _is_before(at, best)):
			best = at
			best_distance = distance
	return best


static func _is_before(a: Vector3, b: Vector3) -> bool:
	if a.x != b.x:
		return a.x < b.x
	return a.z < b.z if a.z != b.z else a.y < b.y
