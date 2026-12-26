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
## Tuning knobs: STEER, GROUND_GRACE.

## How fast (m/s per second) the keys bend the flight toward the held direction.
const STEER := 22.0
## Seconds on the ground before the speed is lost: the same window a bunny hop has.
const GROUND_GRACE := PlayerMovement.BHOP_GROUND_WINDOW

## True while the player flies or hops on an impulse's speed.
var active := false


func start() -> void:
	active = true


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
