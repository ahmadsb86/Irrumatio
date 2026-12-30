class_name ClayBurst
extends MultiMeshInstance3D

## A handful of clay bits thrown out at once: the one thing nearly every effect is
## made of. Fill it with add(), then go(): it plays, and frees itself. One draw call,
## and the graphics card flies the bits (clay_burst.gdshader). Purely visual, every
## peer: no collision, no RPCs.
##
##   PUFF    a round puff that slows down in the air: smoke, dust
##   CRUMB   a lump that falls, lands on the floor under it and hops once
##   SLIVER  a splinter that shoots out and is gone

enum Kind { PUFF, CRUMB, SLIVER }

const WORLD_RENDER_LAYER := 1
const SHADER := preload("res://effects/clay_burst.gdshader")
## What the shader gets for each kind.
const LOOKS: Dictionary[Kind, Dictionary] = {
	Kind.PUFF:
	{
		"falls": 0.0,
		"gravity": -0.25,
		"drag": 5.5,
		"spin": 2.2,
		"grown_by": 0.22,
		"shrinks_from": 0.3,
		"glow": 0.3,
	},
	Kind.CRUMB: {"falls": 1.0, "gravity": 11.0, "drag": 1.6, "spin": 11.0, "shrinks_from": 0.55, "glow": 0.3},
	Kind.SLIVER: {"falls": 0.0, "gravity": 0.0, "drag": 14.0, "spin": 0.0, "shrinks_from": 0.12, "glow": 0.7},
}
## Metres a bit can get from where the burst started.
const REACH := 4.0
## "No floor under it" for a crumb.
const NO_FLOOR := 99.0
## How far down a crumb looks for a floor.
const LEVELS_DOWN := 3
const FLOATS := 20
## Share of the bits that are really made on each kind of PC.
const SHARES: Dictionary[Graphics.Level, float] = {
	Graphics.Level.FAST: 0.5,
	Graphics.Level.LOW: 0.5,
	Graphics.Level.MEDIUM: 0.75,
	Graphics.Level.HIGH: 1.0,
}

static var _materials: Dictionary[Kind, ShaderMaterial] = {}

var _kind := Kind.PUFF
var _bits: Array[PackedFloat32Array] = []
var _age := 0.0
var _ends := 0.0


static func of(kind: Kind) -> ClayBurst:
	var burst := ClayBurst.new()
	burst._kind = kind
	burst.top_level = true
	burst.layers = WORLD_RENDER_LAYER
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.custom_aabb = AABB(-Vector3.ONE * REACH, Vector3.ONE * REACH * 2.0)
	burst.material_override = material_of(kind)
	return burst


## How many of `count` bits to make here (at least one).
static func share_of(count: int) -> int:
	return maxi(roundi(count * SHARES[Graphics.level]), 1)


## One bit: from `at` (metres from the burst's middle), flying at `speed`, `size` metres
## across, for `life` seconds. `extra` is a crumb's way down to its floor (floor_under),
## and for the others how many seconds after the start it comes.
func add(at: Vector3, speed: Vector3, size: Vector3, life: float, color: Color, extra := 0.0) -> void:
	var turn := Basis(Quaternion.from_euler(Vector3(randf(), randf(), randf()) * TAU))
	if _kind == Kind.SLIVER:
		turn = along(speed)
	_put(Transform3D(turn.scaled_local(size), at), speed, life, color, extra)


## Starts it at `where`, under `parent`. Returns itself.
func go(parent: Node, where: Vector3) -> ClayBurst:
	var floats := PackedFloat32Array()
	for bit in _bits:
		floats.append_array(bit)
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = _mesh_of(_kind)
	multimesh.instance_count = _bits.size()
	multimesh.buffer = floats
	_bits.clear()
	parent.add_child(self)
	global_transform = Transform3D(Basis.IDENTITY, where)
	set_instance_shader_parameter("age", 0.0)
	return self


func _process(delta: float) -> void:
	_age += delta
	if _age >= _ends:
		queue_free()
		return
	set_instance_shader_parameter("age", _age)


## Metres from `point` down to the top of the nearest built floor under it, or NO_FLOOR.
static func floor_under(tree: SceneTree, point: Vector3) -> float:
	var world := tree.root.get_node_or_null(BuildWorld.NODE_NAME) as BuildWorld
	if world == null:
		return NO_FLOOR
	var top := floorf(point.y + 0.02)
	for down in LEVELS_DOWN:
		if world.registry.get(Vector3(roundf(point.x), top - down, roundf(point.z))) == PlacementRules.FLOOR:
			return maxf(point.y - top + down, 0.0)
	return NO_FLOOR


## A direction somewhere on a ball, no lower than `lowest` (-1 = anywhere, 0 = only up).
static func scattered(lowest := -1.0) -> Vector3:
	var y := randf_range(lowest, 1.0)
	return Vector3(sqrt(1.0 - y * y), y, 0.0).rotated(Vector3.UP, randf() * TAU)


## Y along `way`.
static func along(way: Vector3) -> Basis:
	if way.length_squared() < 0.0001:
		return Basis.IDENTITY
	var y := way.normalized()
	var x := y.cross(Vector3.UP if absf(y.y) < 0.9 else Vector3.RIGHT).normalized()
	return Basis(x, y, x.cross(y))


static func material_of(kind: Kind) -> ShaderMaterial:
	if not _materials.has(kind):
		var material := ShaderMaterial.new()
		material.shader = SHADER
		for key: String in LOOKS[kind]:
			material.set_shader_parameter(key, LOOKS[kind][key])
		_materials[kind] = material
	return _materials[kind]


static func _mesh_of(kind: Kind) -> ArrayMesh:
	match kind:
		Kind.PUFF:
			return ClayShapes.puff()
		Kind.CRUMB:
			return ClayShapes.crumb()
	return ClayShapes.sliver()


func _put(place: Transform3D, speed: Vector3, life: float, color: Color, extra: float) -> void:
	var b := place.basis
	var o := place.origin
	var c := color.srgb_to_linear()
	var bit := PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z])
	bit.append_array([c.r, c.g, c.b, extra, speed.x, speed.y, speed.z, life])
	assert(bit.size() == FLOATS)
	_bits.append(bit)
	_ends = maxf(_ends, life + (0.0 if _kind == Kind.CRUMB else extra))
