class_name Ramp
extends Node3D

## A buildable ramp. At rotation 0 its high end points toward -X.


func get_pointing() -> Vector3:
	var r: int = int(rad_to_deg(rotation.y)) % 360
	if r < 0:
		r += 360
	if bw(r, -45, 45):
		return Vector3(-1, 0, 0)
	if bw(r, 45, 135):
		return Vector3(0, 0, 1)
	if bw(r, 135, 225):
		return Vector3(1, 0, 0)
	if bw(r, 225, 405):
		return Vector3(0, 0, -1)
	return Vector3(0, 1, 0)


func bw(a: int, b: int, c: int) -> bool:
	if a >= b and a <= c:
		return true
	return false
