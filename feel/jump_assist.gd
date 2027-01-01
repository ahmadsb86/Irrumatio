class_name JumpAssist
extends RefCounted

## Forgives a jump pressed a moment too late or too early. Pure logic used by
## PlayerMovement (owning peer only); never networks.
##   - Late: pressed within COYOTE_TIME after walking off an edge, it still jumps,
##     joining the jump from the edge midway: the same velocity, but lower. So it is
##     never higher, further or faster than pressing in time.
##   - Early: a tap let go up to BUFFER_TIME before landing jumps on landing, as if
##     the key were still held. One press gives at most one jump this way.

const COYOTE_TIME := 0.05
const BUFFER_TIME := 0.08
## How high the feet rise in a jump, rounded up a little for whole ticks.
const JUMP_RISE := PlayerMovement.JUMP_VELOCITY * PlayerMovement.JUMP_VELOCITY / (2.0 * PlayerMovement.GRAVITY) + 0.02
## The furthest any part of the body gets sideways (m) before a jump is back at the
## height it started from: the fastest hop (3.82 m/s) for 0.53 s, plus half a body.
const JUMP_REACH := 2.3
## Moved further than this (m) between two ticks: a teleport.
const TELEPORT_DISTANCE := 0.01

## Off only in tests, which compare both.
var enabled := true
## Seconds on the ground when the player walked off the edge; INF if no movement
## key was held there. The hop chain counts a late jump by it.
var edge_ground_time := INF
var _edge := Vector3.ZERO  # where the last tick on the ground began
var _can_be_late := false
var _air_time := 0.0
var _was_down := false
var _just_pressed := false
var _press_unused := false
var _buffer_left := 0.0
var _probe := GridBody.new()


## Every tick, before moving. `at` is where the body is now, `grid` what the last
## step left, `pushed` true while a bat hit or an impulse carries the player.
## Returns true when a tap made just before landing counts as held.
func tick(delta: float, down: bool, grid: GridBody, at: Vector3, ground_time: float, pushed: bool) -> bool:
	_just_pressed = down and not _was_down
	_buffer_left = maxf(_buffer_left - delta, 0.0)
	if _just_pressed:
		_press_unused = true
		_buffer_left = 0.0
	elif _was_down and not down and _press_unused:
		_press_unused = false
		_buffer_left = BUFFER_TIME
	_was_down = down
	if pushed or at.distance_to(grid.pos) > TELEPORT_DISTANCE:
		_can_be_late = false
	elif grid.on_floor:
		_can_be_late = true
		_edge = at
		edge_ground_time = ground_time
	_air_time = 0.0 if grid.on_floor else _air_time + delta
	return enabled and grid.on_floor and _buffer_left > 0.0


## True when jump was pressed on this tick, just after walking off an edge.
func is_late_jump(grid: GridBody, registry: Dictionary, at: Vector3) -> bool:
	if not enabled or not _just_pressed or not _can_be_late or grid.on_floor or _air_time > COYOTE_TIME:
		return false
	return _edge_still_stands(registry) and _is_open_above(registry, at)


## The vertical speed a jump from the edge would have by now, before this tick's gravity.
func late_velocity(delta: float) -> float:
	return PlayerMovement.JUMP_VELOCITY - PlayerMovement.GRAVITY * (_air_time - delta)


## A jump started: the press is used up, and leaving the ground was no walk.
func on_jump() -> void:
	_can_be_late = false
	_press_unused = false
	_buffer_left = 0.0


## A new life: nothing from the last one counts.
func reset() -> void:
	on_jump()


# A floor broken under the player is not an edge walked off.
func _edge_still_stands(registry: Dictionary) -> bool:
	_probe.pos = _edge
	_probe.vel = Vector3.ZERO
	_probe.on_floor = true
	_probe.step(registry, 0.0)
	return _probe.on_floor


# The jump from the edge could hit its head on a piece that the lower, late one
# passes under (or meets later), and then the late one would get further. So with
# a piece in the way of either, there is no late jump.
func _is_open_above(registry: Dictionary, at: Vector3) -> bool:
	var feet := _edge.y - GridBody.FEET_BELOW_ORIGIN
	var highest_head := feet + GridBody.HEIGHT + JUMP_RISE
	var lowest_cell := floori(feet + GridBody.GROUND_EPS) + 1
	for x in range(roundi(at.x - JUMP_REACH), roundi(at.x + JUMP_REACH) + 1):
		for z in range(roundi(at.z - JUMP_REACH), roundi(at.z + JUMP_REACH) + 1):
			for y in range(lowest_cell, ceili(highest_head + 1.0 + GridBody.SLAB)):
				var kind: Variant = registry.get(Vector3(x, y, z))
				if kind == null:
					continue
				var thickness := GridBody.SLAB + (1.0 if (kind as String).begins_with("ramp") else 0.0)
				if y - thickness < highest_head:
					return false
	return true
