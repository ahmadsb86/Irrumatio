class_name HandSpin
extends RefCounted

## What is held goes once round its own handle as it puts something down, just as when it
## was taken out (HandToss.flourish), while the arm stays as it is. Asked for again while
## it still turns, it gets one more turn on top: it speeds up and never jumps. Visual only.

const LENGTH := 0.29

## Radians to go when it was last asked for, and seconds since.
var _from := 0.0
var _time := 0.0


func start() -> void:
	_from = minf(_to_go(), TAU) + TAU
	_time = 0.0


func stop() -> void:
	_from = 0.0


## Turns `model`, if there is anything left to turn. Call once per rendered frame.
func turn(model: Node3D, delta: float) -> void:
	if _from <= 0.0:
		return
	_time += delta
	model.transform = Transform3D(Basis(Vector3.UP, -_to_go()), Vector3.ZERO)
	if _time >= LENGTH:
		stop()


func _to_go() -> float:
	var share := maxf(1.0 - _time / LENGTH, 0.0)
	return _from * share * share
