class_name BuildController
extends RefCounted

## Client-side build targeting for the player this peer controls: the original
## rule-based placement (attempt_floor / attempt_ramp from the first version of
## the game, unchanged in behaviour).
## It never builds anything itself. player.gd sends the request to the server,
## and the server re-checks it (see request_floor / request_ramp).
##
## Placement returns { pos: Vector3, dir: Vector3 (ramps only) }, or {} when
## nothing should be built.

const FLOOR := "floor"
const RAMP := "ramp"

var player: Player
var build_ray: RayCast3D
var ground_cast: RayCast3D
var last_build: String = FLOOR  # piece the build tool's primary click builds


func _init(p_player: Player, p_build_ray: RayCast3D, p_ground_cast: RayCast3D) -> void:
	player = p_player
	build_ray = p_build_ray
	ground_cast = p_ground_cast


## The placement to request for this piece, or {} if nothing should be built.
func placement_to_build(kind: String) -> Dictionary:
	last_build = kind
	if not player.is_on_floor():
		return {}
	var p := floor_placement() if kind == FLOOR else ramp_placement()
	# The original code skipped a spawn position of (0, 0, 0) (a falsy Vector3).
	if p.is_empty() or p.pos == Vector3.ZERO or player.is_buildable_at_location(p.pos):
		return {}
	return p


## Original attempt_floor rules.
func floor_placement() -> Dictionary:
	if build_ray.is_colliding():
		var target := build_ray.get_collider() as Node3D
		if not target:
			return {}
		var diff := build_ray.get_collision_point() - target.global_position
		if target is Ramp:
			var pointing := (target as Ramp).get_pointing()
			if abs(diff.y) <= 0.5:
				return {"pos": target.global_position + pointing}
			return {"pos": target.global_position - pointing + Vector3.DOWN}
		if target is Floor:
			return {"pos": target.global_position + snap_axis(diff)}
		return {}

	var ground := _ground_piece()
	if ground is Floor:
		return {"pos": ground.global_position + snap_axis(_look_dir())}
	if ground is Ramp:
		var pointing := (ground as Ramp).get_pointing()
		if _flat_look_dir().dot(pointing) >= 0:
			return {"pos": ground.global_position + pointing}
		return {"pos": ground.global_position - pointing + Vector3.DOWN}
	return {}


## Original attempt_ramp rules.
func ramp_placement() -> Dictionary:
	if build_ray.is_colliding():
		var target := build_ray.get_collider() as Node3D
		if not target:
			return {}
		var diff := build_ray.get_collision_point() - target.global_position
		if target is Ramp:
			var pointing := (target as Ramp).get_pointing()
			if abs(diff.y) <= 0.5:
				return {"pos": target.global_position + pointing + Vector3.UP, "dir": pointing}
			return {"pos": target.global_position - pointing + Vector3.DOWN, "dir": pointing}
		if target is Floor:
			# Ramp sits above the floor tile, its foot on the edge being aimed at.
			return {"pos": target.global_position + Vector3.UP, "dir": -snap_axis(diff)}
		return {}

	var ground := _ground_piece()
	if ground is Floor:
		var d := snap_axis(_look_dir())
		return {"pos": ground.global_position + Vector3.UP + d, "dir": d}
	if ground is Ramp:
		var pointing := (ground as Ramp).get_pointing()
		if _flat_look_dir().dot(pointing) >= 0:
			return {"pos": ground.global_position + pointing + Vector3.UP, "dir": pointing}
		return {"pos": ground.global_position - pointing + Vector3.DOWN, "dir": pointing}
	return {}


## Snap a horizontal offset to the nearest grid axis (unit length).
static func snap_axis(v: Vector3) -> Vector3:
	v.y = 0
	if abs(v.x) > abs(v.z):
		v.z = 0
	else:
		v.x = 0
	return v.normalized()


# The piece the player is standing on, if any.
func _ground_piece() -> Node3D:
	var last_collision: KinematicCollision3D = player.get_last_slide_collision()
	if last_collision:
		return last_collision.get_collider() as Node3D
	if ground_cast.is_colliding():
		return ground_cast.get_collider() as Node3D
	return null


func _look_dir() -> Vector3:
	return (build_ray.to_global(build_ray.target_position) - build_ray.global_position).normalized()


# Look direction with the vertical part removed (not re-normalised, as originally).
func _flat_look_dir() -> Vector3:
	var d := _look_dir()
	d.y = 0
	return d
