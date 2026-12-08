class_name MeleeHitArea
extends RefCounted

## Bat hit detection for the player this peer controls (owning peer only).
## A swing hits an area, not a single ray: an opponent counts as hit when any
## part of their body shows inside a rectangle in the centre of the screen,
## within RANGE metres, and not fully behind a built piece. The nearest such
## opponent is hit. This only picks the target; player.gd sends the hit to the
## server, which re-checks reach before any knockback happens.
##
## Tuning knobs: BOX_SIZE, RANGE, KNOCKBACK_STRENGTH, KNOCKBACK_LIFT
## (and PlayerMovement.KNOCKBACK_* for how long the push overrides control).

## Rectangle size as a fraction of the screen height (width, height), centred.
const BOX_SIZE := Vector2(0.44, 0.28)
## Farthest a body part may be from the camera and still be hit (metres).
const RANGE := 3.0
const KNOCKBACK_STRENGTH := 7.0  # was 20: far too strong
## Upward share of the knockback direction (0 = flat push).
const KNOCKBACK_LIFT := 0.5
## The player's body box (matches the collision cylinder in player.tscn).
const BODY_HALF := Vector3(0.2, 0.3, 0.2)
const BODY_OFFSET := Vector3(0, -0.076, 0)
const BUILDABLE_MASK := 8


## The centre-screen hit rectangle, in pixels, for a viewport of this size.
static func screen_box(viewport_size: Vector2) -> Rect2:
	var box_px := BOX_SIZE * viewport_size.y
	return Rect2(viewport_size * 0.5 - box_px * 0.5, box_px)


## The opponent this swing hits, or null.
static func find_target(attacker: Player) -> Player:
	var camera := attacker.camera
	var eye := camera.global_position
	var box := screen_box(camera.get_viewport().get_visible_rect().size)
	var best: Player = null
	var best_dist := INF
	for node: Node in attacker.get_tree().get_nodes_in_group("players"):
		var other := node as Player
		if other == null or other == attacker:
			continue
		var body := AABB(other.global_position + BODY_OFFSET - BODY_HALF, BODY_HALF * 2.0)
		var nearest := eye.clamp(body.position, body.end)
		var dist := eye.distance_to(nearest)
		if dist > RANGE or dist >= best_dist:
			continue
		if not _shows_in_box(camera, body, box):
			continue
		if not _in_sight(attacker, eye, [body.get_center(), nearest, body.end, body.position]):
			continue
		best = other
		best_dist = dist
	return best


## The knockback the server should apply: away from the attacker, lifted a bit.
static func knockback_for(attacker: Player, target: Player) -> Vector3:
	var away := target.global_position - attacker.global_position
	away.y = 0.0
	if away.length() < 0.01:
		away = -attacker.global_transform.basis.z
	return (away.normalized() + Vector3.UP * KNOCKBACK_LIFT).normalized() * KNOCKBACK_STRENGTH


# True when the body's screen-space bounds overlap the hit rectangle.
static func _shows_in_box(camera: Camera3D, body: AABB, box: Rect2) -> bool:
	var bounds := Rect2()
	var any_front := false
	for i in 8:
		var corner := body.get_endpoint(i)
		if camera.is_position_behind(corner):
			return true  # the body reaches past the camera plane: it is right in your face
		var p := camera.unproject_position(corner)
		bounds = Rect2(p, Vector2.ZERO) if not any_front else bounds.expand(p)
		any_front = true
	return any_front and bounds.intersects(box, true)


# True when at least one of the points can be seen past built pieces.
static func _in_sight(attacker: Player, eye: Vector3, points: Array[Vector3]) -> bool:
	var space := attacker.get_world_3d().direct_space_state
	for point in points:
		var query := PhysicsRayQueryParameters3D.create(eye, point, BUILDABLE_MASK)
		if space.intersect_ray(query).is_empty():
			return true
	return false
