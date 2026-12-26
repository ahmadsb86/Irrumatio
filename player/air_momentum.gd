class_name AirMomentum
extends RefCounted

## Keeps the speed an impulse grenade gave the player: in the air it never
## fades, the movement keys only turn it (or brake, when held against it), and
## hopping carries it on from landing to landing. Standing on the ground for
## longer than GROUND_GRACE without jumping ends it, and normal ground movement
## stops the player within a few ticks. So does being slowed below normal speed
## (a wall, braking), or a bat hit. Pure maths on the horizontal velocity, used
## by PlayerMovement (owning peer only); never networks.
##
## Tuning knobs: MIN_SPEED, MAX_SPEED, STEER, GROUND_GRACE.

## Fastest (m/s) an impulse can carry the player, running start and hops
## included. Walking is 2.8, the longest bunny hop 3.6.
const MAX_SPEED := 5.0
## A blast that moves you at all sends you off at least this fast, so running
## against its push doesn't swallow it.
const MIN_SPEED := 4.4
## Slower than this (m/s) after the push, it only lifted you: straight up.
const STRAIGHT_UP := 0.5
## How fast (m/s per second) the keys bend the flight toward the held direction.
const STEER := 22.0
## Seconds on the ground before the speed is lost: the same window a bunny hop has.
const GROUND_GRACE := PlayerMovement.BHOP_GROUND_WINDOW

## True while the player flies or hops on an impulse's speed.
var active := false


## Starts a flight; returns the horizontal velocity to fly at.
func start(velocity: Vector2) -> Vector2:
	active = true
	var speed := velocity.length()
	return velocity if speed < STRAIGHT_UP else velocity / speed * clampf(speed, MIN_SPEED, MAX_SPEED)


func stop() -> void:
	active = false


## One tick, before moving: the horizontal velocity to use, given the held
## direction (`wish`, unit length or zero). Turning keeps the speed; only
## holding against the flight slows it.
func steer(velocity: Vector2, wish: Vector2, delta: float) -> Vector2:
	var speed := velocity.length()
	if wish == Vector2.ZERO or speed <= 0.0:
		return velocity
	var bent := velocity.move_toward(wish * speed, STEER * delta)
	if velocity.dot(wish) < 0.0 or bent.is_zero_approx():
		return bent
	return bent.normalized() * speed


## Ends the flight once it no longer beats walking (`normal_speed`), or the
## player has stayed on the ground (`time_on_ground`) without hopping on.
func check_end(speed: float, normal_speed: float, time_on_ground: float) -> void:
	if speed <= normal_speed or time_on_ground > GROUND_GRACE:
		active = false
