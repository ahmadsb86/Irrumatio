class_name FeelLog
extends RefCounted

## Dev only (feel_reel.gd): frames.csv, one row for each drawn frame, read right after it was
## drawn. Offsets are the drawing camera's from the player's true eye, in the eye's own axes
## (x right, y up, z back) in centimetres; lag_* is the part of them that only comes from
## drawing between two physics ticks. feel_numbers.py reads it.

const COLUMNS := (
	"time,events,camera,eye_x,eye_y,eye_z,eye_fx,eye_fy,eye_fz,eye_fov,cam_x,cam_y,cam_z,"
	+ "off_x_cm,off_y_cm,off_z_cm,lag_x_cm,lag_y_cm,lag_z_cm,roll_deg,aim_deg,cam_fov,"
	+ "speed,vertical_speed,on_floor"
)
const CM := 100.0

var _me: Player
var _ticks: FeelTicks
var _file: FileAccess
var _drawn_by := ""


func _init(me: Player, ticks: FeelTicks, out: String) -> void:
	_me = me
	_ticks = ticks
	_file = FileAccess.open(out + "/frames.csv", FileAccess.WRITE)
	_file.store_line(COLUMNS)


## Call after the frame is drawn. `done`: what the script did before it.
func write_row(time: float, done: PackedStringArray) -> void:
	var eye := _me.camera
	var camera := _me.get_viewport().get_camera_3d()
	var turn := eye.global_basis.orthonormalized()
	var seen := camera.global_basis.orthonormalized()
	var to_eye := turn.inverse()
	var tilt := to_eye * seen
	var off := to_eye * (camera.global_position - eye.global_position) * CM
	var lag := to_eye * _ticks.lag() * CM
	var forward := -turn.z
	var aim := atan2(forward.cross(-seen.z).length(), forward.dot(-seen.z))
	var kind := _kind(camera)
	if kind != _drawn_by:
		_drawn_by = kind
		print("%.3f drawn by %s" % [time, kind])
	var happened := PackedStringArray()
	for word in done:
		happened.append(">" + word.replace(",", "/"))
	happened.append_array(_ticks.take_seen())
	if not happened.is_empty():
		print("%.3f %s" % [time, "; ".join(happened)])
	var row := PackedStringArray(["%.6f" % time, "; ".join(happened), kind])
	_add(row, [eye.global_position, forward])
	row.append("%.4f" % eye.fov)
	_add(row, [camera.global_position, off, lag])
	row.append_array(["%.5f" % rad_to_deg(atan2(tilt.x.y, tilt.x.x)), "%.5f" % rad_to_deg(aim), "%.4f" % camera.fov])
	row.append_array(["%.5f" % _me.movement.measured_speed, "%.5f" % _me.velocity.y])
	row.append(str(int(_me.movement.on_floor())))
	_file.store_line(",".join(row))


func close() -> void:
	_file.close()


# "eye" for the player's own camera, otherwise the class of the one in its place.
func _kind(camera: Camera3D) -> String:
	if camera == _me.camera:
		return "eye"
	var script := camera.get_script() as Script
	return String(script.get_global_name()) if script else camera.get_class()


func _add(row: PackedStringArray, points: Array[Vector3]) -> void:
	for p in points:
		row.append_array(["%.6f" % p.x, "%.6f" % p.y, "%.6f" % p.z])
