class_name BuildFx
extends RefCounted

## Build and break animations for pieces, run on every peer by BuildWorld.
## Purely visual: they only touch the piece's meshes (never its collision or
## the registry), so gameplay is the same as without them.
##   pop_in:   a new piece's meshes grow in with a little overshoot and a mint
##             glow that fades.
##   break_up: a removed piece leaves a few clay chunks that fly apart and shrink
##             (TileDebris; the real piece is already gone).
##   mark_damaged: a piece one light hit from breaking turns pink and cracks.

const POP_TIME := 0.17
const POP_FROM := 0.35
const GLOW_COLOR := Color(0.45, 0.88, 0.72, 0.6)
const GLOW_TIME := 0.27
## Multiplies the purple clay of a damaged piece: a pinker, slightly darker purple.
const DAMAGED_TINT := Color(1.0, 0.62, 0.78)
const CRACKS_MESH: ArrayMesh = preload("res://models/tile_cracks.obj")
const CRACKS_NAME := "Cracks"
const CLAY: StandardMaterial3D = preload("res://models/clay.tres")
## A ramp is a floor slanted down along +X (models/src/_tile.scad).
const RAMP_SLANT := Transform3D(Vector3(1, -1, 0), Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(0, -0.5, 0))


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


## Call before the piece is freed: leaves its short-lived chunks.
static func break_up(piece: Node3D) -> void:
	var parent := piece.get_parent()
	if parent == null:
		return
	var material: Material = CLAY
	for geometry in _meshes(piece):
		if geometry is MeshInstance3D:
			material = (geometry as MeshInstance3D).get_active_material(0)
			break
	var debris := TileDebris.make(_slant(piece), material)
	parent.add_child(debris)
	debris.global_transform = piece.global_transform


## The piece's meshes take a tinted copy of their material and it gets cracks
## (spawn floors and mints are never damaged).
static func mark_damaged(piece: Node3D) -> void:
	if piece.has_node(CRACKS_NAME):
		return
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
	var cracks := MeshInstance3D.new()
	cracks.name = CRACKS_NAME
	cracks.mesh = CRACKS_MESH
	cracks.material_override = CLAY
	cracks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cracks.transform = _slant(piece)
	piece.add_child(cracks)


static func _slant(piece: Node3D) -> Transform3D:
	return RAMP_SLANT if piece is Ramp else Transform3D.IDENTITY


static func _meshes(piece: Node3D) -> Array[GeometryInstance3D]:
	var found: Array[GeometryInstance3D] = []
	for child in piece.get_children():
		var geometry := child as GeometryInstance3D
		if geometry and geometry.visible:
			found.append(geometry)
	return found


static func _clear_overlay(piece: Node3D) -> void:
	for mesh in _meshes(piece):
		mesh.material_overlay = null
