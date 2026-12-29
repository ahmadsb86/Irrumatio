class_name TeleportModel
extends RefCounted

## The small teleport marker in the hand and on the HUD's icons: a short pale
## grip with the piece's shape (TeleportEmblem) and its core on top, facing +Z.
## Built in code, one scene per kind, shared. Owning peer only.

## Middle of the shape above the hand's grip, and its size against the real one.
const TIP := 0.125
const SCALE := 0.62
const GRIP_RADIUS := 0.0085
const GRIP_SEGMENTS := 10
const CORE_RADIUS := 0.026
const CORE_SEGMENTS := 16
const ICON_HALF_WIDTH := 0.13
const HELD_RENDER_LAYER := 16
const CORE_COLOR := Color(0.94, 1.0, 0.98)

static var _scenes: Dictionary[String, PackedScene] = {}


static func scene(kind: String) -> PackedScene:
	if not _scenes.has(kind):
		var root := _build(kind)
		_scenes[kind] = PackedScene.new()
		_scenes[kind].pack(root)
		root.free()
	return _scenes[kind]


static func _build(kind: String) -> Node3D:
	var root := Node3D.new()
	root.name = "TeleportItem"
	var pale := StandardMaterial3D.new()
	pale.albedo_color = FlagModel.POLE_COLOR
	pale.roughness = 0.6
	var grip := CylinderMesh.new()
	grip.top_radius = GRIP_RADIUS
	grip.bottom_radius = GRIP_RADIUS
	grip.height = TIP - TeleportEmblem.stem_of(kind) * SCALE
	grip.radial_segments = GRIP_SEGMENTS
	grip.rings = 0
	_add_part(root, grip, pale, grip.height * 0.5)
	var emblem := _add_part(root, TeleportEmblem.mesh_of(kind), TeleportEmblem.held_material(), TIP)
	emblem.scale = Vector3.ONE * SCALE
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = CORE_COLOR
	var core := SphereMesh.new()
	core.radius = CORE_RADIUS
	core.height = CORE_RADIUS * 2.0
	core.radial_segments = CORE_SEGMENTS
	core.rings = CORE_SEGMENTS >> 1
	_add_part(root, core, glow, TIP)
	_add_part(root, _icon_frame(), glow, TIP)
	return root


# Draws nothing (a triangle without area). IconRenderer fits a model by the
# diagonal of its bounds, which would cut off the top of something this square.
static func _icon_frame() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var side := Vector3.RIGHT * ICON_HALF_WIDTH
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([-side, side, side])
	var frame := ArrayMesh.new()
	frame.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return frame


static func _add_part(root: Node3D, mesh: Mesh, material: Material, height: float) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.layers = HELD_RENDER_LAYER
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.position.y = height
	root.add_child(part)
	part.owner = root
	return part
