class_name SmokePuffs
extends MultiMeshInstance3D

## A smoke cloud (SmokeCloud) seen from outside: round clay puffs, slowly turning, over
## a solid block that is exactly SmokeThrow.CLOUD_SIZE, so nothing shows through. The
## puffs reach no further than the mesh the cloud shows from inside. Every cloud is
## covered the same way, so all share one MultiMesh. Every peer.

const WORLD_RENDER_LAYER := 1
const SHADER := preload("res://effects/smoke_puffs.gdshader")
## How far out they get (metres).
const REACH := 0.87
## Puffs of a corner, an edge and a face: how big, and how many on each. A bigger one
## could not reach over the block's corner without getting too far out.
const CORNER_RADIUS := Vector2(0.25, 0.28)
const EDGE_RADIUS := Vector2(0.28, 0.4)
const FACE_RADIUS := Vector2(0.24, 0.46)
const PER_EDGE := 2
const PER_FACE := 5
## How far from the middle of an edge or a face they are scattered.
const SCATTER := 0.52
const SEED := 21

static var _covering: MultiMesh
static var _material: ShaderMaterial
static var _box: BoxMesh

var _block := MeshInstance3D.new()


func _init() -> void:
	if _covering == null:
		_covering = _cover()
		_box = BoxMesh.new()
		_box.size = Vector3.ONE * SmokeThrow.CLOUD_SIZE
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	multimesh = _covering
	material_override = _material
	layers = WORLD_RENDER_LAYER
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # the block's shadow is enough
	_block.mesh = _box
	_block.material_override = _material
	_block.layers = WORLD_RENDER_LAYER
	add_child(_block)


## The cloud's size now, as a share of full.
func set_size(share: float) -> void:
	scale = Vector3.ONE * share
	for part: GeometryInstance3D in [self, _block]:
		part.set_instance_shader_parameter("to_cloud", global_position)
		part.set_instance_shader_parameter("cloud_scale", share)


static func _cover() -> MultiMesh:
	var random := RandomNumberGenerator.new()
	random.seed = SEED
	var places: Array[Transform3D] = []
	for x: int in [-1, 0, 1]:
		for y: int in [-1, 0, 1]:
			for z: int in [-1, 0, 1]:
				_add_puffs(places, Vector3(x, y, z), random)
	var made := MultiMesh.new()
	made.transform_format = MultiMesh.TRANSFORM_3D
	made.use_custom_data = true
	made.mesh = ClayShapes.round_puff()
	made.instance_count = places.size()
	for i in places.size():
		made.set_instance_transform(i, places[i])
		made.set_instance_custom_data(i, Color(random.randf(), 1.0, 0.0, 0.0))
	return made


# `side` points at a corner (three ones), an edge (two) or a face (one).
static func _add_puffs(places: Array[Transform3D], side: Vector3, random: RandomNumberGenerator) -> void:
	var ones := int(side.length_squared())
	if ones == 0:
		return
	var sizes: Vector2 = [FACE_RADIUS, EDGE_RADIUS, CORNER_RADIUS][ones - 1]
	var count: int = [PER_FACE, PER_EDGE, 1][ones - 1]
	var turned := random.randf()
	for i in count:
		var radius := random.randf_range(sizes.x, sizes.y)
		# Round the middle of a face, or along an edge.
		var angle := (turned + float(i) / count) * TAU
		var spread := Vector2(cos(angle), sin(angle)) * random.randf_range(0.5, 1.0) * SCATTER
		if ones == 2:
			spread = Vector2.ONE * ((i + random.randf_range(0.2, 0.8)) / count - 0.5) * SCATTER * 2.0
		var at := side * (REACH - radius)
		var used := 0
		for axis in 3:
			if side[axis] == 0.0:
				at[axis] = spread[used]
				used += 1
		var turn := Basis(Quaternion.from_euler(Vector3(random.randf(), random.randf(), random.randf()) * TAU))
		places.append(Transform3D(turn.scaled(Vector3.ONE * radius * 2.0), at))
