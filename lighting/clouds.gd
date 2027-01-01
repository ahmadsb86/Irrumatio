class_name Clouds
extends Node3D
## The clay clouds in a loose ring far round the arena, drifting slowly. Only for the eye:
## every peer that draws makes its own from the same seed, nothing is sent and nothing can
## be touched.

const MIDDLE := Vector3((SeedLayout.LINE_LENGTH - 1) * 0.5, 0.0, 0.0)  ## The arena's.
const SEED := 21
const COUNT := 13
const RADIUS_MIN := 215.0
const RADIUS_MAX := 390.0
const FOOT_MIN := 42.0
## No cloud's top may be seen higher than this slope, so that none ever drifts over the sun
## (its lower edge stands at a slope of 0.37).
const TOP_SLOPE := 0.31
const SIZE_MIN := 0.8
const SIZE_MAX := 1.3
const HEIGHTS: Array[float] = [22.0, 29.0, 22.0, 12.0]  ## Of each shape in CloudMesh.
const DRIFT := TAU / 3600.0  ## Radians a second: once round in an hour.
const START_TURN := 0.17  ## So that no cloud starts out as a hat on the mesa.

const SHADER := preload("res://lighting/cloud_clay.gdshader")

static var _material: ShaderMaterial
static var _meshes: Array[ArrayMesh] = []


## Every kind of thing drawn here once, small, for the loading screen.
static func warm() -> Node3D:
	var out := Node3D.new()
	var tiny := Transform3D(Basis.from_scale(Vector3.ONE * 0.01), Vector3.ZERO)
	out.add_child(_cloud_group(0, [tiny]))
	return out


func _ready() -> void:
	position = MIDDLE
	rotation.y = START_TURN
	var all := places()
	for shape: int in CloudMesh.SHAPES.size():
		var same: Array[Transform3D] = []
		for i: int in range(shape, all.size(), CloudMesh.SHAPES.size()):
			same.append(all[i])
		add_child(_cloud_group(shape, same))


func _process(delta: float) -> void:
	rotation.y += DRIFT * delta


## Where every cloud stands, round the arena's middle. Number i has the shape
## i % CloudMesh.SHAPES.size().
static func places() -> Array[Transform3D]:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var out: Array[Transform3D] = []
	for i: int in COUNT:
		out.append(_place(rng, i, HEIGHTS[i % HEIGHTS.size()]))
	return out


## Where cloud number `i` stands, its long side across the view from the arena.
static func _place(rng: RandomNumberGenerator, i: int, height: float) -> Transform3D:
	var angle := (i + rng.randf_range(-0.38, 0.38)) * TAU / COUNT
	var radius := rng.randf_range(RADIUS_MIN, RADIUS_MAX)
	var size := rng.randf_range(SIZE_MIN, SIZE_MAX) * lerpf(0.85, 1.25, inverse_lerp(RADIUS_MIN, RADIUS_MAX, radius))
	# A big cloud too near would stand over the slope even at its lowest.
	radius = maxf(radius, (FOOT_MIN + height * size) / TOP_SLOPE)
	var foot := rng.randf_range(FOOT_MIN, radius * TOP_SLOPE - height * size)
	var turn := PI * 0.5 - angle + rng.randf_range(-0.5, 0.5) + (PI if rng.randf() < 0.5 else 0.0)
	var at := Vector3(cos(angle) * radius, foot, sin(angle) * radius)
	return Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), at)


static func _cloud_group(shape: int, places: Array[Transform3D]) -> MultiMeshInstance3D:
	if _meshes.is_empty():
		for i: int in CloudMesh.SHAPES.size():
			_meshes.append(CloudMesh.build(i))
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = _meshes[shape]
	many.instance_count = places.size()
	for i: int in places.size():
		many.set_instance_transform(i, places[i])
	var out := MultiMeshInstance3D.new()
	out.multimesh = many
	out.material_override = _material
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return out
