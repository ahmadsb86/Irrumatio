class_name SpawnBanMarks
extends MultiMeshInstance3D

## A small faint X on every square too close to a spawn for a teleporter
## (TeleportRules.near_spawn): on the floor built there, or where one would lie. A child
## of TeleportView on every peer, the same for both teams. It only reads, and sends no RPCs.

const IN_AIR := Color(1.0, 1.0, 1.0, 0.24)
## Stronger on a floor, whose sunlit clay is nearly as light as the mark.
const ON_FLOOR := Color(1.0, 1.0, 1.0, 0.6)
## Half an arm's length and width, in metres.
const ARM := 0.1
const HALF_WIDTH := 0.011
## Clear of the floor it lies on.
const LIFT := 0.012

static var _mesh: ArrayMesh

## BuildWorld.version when the marks were last placed.
var _placed_for := -1


func _init() -> void:
	name = "SpawnBanMarks"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = _shared_mesh()


func _process(_delta: float) -> void:
	if not get_parent() is TeleportView:
		return  # the loading screen's
	var builds := BuildWorld.of(get_tree())
	if builds.version != _placed_for:
		_placed_for = builds.version
		show_at(spots(builds.registry), builds.registry)


## Where the marks lie among these pieces: none on a ramp, which takes no teleporter anyway.
static func spots(registry: Dictionary) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for square in TeleportRules.banned_cells():
		var at := square
		var kind := PlacementRules.FLOOR
		for level in PlacementRules.BUILD_LEVELS + 1:
			var cell := square + Vector3.UP * level
			if registry.has(cell):
				at = cell
				kind = String(registry[cell]).get_slice(":", 0)
		if kind == PlacementRules.FLOOR:
			out.append(at)
	return out


## `registry` tells which of them lie on a floor.
func show_at(cells: Array[Vector3], registry: Dictionary = {}) -> void:
	multimesh.instance_count = cells.size()
	for i in cells.size():
		multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, cells[i] + Vector3.UP * LIFT))
		multimesh.set_instance_color(i, ON_FLOOR if registry.has(cells[i]) else IN_AIR)


# One outline of eight corners and the four inner ones, so the middle isn't drawn twice.
static func _shared_mesh() -> ArrayMesh:
	if _mesh:
		return _mesh
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for turn in 4:
		var way := Vector3(1, 0, 1).normalized().rotated(Vector3.UP, turn * PI * 0.5)
		var side := way.cross(Vector3.UP) * HALF_WIDTH
		var near := way * HALF_WIDTH
		var far := way * ARM
		for corner: Vector3 in [near - side, far - side, far + side, near - side, far + side, near + side]:
			tool.add_vertex(corner)
	for corner: Vector3 in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1)]:
		tool.add_vertex(_inner(corner))
	for corner: Vector3 in [Vector3(-1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]:
		tool.add_vertex(_inner(corner))
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	tool.set_material(material)
	_mesh = tool.commit()
	return _mesh


# A corner of the square in the middle, which is turned the way the arms are.
static func _inner(corner: Vector3) -> Vector3:
	return corner.rotated(Vector3.UP, PI * 0.25) * HALF_WIDTH
