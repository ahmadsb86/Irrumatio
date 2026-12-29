class_name ImpulseBlast
extends Node3D

## The impulse grenade going off: a ball of blue clay plates that snaps out to
## the blast's reach (ImpulseThrow.RADIUS) and flips away plate by plate, splinters
## racing ahead of it, chips of the grenade dropping to the floor, a low skirt of
## dust and a flash at its centre. The plates have no backs, so whoever stands in the
## blast can still see. Every peer shows its own (player.gd impulse_blast); purely
## visual, never sends RPCs.

const WORLD_RENDER_LAYER := 1
const COLOR := Color(0.3, 0.7, 1.0)
## The plates' two blues, and the grenade's own (models/src/impulse_grenade.scad).
const PLATE_COLORS: Array[Color] = [Color("#7fd8ff"), Color("#6fb7e8")]
const CHIP_COLOR := Color("#3d6fae")
## The plates' time, and how long the last bit of clay takes.
const TIME := 0.36
const LIFETIME := 0.75
const START_SCALE := 0.2
const FLASH_ENERGY := 3.0
const SHADER := preload("res://player/impulse_blast.gdshader")
## How thick the plates are, as a share of the ball's radius.
const PLATE_THICKNESS := 0.05
const CHIPS := 14
const SPLINTERS := 14
const PUFFS := 18
const DUST_COLOR := Color("#a9cbe2")

static var _mesh: ArrayMesh

var _age := 0.0
var _shell: MeshInstance3D
var _material: ShaderMaterial
var _flash: OmniLight3D


## Every peer: show the blast at `pos`.
func go_off(pos: Vector3) -> void:
	top_level = true
	global_position = pos
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_shell = MeshInstance3D.new()
	_shell.mesh = _pieces()
	_shell.material_override = _material
	_shell.layers = WORLD_RENDER_LAYER
	_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader moves the pieces, so the mesh's own box says too little.
	_shell.custom_aabb = AABB(-Vector3.ONE, Vector3.ONE * 2.0).grow(0.5)
	add_child(_shell)
	_flash = OmniLight3D.new()
	_flash.light_color = COLOR
	_flash.light_energy = FLASH_ENERGY
	_flash.omni_range = ImpulseThrow.RADIUS * 3.0
	add_child(_flash)
	_throw_clay()
	_tick(0.0)


# Clay thrown out by the blast, the graphics card flies it.
func _throw_clay() -> void:
	var chips := ClayBurst.of(ClayBurst.Kind.CRUMB)
	var under := ClayBurst.floor_under(get_tree(), global_position + Vector3.UP * 0.05)
	for i in ClayBurst.share_of(CHIPS):
		var speed := ClayBurst.scattered(0.15) * randf_range(2.2, 4.2) + Vector3.UP * 0.8
		var color := CHIP_COLOR if i % 3 else PLATE_COLORS[0]
		chips.add(
			Vector3.UP * 0.06, speed, Vector3.ONE * randf_range(0.05, 0.12), randf_range(0.45, LIFETIME), color, under
		)
	chips.go(self, global_position)
	var splinters := ClayBurst.of(ClayBurst.Kind.SLIVER)
	for i in ClayBurst.share_of(SPLINTERS):
		var way := ClayBurst.scattered(-0.1)
		var length := randf_range(0.2, 0.42)
		var size := Vector3(length * 0.3, length, length * 0.3)
		splinters.add(way * 0.25, way * randf_range(9.0, 12.0), size, randf_range(0.16, 0.24), PLATE_COLORS[0])
	splinters.go(self, global_position)
	if under >= ClayBurst.NO_FLOOR:
		return
	var skirt := ClayBurst.of(ClayBurst.Kind.PUFF)
	var count := ClayBurst.share_of(PUFFS)
	for i in count:
		var way := Vector3.RIGHT.rotated(Vector3.UP, (i + randf_range(-0.3, 0.3)) * TAU / count)
		var speed := way * randf_range(3.0, 5.4) + Vector3.UP * randf_range(0.1, 0.5)
		var size := Vector3.ONE * randf_range(0.12, 0.4)
		skirt.add(way * 0.15 + Vector3.UP * (0.05 - under), speed, size, randf_range(0.42, 0.62), DUST_COLOR)
	skirt.go(self, global_position)


