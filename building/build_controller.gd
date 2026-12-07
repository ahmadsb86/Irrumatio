class_name BuildController
extends RefCounted

## Client-side build targeting for the player this peer controls: works out
## where a floor or ramp would go and drives the hologram preview.
## It never builds anything itself. player.gd sends the request to the server,
## and the server re-checks it (see request_floor / request_ramp).
##
## A placement is { pos: Vector3, dir: Vector3 (ramps only) }; an empty
## Dictionary means there is nothing to build off.

const FLOOR := "floor"
const RAMP := "ramp"

var player: Player
var build_ray: RayCast3D
var ground_cast: RayCast3D
var preview: BuildPreview
var last_build: String = FLOOR  # piece the build tool previews and builds


func _init(p_player: Player, p_build_ray: RayCast3D, p_ground_cast: RayCast3D) -> void:
	player = p_player
	build_ray = p_build_ray
	ground_cast = p_ground_cast
	preview = BuildPreview.new()
	player.add_child(preview)


## Call every physics frame. Shows the preview only while the build tool is held.
func update_preview(build_tool_equipped: bool) -> void:
	if not build_tool_equipped or not player.is_on_floor():
		preview.hide_all()
		return
	var p := compute_placement(last_build)
	if p.is_empty():
		preview.hide_all()
		return
	var yaw: float = ramp_yaw(p.dir) if last_build == RAMP else 0.0
	preview.show_piece(last_build, p.pos, yaw, is_placement_valid(p))


func hide_preview() -> void:
	preview.hide_all()


## The placement to request for this piece, or {} if it can't be built now.
func placement_to_build(kind: String) -> Dictionary:
	last_build = kind
	if not player.is_on_floor():
		return {}
	var p := compute_placement(kind)
	if p.is_empty() or not is_placement_valid(p):
		return {}
	return p


## Mirrors the server's checks so a white preview means the build will land.
func is_placement_valid(p: Dictionary) -> bool:
	return not player.is_buildable_at_location(p.pos) \
		and player.global_position.distance_to(p.pos) <= player.SERVER_REACH + 2.0


func compute_placement(kind: String) -> Dictionary:
	return compute_floor_placement() if kind == FLOOR else compute_ramp_placement()


func compute_floor_placement() -> Dictionary:
	if build_ray.is_colliding():
		var target := build_ray.get_collider() as Node3D
		if not target:
			return {}
		var diff := build_ray.get_collision_point() - target.global_position
		if target is Ramp:
			var pointing: Vector3 = (target as Ramp).get_pointing()
			if abs(diff.y) <= 0.5:
				return {"pos": target.global_position + pointing, "dir": Vector3.ZERO}
			return {"pos": target.global_position - pointing + Vector3.DOWN, "dir": Vector3.ZERO}
		if target is Floor:
			return {"pos": target.global_position + _snap_axis(diff), "dir": Vector3.ZERO}
		return {}

	var ground := _ground_piece()
	if ground is Floor:
		return {"pos": ground.global_position + _snapped_look_dir(), "dir": Vector3.ZERO}
	if ground is Ramp:
		var pointing: Vector3 = (ground as Ramp).get_pointing()
		if _snapped_look_dir().dot(pointing) >= 0:
			return {"pos": ground.global_position + pointing, "dir": Vector3.ZERO}
		return {"pos": ground.global_position - pointing + Vector3.DOWN, "dir": Vector3.ZERO}
	return {}


func compute_ramp_placement() -> Dictionary:
	if build_ray.is_colliding():
		var target := build_ray.get_collider() as Node3D
		if not target:
			return {}
		var diff := build_ray.get_collision_point() - target.global_position
		if target is Ramp:
			var pointing: Vector3 = (target as Ramp).get_pointing()
			if abs(diff.y) <= 0.5:
				return {"pos": target.global_position + pointing + Vector3.UP, "dir": pointing}
			return {"pos": target.global_position - pointing + Vector3.DOWN, "dir": pointing}
		if target is Floor:
			# Ramp sits above the floor tile, its foot on the edge being aimed at.
			return {"pos": target.global_position + Vector3.UP, "dir": -_snap_axis(diff)}
		return {}

	var ground := _ground_piece()
	if ground is Floor:
		var d := _snapped_look_dir()
		return {"pos": ground.global_position + Vector3.UP + d, "dir": d}
	if ground is Ramp:
		var pointing: Vector3 = (ground as Ramp).get_pointing()
		if _snapped_look_dir().dot(pointing) >= 0:
			return {"pos": ground.global_position + pointing + Vector3.UP, "dir": pointing}
		return {"pos": ground.global_position - pointing + Vector3.DOWN, "dir": pointing}
	return {}


## rotation.y a ramp gets for a pointing direction (inverse of Ramp.get_pointing()).
static func ramp_yaw(dir: Vector3) -> float:
	if dir.x > 0:
		return deg_to_rad(180)
	if dir.z > 0:
		return deg_to_rad(90)
	if dir.z < 0:
		return deg_to_rad(270)
	return 0.0


# The piece the player is standing on, if any.
func _ground_piece() -> Node3D:
	var last_collision: KinematicCollision3D = player.get_last_slide_collision()
	if last_collision:
		return last_collision.get_collider() as Node3D
	if ground_cast.is_colliding():
		return ground_cast.get_collider() as Node3D
	return null


# Horizontal look direction snapped to the nearest grid axis.
func _snapped_look_dir() -> Vector3:
	return _snap_axis(build_ray.to_global(build_ray.target_position) - build_ray.global_position)


# Snap a horizontal offset to the nearest grid axis.
static func _snap_axis(v: Vector3) -> Vector3:
	v.y = 0
	if abs(v.x) > abs(v.z):
		v.z = 0
	else:
		v.x = 0
	return v.normalized()
