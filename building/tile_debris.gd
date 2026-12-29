class_name TileDebris
extends MultiMeshInstance3D

## What is left of a broken floor or ramp for a moment: a few clay chunks where the
## piece was, flying apart, tumbling and shrinking away. One draw call, no physics;
## frees itself. BuildFx.break_up makes it on every peer.

const CHUNK: ArrayMesh = preload("res://models/tile_chunk.obj")
const LIFETIME := 0.45
## The chunks lie in a 3 x 3 grid without its middle.
const GRID := 3
const SPACING := 0.33
const MIDDLE_DEPTH := 0.05
const OUTWARD := Vector2(0.9, 2.0)
const UPWARD := Vector2(0.2, 1.7)
const GRAVITY := 9.0
const SPIN := Vector2(4.0, 10.0)
## Room for the chunks' whole flight, so the engine needn't measure it every frame.
const REACH := AABB(Vector3(-2, -2.5, -2), Vector3(4, 4, 4))

var _starts: Array[Transform3D] = []
var _speeds: Array[Vector3] = []
var _spins: Array[Vector3] = []
var _age := 0.0


## `slant` is the shape of the piece compared to a floor, `material` what it wore.
static func make(slant: Transform3D, material: Material) -> TileDebris:
	var debris := TileDebris.new()
	debris.name = "Debris"
	debris.material_override = material
	debris._scatter(slant)
	return debris


func _scatter(slant: Transform3D) -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = REACH
	var tilt := Basis(slant.basis.get_rotation_quaternion())
	var half := (GRID - 1) * 0.5
	for i in GRID * GRID:
		var spot := Vector3(i % GRID - half, 0.0, floorf(i / float(GRID)) - half)
		if spot.is_zero_approx():
			continue
		var at := slant * (spot * SPACING + Vector3.DOWN * MIDDLE_DEPTH)
		_starts.append(Transform3D(tilt * Basis(Vector3.UP, randf() * TAU), at))
		var out := spot.normalized() * randf_range(OUTWARD.x, OUTWARD.y)
		_speeds.append(out + Vector3.UP * randf_range(UPWARD.x, UPWARD.y))
		var axis := Vector3(randf_range(-1, 1), randf_range(-0.4, 0.4), randf_range(-1, 1)) + Vector3.UP * 0.01
		_spins.append(axis.normalized() * randf_range(SPIN.x, SPIN.y))
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = CHUNK
	multimesh.instance_count = _starts.size()
	_place()


func _process(delta: float) -> void:
	_age += delta
	if _age >= LIFETIME:
		queue_free()
		return
	_place()


func _place() -> void:
	var share := _age / LIFETIME
	var size := 1.0 - share * share
	for i in _starts.size():
		var turn := Basis(_spins[i].normalized(), _spins[i].length() * _age)
		var at := _starts[i].origin + _speeds[i] * _age + Vector3.DOWN * GRAVITY * 0.5 * _age * _age
		multimesh.set_instance_transform(i, Transform3D((turn * _starts[i].basis).scaled(Vector3.ONE * size), at))