func _process(delta: float) -> void:
	_tick(delta)


func _tick(delta: float) -> void:
	_age += delta
	if _age >= LIFETIME:
		queue_free()
		return
	var t := minf(_age / TIME, 1.0)
	_shell.visible = t < 1.0
	_flash.visible = t < 1.0
	var out := lerpf(START_SCALE, 1.0, 1.0 - pow(1.0 - t, 4.0))
	_material.set_shader_parameter("progress", t)
	_material.set_shader_parameter("reach", ImpulseThrow.RADIUS * out)
	_flash.light_energy = FLASH_ENERGY * (1.0 - t) * (1.0 - t)


# Every plate in one mesh of radius 1, made once; the shader moves them.
static func _pieces() -> ArrayMesh:
	if _mesh:
		return _mesh
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	var random := RandomNumberGenerator.new()
	random.seed = 5
	for face in _ball_faces():
		_add_plate(tool, face, PLATE_COLORS[random.randi() % PLATE_COLORS.size()])
	_mesh = tool.commit()
	return _mesh


# An icosahedron with each side cut in four: 80 triangles on a ball of radius 1.
static func _ball_faces() -> Array[PackedVector3Array]:
	var ring: Array[Vector3] = []
	for i in 10:
		var height := 0.5 if i % 2 == 0 else -0.5
		ring.append(Vector3(1.0, height, 0.0).normalized().rotated(Vector3.UP, i * TAU / 10.0))
	var big: Array[PackedVector3Array] = []
	for i in 10:
		var pole := Vector3.UP if i % 2 == 0 else Vector3.DOWN
		big.append(PackedVector3Array([ring[i], ring[(i + 1) % 10], ring[(i + 2) % 10]]))
		big.append(PackedVector3Array([ring[i], ring[(i + 2) % 10], pole]))
	var faces: Array[PackedVector3Array] = []
	for f in big:
		var ab := (f[0] + f[1]).normalized()
		var bc := (f[1] + f[2]).normalized()
		var ca := (f[2] + f[0]).normalized()
		faces.append(PackedVector3Array([f[0], ab, ca]))
		faces.append(PackedVector3Array([ab, f[1], bc]))
		faces.append(PackedVector3Array([ca, bc, f[2]]))
		faces.append(PackedVector3Array([ab, bc, ca]))
	return faces


# A plate's outside and its three edges, but no back.
static func _add_plate(tool: SurfaceTool, face: PackedVector3Array, color: Color) -> void:
	var middle := (face[0] + face[1] + face[2]) / 3.0
	var piece := Color(middle.x, middle.y, middle.z, absf(sin(middle.x * 37.0 + middle.y * 91.0 + middle.z * 53.0)))
	_add_triangle(tool, face[0], face[1], face[2], middle, color, piece)
	for i in 3:
		var a := face[i]
		var b := face[(i + 1) % 3]
		var deep_a := a * (1.0 - PLATE_THICKNESS)
		var deep_b := b * (1.0 - PLATE_THICKNESS)
		var outward := (a + b) * 0.5 - middle
		_add_triangle(tool, a, b, deep_b, outward, color.darkened(0.25), piece)
		_add_triangle(tool, a, deep_b, deep_a, outward, color.darkened(0.25), piece)


# One flat triangle, turned to face `outward`.
static func _add_triangle(
	tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3, color: Color, piece: Color
) -> void:
	var normal := (b - a).cross(c - a).normalized()
	var points: Array[Vector3] = [a, c, b]  # Godot's fronts wind clockwise
	if normal.dot(outward) < 0.0:
		normal = -normal
		points = [a, b, c]
	for point in points:
		tool.set_normal(normal)
		tool.set_color(color.srgb_to_linear())
		tool.set_custom(0, piece)
		tool.add_vertex(point)
