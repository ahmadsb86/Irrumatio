class_name AnimSpring
extends RefCounted

## A damped spring in three axes, the building block of everything that sways,
## bounces or settles in the animations. Solved exactly, so it moves the same at any
## frame rate. Visual only; never sends RPCs.
##
## `speed` is how fast it answers (radians a second), `damping` how little it rings:
## 1 settles without passing its goal, 0.5 passes it by about a sixth.

## Nearer to rest than this (metres or radians, squared) it is there: far less than a pixel.
const AT_REST := 1e-12

var value := Vector3.ZERO
var velocity := Vector3.ZERO
var speed: float
var damping: float


func _init(p_speed: float, p_damping := 1.0) -> void:
	speed = p_speed
	damping = p_damping


## Moves toward `goal` for `delta` seconds and returns where it is.
func tick(goal: Vector3, delta: float) -> Vector3:
	var off := value - goal
	if off.length_squared() < AT_REST and velocity.length_squared() < AT_REST:
		value = goal
		velocity = Vector3.ZERO
		return goal
	if damping >= 1.0:
		var fade := exp(-speed * delta)
		var push := (velocity + off * speed) * delta
		value = goal + (off + push) * fade
		velocity = (velocity - push * speed) * fade
		return value
	var ring := speed * sqrt(1.0 - damping * damping)
	var decay := exp(-damping * speed * delta)
	var c := cos(ring * delta)
	var s := sin(ring * delta)
	var lean := damping * speed / ring
	value = goal + (off * (c + lean * s) + velocity * (s / ring)) * decay
	velocity = (velocity * (c - lean * s) - off * (speed * speed / ring * s)) * decay
	return value


## A knock that carries a resting spring about `reach` away at its furthest.
func kick(reach: Vector3) -> void:
	var share := minf(damping, 0.999)
	var root := sqrt(1.0 - share * share)
	velocity += reach * speed * exp(share / root * acos(share))


func stop() -> void:
	value = Vector3.ZERO
	velocity = Vector3.ZERO
