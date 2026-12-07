class_name BuildController
extends RefCounted

## Client-side build targeting for the player this peer controls.
## The build ray (same length as the attack ray) picks the closest spot it
## passes through where the original connection rules allow the piece
## (PlacementRules). Ramps always rise the way the player faces.
## It never builds anything itself. player.gd sends the request to the server,
## and the server re-checks it (see request_floor / request_ramp).
##
## Placement returns { pos: Vector3, dir: Vector3 (ramps only) }, or {} when
## nothing should be built.

const FLOOR := PlacementRules.FLOOR
const RAMP := PlacementRules.RAMP
## Seconds on the ground before building works. A bhop touches the ground for a
## single physics frame, so this blocks building mid-bhop but not after a landing.
const GROUND_TIME_TO_BUILD := 0.15

var player: Player
var build_ray: RayCast3D
var preview: BuildPreview
var last_build: String = FLOOR  # piece the build tool's primary click builds
var grounded_time := 0.0  # seconds the player has been standing on the ground


func _init(p_player: Player, p_build_ray: RayCast3D) -> void:
	player = p_player
	build_ray = p_build_ray
	preview = BuildPreview.new()
	player.add_child(preview)


## The placement to request for this piece, or {} if nothing should be built.
func placement_to_build(kind: String) -> Dictionary:
	last_build = kind
	return placement_for(kind)


## Where `kind` would go right now, without changing the selected piece.
func placement_for(kind: String) -> Dictionary:
	if not player.is_on_floor() or grounded_time < GROUND_TIME_TO_BUILD:
		return {}  # no building while airborne or mid-bhop
	var origin := build_ray.global_position
	var full := build_ray.to_global(build_ray.target_position) - origin
	var max_t := full.length()
	# Stop the ray at the first piece it touches, so nothing is built behind walls.
	if build_ray.is_colliding():
		max_t = minf(max_t, origin.distance_to(build_ray.get_collision_point()))
	return PlacementRules.find_placement(kind, origin, full.normalized(), max_t, facing(), player.building_registry)


## The grid axis the player's body faces (yaw only, so pitch never flips it).
func facing() -> Vector3:
	return PlacementRules.snap_axis(-player.global_transform.basis.z)


## Call every physics frame, after movement: tracks how long the player has stood still on the ground.
func tick(delta: float) -> void:
	grounded_time = grounded_time + delta if player.is_on_floor() else 0.0


## Call every physics frame: outline the last piece while the build tool is held.
func update_preview(build_tool_held: bool) -> void:
	if not build_tool_held:
		preview.hide_piece()
		return
	var p := placement_for(last_build)
	if p.is_empty():
		preview.hide_piece()
		return
	var yaw := PlacementRules.ramp_yaw(p.dir) if last_build == RAMP else 0.0
	preview.show_piece(last_build, p.pos, yaw)


## Kept for callers and tests that used the old name.
static func snap_axis(v: Vector3) -> Vector3:
	return PlacementRules.snap_axis(v)
