class_name BuildFx
extends RefCounted

## Build and break animations for pieces, run on every peer by BuildWorld.
## Purely visual: they only touch the piece's meshes (never its collision or
## the registry), so gameplay is the same as without them.
##   pop_in:   a new piece's meshes grow in with a little overshoot and a mint
##             glow that fades.
##   break_up: a copy of a removed piece's meshes shrinks, drops and spins away
##             (the real piece is already gone).
##   mark_damaged: a piece one light hit from breaking turns a pinker purple.

const POP_TIME := 0.17
const POP_FROM := 0.35
const GLOW_COLOR := Color(0.45, 0.88, 0.72, 0.6)
const GLOW_TIME := 0.27
const BREAK_TIME := 0.19
const BREAK_DROP := 0.35
const BREAK_SPIN := 0.6
## Multiplies the purple texture of a damaged piece: a pinker, slightly darker purple.
const DAMAGED_TINT := Color(1.0, 0.62, 0.78)


static func pop_in(piece: Node3D) -> void:
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.albedo_color = GLOW_COLOR
	var tween := piece.create_tween().set_parallel()
	for mesh in _meshes(piece):
		var full := mesh.scale
		mesh.scale = full * POP_FROM
		mesh.material_overlay = glow
		tween.tween_property(mesh, "scale", full, POP_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(glow, "albedo_color:a", 0.0, GLOW_TIME)
	tween.chain().tween_callback(_clear_overlay.bind(piece))


## Call before the piece is freed: leaves a short-lived copy that breaks away.
static func break_up(piece: Node3D) -> void:
	var parent := piece.get_parent()
	if parent == null:
		return
	var debris := Node3D.new()
	debris.name = "Debris"
	parent.add_child(debris)
	debris.global_transform = piece.global_transform
	for mesh in _meshes(piece):
		var copy := MeshInstance3D.new()
		copy.mesh = mesh.mesh if mesh is MeshInstance3D else _csg_mesh(mesh)
		if copy.mesh == null:
			continue
		copy.material_override = mesh.material_override
		copy.transform = mesh.transform
		debris.add_child(copy)
	var tween := debris.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_property(debris, "scale", Vector3.ONE * 0.05, BREAK_TIME)
	tween.tween_property(debris, "position:y", debris.position.y - BREAK_DROP, BREAK_TIME)
	tween.tween_property(debris, "rotation:y", debris.rotation.y + BREAK_SPIN, BREAK_TIME)
	tween.chain().tween_callback(debris.queue_free)


## The piece's meshes take a tinted copy of their material (spawn floors are never damaged).
static func mark_damaged(piece: Node3D) -> void:
	for geometry in _meshes(piece):
		var mesh := geometry as MeshInstance3D
		if mesh == null:
			continue
		var mat := mesh.get_active_material(0) as StandardMaterial3D
		if mat == null:
			continue
		var tinted := mat.duplicate() as StandardMaterial3D
		tinted.albedo_color = mat.albedo_color * DAMAGED_TINT
		mesh.material_override = tinted


static func _meshes(piece: Node3D) -> Array[GeometryInstance3D]:
	var found: Array[GeometryInstance3D] = []
	for child in piece.get_children():
		var geometry := child as GeometryInstance3D
		if geometry and geometry.visible:
			found.append(geometry)
	return found


static func _csg_mesh(node: GeometryInstance3D) -> Mesh:
	var csg := node as CSGShape3D
	if csg == null:
		return null
	var meshes := csg.get_meshes()
	return meshes[1] as Mesh if meshes.size() > 1 else null


static func _clear_overlay(piece: Node3D) -> void:
	for mesh in _meshes(piece):
		mesh.material_overlay = null
