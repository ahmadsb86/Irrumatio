class_name TeleportModel
extends RefCounted

## The small plate a teleport piece is in the hand and on the HUD's icons: dark,
## with the piece's shape glowing on both faces. Built in code, one scene per
## kind, shared. Owning peer only.

const PLATE := Vector3(0.17, 0.17, 0.018)
## Plate's middle above the hand's grip.
const GRIP := 0.12
const BAR := 0.02
const RAISED := 0.026
const HELD_RENDER_LAYER := 16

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
	var shell := StandardMaterial3D.new()
	shell.albedo_color = Color(0.13, 0.15, 0.18)
	shell.metallic = 0.6
	shell.roughness = 0.4
	var glow := StandardMaterial3D.new()
	glow.albedo_color = HudStyle.ACCENT
	glow.emission_enabled = true
	glow.emission = HudStyle.ACCENT
	glow.emission_energy_multiplier = 1.6
	_add_box(root, PLATE, Vector2.ZERO, 0.0, shell)
	var reach := PLATE.x * 0.8
	match kind:
		TeleportPiece.CROSS:
			_add_box(root, Vector3(reach, BAR, RAISED), Vector2.ZERO, PI * 0.25, glow)
			_add_box(root, Vector3(reach, BAR, RAISED), Vector2.ZERO, -PI * 0.25, glow)
		TeleportPiece.ORTHO:
			_add_box(root, Vector3(reach, BAR, RAISED), Vector2.ZERO, 0.0, glow)
			_add_box(root, Vector3(reach, BAR, RAISED), Vector2.ZERO, PI * 0.5, glow)
		_:
			var side := reach * 0.42
			for i in 4:
				var turn := PI * 0.5 * i
				_add_box(root, Vector3(side * 2.0 + BAR, BAR, RAISED), Vector2(0.0, side).rotated(turn), turn, glow)
			_add_box(root, Vector3(BAR * 1.8, BAR * 1.8, RAISED), Vector2.ZERO, 0.0, glow)
	return root


static func _add_box(root: Node3D, size: Vector3, at: Vector2, turn: float, material: Material) -> void:
	var box := BoxMesh.new()
	box.size = size
	var part := MeshInstance3D.new()
	part.mesh = box
	part.material_override = material
	part.layers = HELD_RENDER_LAYER
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.position = Vector3(at.x, GRIP + at.y, 0.0)
	part.rotation.z = turn
	root.add_child(part)
	part.owner = root
