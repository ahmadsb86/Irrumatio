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
## nothing should be built. With `stacked` it is only there to be shown in red:
## a piece above or below is in the way.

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
## Seconds a requested piece counts as built before the server's answer is given
## up on: a joined player lays the next piece on it without waiting a round trip.
const PENDING_TIME := 0.5

var player: Player
var build_ray: RayCast3D
var preview: BuildPreview
var last_build: String = FLOOR  # the piece built last, outlined while the build tool is held
## The piece whose click began with the build tool in hand, or "". Without this, a
## button held since placing the last teleport would go on to lay floors.
var clicked := ""
var grounded_time := 0.0  # seconds the player has been standing on the ground
## What the preview found this physics frame ({} when nothing). Drag-building
## reuses it, so holding the button adds no placement search of its own.
var current: Dictionary = {}
## Cell last sent to the server while the build button is held, or null.
var _sent_cell: Variant = null
## Requested pieces the server hasn't shown yet: cell -> [type, ms to give up at].
var _pending: Dictionary[Vector3, Array] = {}
## Build ray (camera) transform when the last piece was requested.
var _sent_eye := Transform3D()


func _init(p_player: Player, p_build_ray: RayCast3D) -> void:
	player = p_player
	build_ray = p_build_ray
	build_ray.target_position = Vector3(0, 0, -PlacementRules.BUILD_REACH)
	preview = BuildPreview.new()
	player.add_child(preview)


## The placement to request for this piece, or {} if nothing should be built.
## `dragging`: the button was held already, so it is the one worked out this tick.
func placement_to_build(kind: String, dragging := false) -> Dictionary:
	last_build = kind
	var p := current if dragging else placement_for(kind)
	if not can_pay() or p.get("stacked", false):
		p = {}
	_sent_cell = p.get("pos")
	_sent_eye = build_ray.global_transform
	if not p.is_empty():
		var type := FLOOR if kind == FLOOR else BuildWorld.ramp_type(p.dir)
		_pending[p.pos] = [type, ReplayClock.now_ms() + int(PENDING_TIME * 1000.0)]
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
	var p := PlacementRules.find_placement(kind, origin, full.normalized(), max_t, facing(), pieces())
	# Checked apart from the connection rules on purpose: the rules allow a ramp
	# continuing down behind you, and holding the button on a fresh ramp would
	# then drop one there and sandwich you between the two.
	if kind == RAMP and not p.is_empty() and PlacementRules.ramp_behind(p.pos, player.global_position, facing()):
		return {}
	return p


## True while the bricks cover one more piece, on top of those the server hasn't answered yet.
func can_pay() -> bool:
	_forget_answered()
	return player.bricks >= player.build_price() * (_pending.size() + 1)


## The registry as it will be once the server has answered what was asked of it.
func pieces() -> Dictionary:
	var built := player.building_registry
	_forget_answered()
	if _pending.is_empty():
		return built
	var out := built.duplicate()
	for cell in _pending:
		out[cell] = _pending[cell][0]
	return out


func _forget_answered() -> void:
	for cell: Vector3 in _pending.keys():
		if player.building_registry.has(cell) or ReplayClock.now_ms() > _pending[cell][1]:
			_pending.erase(cell)


## The grid axis the player's body faces (yaw only, so pitch never flips it).
func facing() -> Vector3:
	return PlacementRules.snap_axis(-player.global_transform.basis.z)


## Call every physics frame, after movement: tracks how long the player has stood still on the ground.
func tick(delta: float) -> void:
	grounded_time = grounded_time + delta if player.movement.on_floor() else 0.0


## Call every physics frame: outline the last piece while the build tool is held.
## Once a held button has built, only what it would build next is outlined.
## In red, and never built, while the bricks don't cover it or a piece above or below
## is in the way.
func update_preview(build_tool_held: bool) -> void:
	current = {}
	if not build_tool_held:
		preview.hide_piece()
		return
	var p := placement_for(last_build)
	var refused := p if p.get("stacked", false) else {}
	if not refused.is_empty():
		p = {}
	var held := _held_kind(build_tool_held) == last_build
	var dragging := held and _sent_cell != null
	if held and (p.is_empty() or (dragging and p.inferred)):
		p = _path_placement()
	elif dragging and not player.movement.on_floor():
		var under := _path_placement()  # in a hop the next landing comes before the crosshair
		p = p if under.is_empty() else under
	var payable := can_pay()
	current = p if payable else {}
	if p.is_empty() and not refused.is_empty():
		p = refused
		payable = false
		dragging = false
	if p.is_empty() or (dragging and not _ready_for_next()):
		preview.hide_piece()
		return
	var yaw := PlacementRules.ramp_yaw(p.dir) if last_build == RAMP else 0.0
	preview.show_piece(last_build, p.pos, yaw, payable)


## Call every physics frame, after update_preview: the piece to build now
## because a build button is still held and the player moved or turned since the
## last piece; or "" for nothing. A click therefore builds one piece. After the
## hold's first piece, `current` is on the crosshair or on the player's own path
## (_path_placement), so walking along never lays pieces beside it.
func drag_build_kind(build_tool_held: bool) -> String:
	var kind := _held_kind(build_tool_held)
	if kind.is_empty() or kind != last_build:
		_sent_cell = null
		return ""
	if current.is_empty():
		return ""
	# Nothing built yet this hold (e.g. pressed mid-air): build as soon as possible.
	return kind if _sent_cell == null or _ready_for_next() else ""


## The floor to lay next under the way the player is running, or {}.
func _path_placement() -> Dictionary:
	if last_build != FLOOR:
		return {}
	var look := -player.global_transform.basis.z
	var feet := player.global_position + Vector3.DOWN * GridBody.FEET_BELOW_ORIGIN
	var eye := build_ray.global_position
	var cell: Variant = PlacementRules.floor_on_path(eye, feet, player.velocity, look, pieces())
	return {} if cell == null else {"pos": cell, "inferred": false}


# Asked for again when the server never built it (a stun, a lost race).
func _ready_for_next() -> bool:
	return current.get("pos") == _sent_cell or _moved_since_last_piece()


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
	return clicked if build_tool_held and _click_is_held() else ""


func _click_is_held() -> bool:
	if clicked == RAMP:
		return player.movement.keys.button(PlayerInput.HEAVY_BUTTON)
	return clicked == FLOOR and player.movement.keys.action("attack")


## Kept for callers and tests that used the old name.
static func snap_axis(v: Vector3) -> Vector3:
	return PlacementRules.snap_axis(v)
