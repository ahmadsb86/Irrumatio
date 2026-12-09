class_name SlamRule
extends RefCounted

## The slam rule, decided by the server the moment a hit lands: look along the
## knockback's horizontal direction for as far as the push carries the player
## while it overrides their control. If any built piece is in the way, the hit
## deals SLAM_DAMAGE on top of its own damage.
##
## This is an exact copy of the simulator's rule (sim/combat.py `slams`, ray
## maths from sim/rays.py `piece_hit`), so round trips match on slams. Change
## both together. Pure maths, no nodes and no RPCs; player.gd calls it.

## Extra damage when a hit's knockback is blocked by a build (sim SLAM_DAMAGE).
const SLAM_DAMAGE := 20.0
## The player's CylinderShape3D radius (player.tscn).
const PLAYER_RADIUS := 0.2
## Heights (from the body's origin) of the rays: near the bottom, the middle
## and near the top of the collision cylinder, which spans -0.376..0.224.
## All are above the feet, so the floor under the player never counts.
const RAY_HEIGHTS: Array[float] = [-0.3, -0.076, 0.15]
## A floor piece is a slab whose top is at its cell's y (floor.tscn).
const FLOOR_THICKNESS := 0.1
const PARALLEL_EPSILON := 1e-12

const R_HALF := 0.70710678118654752


## True when a push of `push` (the final knockback velocity) on a player at
## `target_pos` (body origin) would carry them into a piece of `registry`.
static func slams(target_pos: Vector3, push: Vector3, registry: Dictionary) -> bool:
	var flat := Vector3(push.x, 0.0, push.z)
	var speed := flat.length()
	if speed <= 0.0:
		return false
	var direction := flat / speed
	var reach := speed * PlayerMovement.KNOCKBACK_TIME + PLAYER_RADIUS
	for dy: float in RAY_HEIGHTS:
		var origin := target_pos + Vector3(0.0, dy, 0.0)
		for cell: Vector3 in registry:
			if piece_ray(String(registry[cell]), cell, origin, direction) <= reach:
				return true
	return false


## Distance along the ray to the piece (`type` is a registry value), INF on a
## miss. A ray starting inside the piece hits its far side, like Godot's
## hit_back_faces. Floors are boxes; ramps are slanted slabs (sim/rays.py).
static func piece_ray(type: String, cell: Vector3, origin: Vector3, direction: Vector3) -> float:
	var data := type.split(":")
	var is_ramp := data[0] == PlacementRules.RAMP
	var e := PlacementRules.parse_dir(data[1]) if is_ramp and data.size() > 1 else Vector3.ZERO
	var u := Vector3(e.x, 0.0, e.z) if is_ramp else Vector3(1.0, 0.0, 0.0)
	var w := Vector3(-e.z, 0.0, e.x) if is_ramp else Vector3(0.0, 0.0, 1.0)
	var top := Vector3(-e.x * R_HALF, R_HALF, -e.z * R_HALF) if is_ramp else Vector3.UP
	var top_off := -0.5 * R_HALF if is_ramp else 0.0
	var bottom_off := (0.5 + FLOOR_THICKNESS) * R_HALF if is_ramp else FLOOR_THICKNESS
	var normals: Array[Vector3] = [u, -u, w, -w, top, -top]
	var offsets: Array[float] = [0.5, 0.5, 0.5, 0.5, top_off, bottom_off]
	var o := origin - cell
	var t_enter := -INF
	var t_exit := INF
	var parallel_out := false
	var inside := true
	for i in normals.size():
		var no := normals[i].dot(o) - offsets[i]  # > 0: outside this plane
		var nd := normals[i].dot(direction)
		var parallel := absf(nd) < PARALLEL_EPSILON
		var t := -no / (PARALLEL_EPSILON if parallel else nd)
		if nd < 0.0:
			t_enter = maxf(t_enter, t)
		elif not parallel:
			t_exit = minf(t_exit, t)
		if no > 0.0:
			inside = false
			if parallel:
				parallel_out = true
	if inside:
		return t_exit
	if t_enter <= t_exit and t_enter >= 0.0 and not parallel_out:
		return t_enter
	return INF
