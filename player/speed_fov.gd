class_name SpeedFov
extends RefCounted

## The camera's field of view, wider the faster the player goes. It swells and
## settles like a damped spring, so it never starts or stops with a jolt, however
## suddenly the speed changes (an impulse, a landing). Used by PlayerMovement
## (owning peer only); never networks.

const NORMAL := 90.0
## Degrees added per m/s above walking speed.
const PER_SPEED := 8.3
## Never wider than this, so an impulse adds little more than a long bunny hop does.
const WIDEST := 100.0
## Roughly the seconds it takes to settle on a new width.
const SMOOTH_TIME := 0.4

var _camera: Camera3D
## Degrees per second the view is changing at.
var _rate := 0.0


func _init(camera: Camera3D) -> void:
	_camera = camera


## Call every physics frame with the horizontal speed (m/s).
func update(speed: float, delta: float) -> void:
	var goal := minf(NORMAL + maxf(speed - PlayerMovement.SPEED, 0.0) * PER_SPEED, WIDEST)
	var pull := 2.0 / SMOOTH_TIME
	var fade := exp(-pull * delta)
	var off := _camera.fov - goal
	var step := (_rate + pull * off) * delta
	_rate = (_rate - pull * step) * fade
	_camera.fov = goal + (off + step) * fade


## Keeps the view as it is (while a bat hit throws the player about).
func hold() -> void:
	_rate = 0.0
