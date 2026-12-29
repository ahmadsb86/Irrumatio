class_name MenuBackdrop
extends Node3D

## What the main menu floats over: a small arena seen from the sky, by a camera that
## drifts round it. Its pieces are its own, not the game's world, but built with the
## game's scenes and lit by Main.tscn, so it always looks like the game does.

const CENTRE := Vector3(0.0, 0.2, 0.0)
const DISTANCE := 8.5
const HEIGHT := 4.6
const FOV := 50.0
const START_ANGLE := 0.7
## Radians per second.
const DRIFT := 0.05
## Metres from the camera where the land behind the pieces starts to blur, how
## gradually, and how much. Only here: in a match everything has to stay sharp.
const BLUR_FROM := 16.0
const BLUR_OVER := 30.0
const BLUR := 0.05
const OWN := 1
const OTHER := 2

var _camera := Camera3D.new()
var _angle := START_ANGLE


func _init() -> void:
	name = "MenuBackdrop"


func _ready() -> void:
	var pieces: Dictionary = {}
	var builders: Dictionary = {}
	for x in range(-6, 7):
		_add(pieces, builders, Vector3(x, 0, 0), PlacementRules.FLOOR, OWN if x < 0 else OTHER)
	for z in range(1, 5):
		_add(pieces, builders, Vector3(-3, 0, z), PlacementRules.FLOOR, OWN)
		_add(pieces, builders, Vector3(3, 0, -z), PlacementRules.FLOOR, OTHER)
	for step in 3:
		_add(pieces, builders, Vector3(-1, step + 1, -1 - step), BuildWorld.ramp_type(Vector3(0, 0, -1)), OWN)
		_add(pieces, builders, Vector3(1, step + 1, 1 + step), BuildWorld.ramp_type(Vector3(0, 0, 1)), OTHER)
	for end: float in [-1.0, 1.0]:
		_add(pieces, builders, Vector3(end, 3, end * 4), PlacementRules.FLOOR, OWN if end < 0.0 else OTHER)
	var world := BuildWorld.new()
	add_child(world)
	world.apply_snapshot(pieces, builders)
	for team in MatchRules.TEAMS:
		var stand := FlagStand.new()
		add_child(stand)
		stand.set_color(HudStyle.ACCENT if team == 0 else HudStyle.DANGER)
		stand.show_home(Vector3(-6 if team == 0 else 6, 0, 0))
	_camera.fov = FOV
	if Graphics.level == Graphics.Level.HIGH:
		var lens := CameraAttributesPractical.new()
		lens.dof_blur_far_enabled = true
		lens.dof_blur_far_distance = BLUR_FROM
		lens.dof_blur_far_transition = BLUR_OVER
		lens.dof_blur_amount = BLUR
		_camera.attributes = lens
	add_child(_camera)
	_camera.current = true
	_place_camera()


func _process(delta: float) -> void:
	_angle += DRIFT * delta
	_place_camera()


func _place_camera() -> void:
	var at := Vector3(sin(_angle) * DISTANCE, HEIGHT, cos(_angle) * DISTANCE)
	_camera.look_at_from_position(CENTRE + at, CENTRE)


func _add(pieces: Dictionary, builders: Dictionary, cell: Vector3, type: String, builder: int) -> void:
	pieces[cell] = type
	builders[cell] = builder
