class_name WallRun
extends RefCounted

## Running along the arena's walls (WallLayout). Touching one in the air latches on:
##   - holding W runs along it, level, the way the player looks, at least at RUN_SPEED;
##     arriving faster keeps that speed, up to an impulse's best;
##   - without W the player slips down it slowly;
##   - jump (a new press) springs off, away from the wall; a key held away from it lets go.
## A streak holds a player once until it lands or takes another one, so nobody can climb
## a wall by jumping off and on. Used by PlayerMovement (owning peer only); never networks.

const RUN_SPEED := 3.4
const MOST_SPEED := AirMomentum.MAX_SPEED
const SLIP_SPEED := 0.7
## Speed (m/s) away from the wall when jumping off.
const PUSH_OFF := 2.6
## For this long after jumping off, the keys count only this much, or they would swallow the push.
const PUSH_TIME := 0.25
const PUSH_CONTROL := 0.1
## Closer to the wall than this (metres) is touching it.
const REACH := 0.06
## Pulls the body flush against the wall (m/s).
const PRESS := 0.5
## The middle of the body stays this far (metres) below the wall's top.
const TOP_MARGIN := 0.1
## Looking nearer to straight at the wall than this (a cosine) keeps the way it already runs.
const TURN_FROM := 0.15
## A key pointing away from the wall by this much (a cosine) lets go.
const LET_GO := 0.5
## Body origin to the middle of the body.
const MIDDLE := GridBody.HEIGHT * 0.5 - GridBody.FEET_BELOW_ORIGIN

var walls: Array[AABB] = WallLayout.streaks()
## True while on a wall.
var active := false
## Points from the wall to the player.
var normal := Vector3.ZERO
## The velocity to move at, after tick() said so.
var velocity := Vector3.ZERO
## True on the tick a jump left the wall.
var jumped := false
var _way := Vector3.ZERO  # the way it runs
var _speed := 0.0
var _wall := AABB()
var _spent := false  # _wall held the player already
var _was_down := false
var _push_left := 0.0


## Every tick, before moving, with the body at `at` moving at `moving`. `look` and `wish`
## are the way it faces and the way the keys point (level). True when `velocity` counts.
func tick(
	delta: float, at: Vector3, moving: Vector3, look: Vector3, wish: Vector3, run: bool, jump_down: bool, free: bool
) -> bool:
	var pressed := jump_down and not _was_down
	_was_down = jump_down
	jumped = false
	_push_left = maxf(_push_left - delta, 0.0)
	if not free:
		active = false
		return false
	if active and not _touches(_wall, at):
		active = false
	if not active and not _latch(at, moving, look):
		return false
	if pressed:
		active = false
		jumped = true
		_push_left = PUSH_TIME
		velocity = _way * (_speed if run else 0.0) + normal * PUSH_OFF + Vector3.UP * PlayerMovement.JUMP_VELOCITY
		return true
	if not run and wish.dot(normal) > LET_GO:
		active = false
		return false
	_ride(delta, at, moving.y, look, run)
	return true


## Standing on the ground: every wall holds again.
func land() -> void:
	active = false
	_spent = false
	_push_left = 0.0


## How much the keys count (0..1).
func control() -> float:
	return PUSH_CONTROL if _push_left > 0.0 else 1.0


func reset() -> void:
	land()
	jumped = false


func _latch(at: Vector3, moving: Vector3, look: Vector3) -> bool:
	for box in walls:
		if (_spent and box == _wall) or not _touches(box, at):
			continue
		var out := _normal(box, at)
		if moving.dot(out) > PRESS:
			continue  # on its way off
		_wall = box
		_spent = true
		normal = out
		active = true
		var axis := WallLayout.along(box)
		var carried := moving.dot(axis)
		_way = axis * signf(carried if absf(carried) > TURN_FROM else look.dot(axis) + 0.0001)
		_speed = clampf(absf(carried), RUN_SPEED, MOST_SPEED)
		return true
	return false


func _ride(delta: float, at: Vector3, rising: float, look: Vector3, run: bool) -> void:
	var up := 0.0
	if rising > 0.0:  # a jump onto the wall is still finished, but not over its top
		var room := _wall.end.y - TOP_MARGIN - (at.y + MIDDLE)
		up = clampf(rising - PlayerMovement.GRAVITY * delta, 0.0, maxf(room / delta, 0.0))
	elif not run:
		up = -SLIP_SPEED
	velocity = Vector3.UP * up - normal * PRESS
	if not run:
		_speed = RUN_SPEED
		return
	var axis := WallLayout.along(_wall)
	if absf(look.dot(axis)) > TURN_FROM:
		_way = axis * signf(look.dot(axis))
	velocity += _way * _speed


# Beside the wall's long face, with the middle of the body on it.
static func _touches(box: AABB, at: Vector3) -> bool:
	var middle := at.y + MIDDLE
	if middle < box.position.y or middle > box.end.y:
		return false
	var off := at - box.get_center()
	var axis := WallLayout.along(box)
	if absf(off.dot(axis)) > box.size.dot(axis) * 0.5:
		return false
	var gap := absf(off.dot(_normal(box, at))) - WallLayout.THICKNESS * 0.5 - GridBody.HALF_WIDTH
	return gap > -REACH and gap < REACH


static func _normal(box: AABB, at: Vector3) -> Vector3:
	var across := WallLayout.along(box).cross(Vector3.UP)
	return across if (at - box.get_center()).dot(across) > 0.0 else -across
