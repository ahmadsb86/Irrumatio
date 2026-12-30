class_name MeleeHitArea
extends RefCounted

## Bat hit detection for the player this peer controls (owning peer only).
## A swing casts a grid of rays from the camera through a rectangle in the
## centre of the screen, each RANGE metres long. A ray stops at the first
## player or built piece it touches, so nothing is hit through a build. If any
## ray reaches an opponent, the nearest such opponent is hit. This only picks
## the target; player.gd sends the hit to the server, which re-checks reach
## before any knockback happens.
##
## Tuning knobs: BOX_SIZE, RAY_GRID, RANGE, KNOCKBACK_STRENGTH, KNOCKBACK_LIFT
## (and PlayerMovement.KNOCKBACK_* for how long the push overrides control).

## Rectangle size as a fraction of the screen height (width, height), centred.
const BOX_SIZE := Vector2(0.44, 0.28)
## Rays across the rectangle (columns, rows), edges included. 11 x 7 puts rays
## about 28 px apart on a 648 px tall screen: a player's body (0.4 m wide)
## still catches at least one ray at the full RANGE.
const RAY_GRID := Vector2i(11, 7)
## How far each ray reaches from the camera (metres).
const RANGE := 1.5  # was 3.0
const KNOCKBACK_STRENGTH := 7.0  # was 20: far too strong
## Upward share of the knockback direction (0 = flat push).
const KNOCKBACK_LIFT := 0.5
## Server check: widest angle (degrees, horizontal) between where the attacker
## faces and the target. The hit box only reaches ~25 degrees to the side, so
## this leaves room for lag and for a target right up close.
const SERVER_MAX_HIT_ANGLE_DEG := 75.0
## Closer than this (metres, horizontal) the direction means little: allowed.
const SERVER_POINT_BLANK := 0.5
## What a ray can touch: players (bit 4) and built pieces (bit 8).
const RAY_MASK := 4 | 8
## How far a swing reaches to break a built piece (metres from the camera,
## straight at the crosshair). A bit longer than the build reach
## (PlacementRules.BUILD_REACH), and separate from RANGE, so breaking reaches
## further without changing player hits.
const BREAK_RANGE := 1.8
## Built pieces only (bit 8), like the build ray.
const BREAK_MASK := 8
## A player's body axis, from its origin (metres): about the model's feet to
## its head (the collision cylinder spans -0.38..0.22).
const CORE_BOTTOM := -0.3
const CORE_TOP := 0.2
## No part of a player's body is further than this from its origin (metres), nor, seen from
## above, than BODY_WIDTH. A little more than the collision cylinder has.
const BODY_REACH := 0.5
const BODY_WIDTH := 0.27
## Teammates a single ray may pass through before giving up.
const MAX_TEAMMATES_SKIPPED := 3

## ray_points of the last box asked for, and the same ones from the middle outwards.
static var _points_box := Rect2()
static var _points: Array[Vector2] = []
static var _points_middle_first: Array[Vector2] = []


## The grid cell of the built piece a swing breaks, or null. Only used when
## the swing hits no player.
static func find_piece_cell(attacker: Player) -> Variant:
	var camera := attacker.camera
	var from := camera.global_position
	var to := from - camera.global_basis.z * BREAK_RANGE
	var query := PhysicsRayQueryParameters3D.create(from, to, BREAK_MASK, [attacker.get_rid()])
	var hit := attacker.get_world_3d().direct_space_state.intersect_ray(query)
	return BuildWorld.piece_cell(hit.get("collider") as Node)


## The centre-screen hit rectangle, in pixels, for a viewport of this size.
static func screen_box(viewport_size: Vector2) -> Rect2:
	var box_px := BOX_SIZE * viewport_size.y
	return Rect2(viewport_size * 0.5 - box_px * 0.5, box_px)


## The opponent this swing hits, or null. Teammates are never hit, and rays
## pass through them (players pass through each other anyway). The HUD asks every frame,
## so rays that no opponent's body is in the way of are not cast: they could only miss.
static func find_target(attacker: Player) -> Player:
	var camera := attacker.camera
	var box := screen_box(camera.get_viewport().get_visible_rect().size)
	var eye := camera.project_ray_origin(box.get_center())
	var near := _bodies_near(attacker, eye)
	if near.is_empty():
		return null
	var space := attacker.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(eye, eye, RAY_MASK)
	# Players pass through each other: an opponent standing inside you is hit.
	query.hit_from_inside = true
	var mine: Array[RID] = [attacker.get_rid()]
	var best: Player = null
	var best_dist := INF
	# With one opponent about, the first ray that reaches it settles it, and the middle
	# ones are the likeliest.
	var alone := near.size() == 1
	_list_points(box)
	for point in _points_middle_first if alone else _points:
		var way := camera.project_ray_normal(point)
		if not _passes_any(near, way):
			continue
		var from := camera.project_ray_origin(point)
		query.from = from
		query.to = from + way * RANGE
		query.exclude = mine
		var hit := _first_opponent_hit(space, query, attacker)
		var other := hit.get("collider") as Player
		if other == null:
			continue  # missed, or stopped by a built piece
		var dist := from.distance_to(hit.position)
		if dist < best_dist and core_visible(space, from, other, hit.position):
			if alone:
				return other
			best = other
			best_dist = dist
	return best


