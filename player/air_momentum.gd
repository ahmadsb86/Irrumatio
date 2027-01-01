class_name AirMomentum
extends RefCounted

## Keeps the speed an impulse grenade gave the player: in the air it never
## fades, the movement keys only turn it, however sharply, and
## hopping carries it on from landing to landing. Standing on the ground for
## longer than GROUND_GRACE without jumping ends it, and normal ground movement
## stops the player within a few ticks. So does being slowed below normal speed
## (a wall), or a bat hit. Pure maths on the horizontal velocity, used
## by PlayerMovement (owning peer only); never networks.
##
## Tuning knobs: MIN_SPEED, MAX_SPEED, TURN_RATE, GROUND_GRACE.

## Fastest (m/s) an impulse can carry the player, running start and hops
## included. Walking is 2.8, the longest bunny hop 3.82.
const MAX_SPEED := 4.3
## A blast that moves you at all sends you off at least this fast, so running
## against its push doesn't swallow it. Must beat the fastest bunny hop, or the flight ends at once.
const MIN_SPEED := 4.0
## Slower than this (m/s) after the push, it only lifted you: straight up.
const STRAIGHT_UP := 0.5
## How fast (radians per second) the keys turn the flight toward the held
## direction: a U-turn takes 0.45 s, so a flight has to be aimed a little.
const TURN_RATE := 7.0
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
## direction (`wish`, unit length or zero). Turning never costs speed, not even
## right round: slowing down in a turn used to end the flight halfway through it.
func steer(velocity: Vector2, wish: Vector2, delta: float) -> Vector2:
	if wish == Vector2.ZERO or velocity == Vector2.ZERO:
		return velocity
	var most := TURN_RATE * delta
	return velocity.rotated(clampf(velocity.angle_to(wish), -most, most))


## Ends the flight once it no longer beats walking (`normal_speed`), or the
## player has stayed on the ground (`time_on_ground`) without hopping on.
func check_end(speed: float, normal_speed: float, time_on_ground: float) -> void:
	if speed <= normal_speed or time_on_ground > GROUND_GRACE:
		active = false
