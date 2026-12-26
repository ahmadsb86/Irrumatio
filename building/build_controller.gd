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
## Building needs the ground (and GROUND_TIME_TO_BUILD on it) only while this
## is true. Off for now: players build mid-air too.
const BUILD_NEEDS_GROUND := false
## Seconds on the ground before building works (when BUILD_NEEDS_GROUND). A
## bhop touches the ground for a single physics frame, so this blocks building
## mid-bhop but not after a landing.
const GROUND_TIME_TO_BUILD := 0.15
## While a build button is held, the next piece needs the player to have moved
## this far (metres) or turned this much (degrees) since the last piece. Without
## it, each new piece moves the preview on to the next free cell and one click
## chains into a whole field of pieces.
const DRAG_MOVE := 0.4
const DRAG_TURN_DEG := 10.0

var player: Player
var build_ray: RayCast3D
var preview: BuildPreview
var last_build: String = FLOOR  # piece the build tool's primary click builds
var grounded_time := 0.0  # seconds the player has been standing on the ground
## What the preview found this physics frame ({} when nothing). Drag-building
## reuses it, so holding the button adds no placement search of its own.
var current: Dictionary = {}
## Cell last sent to the server while the build button is held. A held button
## only sends again once the target moves to another cell.
var _sent_cell: Variant = null
## Build ray (camera) transform when the last piece was requested.
var _sent_eye := Transform3D()


func _init(p_player: Player, p_build_ray: RayCast3D) -> void:
	player = p_player
	build_ray = p_build_ray
	build_ray.target_position = Vector3(0, 0, -PlacementRules.BUILD_REACH)
	preview = BuildPreview.new()
	player.add_child(preview)


## The placement to request for this piece, or {} if nothing should be built.
func placement_to_build(kind: String) -> Dictionary:
	last_build = kind
	var p := placement_for(kind)
	_sent_cell = p.get("pos")
	_sent_eye = build_ray.global_transform
	return p


## Where `kind` would go right now, without changing the selected piece.
func placement_for(kind: String) -> Dictionary:
	if BUILD_NEEDS_GROUND and (not player.movement.on_floor() or grounded_time < GROUND_TIME_TO_BUILD):
		return {}  # no building while airborne or mid-bhop
	var origin := build_ray.global_position
	var full := build_ray.to_global(build_ray.target_position) - origin
	var max_t := full.length()
	# Stop the ray at the first piece it touches, so nothing is built behind walls.
	if build_ray.is_colliding():
		max_t = minf(max_t, origin.distance_to(build_ray.get_collision_point()))
	var p := PlacementRules.find_placement(kind, origin, full.normalized(), max_t, facing(), player.building_registry)
	# Checked apart from the connection rules on purpose: the rules allow a ramp
	# continuing down behind you, and holding the button on a fresh ramp would
	# then drop one there and sandwich you between the two.
	if kind == RAMP and not p.is_empty() and PlacementRules.ramp_behind(p.pos, player.global_position, facing()):
		return {}
	if kind == RAMP and not p.is_empty() and TeleportWorld.of(player.get_tree()).would_bury(p.pos):
		return {}
	return p


## The grid axis the player's body faces (yaw only, so pitch never flips it).
func facing() -> Vector3:
	return PlacementRules.snap_axis(-player.global_transform.basis.z)


## Call every physics frame, after movement: tracks how long the player has stood still on the ground.
func tick(delta: float) -> void:
	grounded_time = grounded_time + delta if player.movement.on_floor() else 0.0


## Call every physics frame: outline the last piece while the build tool is held.
func update_preview(build_tool_held: bool) -> void:
	current = {}
	if not build_tool_held:
		preview.hide_piece()
		return
	var p := placement_for(last_build)
	current = p
	if p.is_empty():
		preview.hide_piece()
		return
	var yaw := PlacementRules.ramp_yaw(p.dir) if last_build == RAMP else 0.0
	preview.show_piece(last_build, p.pos, yaw)


## Call every physics frame, after update_preview: the piece to build now
## because a build button is still held, the player moved or turned since the
## last piece, and the preview is on a new cell; or "" for nothing. A click
## therefore builds one piece. Costs a few comparisons; the search already ran.
func drag_build_kind(build_tool_held: bool) -> String:
	var kind := _held_kind(build_tool_held)
	if kind.is_empty() or kind != last_build:
		_sent_cell = null
		return ""
	if current.is_empty() or current.pos == _sent_cell:
		return ""
	# Nothing built yet this hold (e.g. pressed mid-air): build as soon as possible.
	if _sent_cell != null and not _moved_since_last_piece():
		return ""
	# Only the hold's first piece may be inferred (ahead of the crosshair). After
	# that, a held button builds only where the crosshair actually is, so walking
	# along never lays pieces you aren't looking at.
	if _sent_cell != null and current.get("inferred", false):
		return ""
	return kind


func _moved_since_last_piece() -> bool:
	var eye := build_ray.global_transform
	if eye.origin.distance_to(_sent_eye.origin) >= DRAG_MOVE:
		return true
	var turned := (-eye.basis.z).angle_to(-_sent_eye.basis.z)
	return turned >= deg_to_rad(DRAG_TURN_DEG)


# The piece whose build button is held down right now, or "".
func _held_kind(build_tool_held: bool) -> String:
	if player.movement.keys.action("floor"):
		return FLOOR
	if player.movement.keys.action("ramp"):
		return RAMP
	if build_tool_held and player.movement.keys.action("attack"):
		return last_build
	return ""


## Kept for callers and tests that used the old name.
static func snap_axis(v: Vector3) -> Vector3:
	return PlacementRules.snap_axis(v)