# Where the opponents' bodies within reach of `eye` stand, seen from it. Asks the physics
# server, because that is where the rays look: a node that has just moved is ahead of it.
static func _bodies_near(attacker: Player, eye: Vector3) -> PackedVector3Array:
	var near := PackedVector3Array()
	for node: Node in attacker.get_tree().get_nodes_in_group("players"):
		var other := node as Player
		if other == null or other == attacker or is_teammate(attacker, other):
			continue
		var body: Transform3D = PhysicsServer3D.body_get_state(other.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM)
		var at := body.origin - eye
		if at.length() < RANGE + BODY_REACH:
			near.append(at)
	return near


# Whether a ray that way passes over or under or through one of these bodies, seen from above.
static func _passes_any(near: PackedVector3Array, way: Vector3) -> bool:
	var flat := Vector2(way.x, way.z)
	var steep := maxf(flat.length_squared(), 0.000001)
	for at in near:
		var there := Vector2(at.x, at.z)
		var along := clampf(there.dot(flat) / steep, 0.0, RANGE)
		if there.distance_squared_to(flat * along) < BODY_WIDTH * BODY_WIDTH:
			return true
	return false


# The ray's first hit that is not a teammate (teammates are skipped, re-casting past them).
static func _first_opponent_hit(
	space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D, attacker: Player
) -> Dictionary:
	for i in MAX_TEAMMATES_SKIPPED + 1:
		var hit := space.intersect_ray(query)
		var other := hit.get("collider") as Player
		if other == null or not is_teammate(attacker, other):
			return hit
		var passed := query.exclude
		passed.append(other.get_rid())
		query.exclude = passed
	return {}


static func is_teammate(a: Node, b: Node) -> bool:
	return SeedLayout.same_team(str(a.name).to_int(), str(b.name).to_int())


## True when nothing built stands between `eye` and the target's body axis at
## the height a ray touched it. The collision cylinder is wider than the
## model, so its edge can poke out beside a ramp while the body is hidden
## behind it: such a touch alone is not a hit.
static func core_visible(space: PhysicsDirectSpaceState3D, eye: Vector3, target: Node3D, touched: Vector3) -> bool:
	var base := target.global_position
	var y := clampf(touched.y, base.y + CORE_BOTTOM, base.y + CORE_TOP)
	var core := Vector3(base.x, y, base.z)
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, core, BREAK_MASK)).is_empty()


## Server: the attacker can see some of the target's body axis (feet, middle
## or head) past the builds. Checked on the server's (lagging) copies, so any
## one of the three heights is enough.
static func server_sight_ok(space: PhysicsDirectSpaceState3D, eye: Vector3, target: Node3D) -> bool:
	for share: float in [0.0, 0.5, 1.0]:
		var y := lerpf(CORE_BOTTOM, CORE_TOP, share)
		if core_visible(space, eye, target, target.global_position + Vector3.UP * y):
			return true
	return false


## Screen points the rays pass through: an evenly spaced grid over the box.
static func ray_points(box: Rect2) -> Array[Vector2]:
	var points: Array[Vector2] = []
	for row in RAY_GRID.y:
		for col in RAY_GRID.x:
			var share := Vector2(float(col) / (RAY_GRID.x - 1), float(row) / (RAY_GRID.y - 1))
			points.append(box.position + box.size * share)
	return points


static func _list_points(box: Rect2) -> void:
	if box == _points_box and not _points.is_empty():
		return
	_points_box = box
	_points = ray_points(box)
	_points_middle_first = _points.duplicate()
	var middle := box.get_center()
	_points_middle_first.sort_custom(
		func(a: Vector2, b: Vector2) -> bool: return a.distance_squared_to(middle) < b.distance_squared_to(middle)
	)


## Server: true when an attacker at `from`, facing yaw `attacker_yaw`, can be
## swinging at a target at `to`. Stops a client hitting players behind it.
static func server_facing_ok(from: Vector3, attacker_yaw: float, to: Vector3) -> bool:
	var toward := to - from
	toward.y = 0.0
	if toward.length() < SERVER_POINT_BLANK:
		return true
	var forward := Vector3.FORWARD.rotated(Vector3.UP, attacker_yaw)
	return forward.angle_to(toward) <= deg_to_rad(SERVER_MAX_HIT_ANGLE_DEG)


## The knockback the server should apply: away from the attacker, lifted a bit.
static func knockback_for(attacker: Player, target: Player) -> Vector3:
	var away := target.global_position - attacker.global_position
	away.y = 0.0
	if away.length() < 0.01:
		away = -attacker.global_transform.basis.z
	return (away.normalized() + Vector3.UP * KNOCKBACK_LIFT).normalized() * KNOCKBACK_STRENGTH
