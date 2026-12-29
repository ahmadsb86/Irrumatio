class_name BuildFx
extends RefCounted

## Build and break animations for pieces, run on every peer by BuildWorld.
## Purely visual: they only touch the piece's meshes (never its collision or
## the registry), so gameplay is the same as without them.
##   pop_in:   a new piece's meshes snap out to full size under a mint glow that
##             fades, and a few crumbs are squeezed out along its edges.
##   break_up: a removed piece cracks into pieces that fly away from whoever broke it
##             (TileDebris) in a little dust; the real piece is already gone.
##   mark_damaged: a piece one light hit from breaking turns pink and cracks.

const POP_TIME := 0.17
const POP_FROM := 0.35
const PRESSED_CRUMBS := 8
const BREAK_PUFFS := 7
const EDGE_COLOR := Color("#a59be6")
const DUST_COLOR := Color("#c3b8ea")
## A player further off than this (metres) didn't break the piece by hand.
const HITTER_WITHIN := 3.0
const GLOW_COLOR := Color(0.45, 0.88, 0.72, 0.6)
const GLOW_TIME := 0.27
## Multiplies the purple clay of a damaged piece: a pinker, slightly darker purple.
const DAMAGED_TINT := Color(1.0, 0.62, 0.78)
const CRACKS_MESH: ArrayMesh = preload("res://models/tile_cracks.obj")
const CRACKS_NAME := "Cracks"
const CLAY: StandardMaterial3D = preload("res://models/clay.tres")
## A ramp is a floor slanted down along +X (models/src/_tile.scad).
const RAMP_SLANT := Transform3D(Vector3(1, -1, 0), Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(0, -0.5, 0))

const GLOW_SHADER := """
shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;
instance uniform float glow = 0.0;
uniform vec3 color : source_color = vec3(1.0);
void fragment() {
	ALBEDO = color;
	ALPHA = glow;
}
"""

static var _glow: ShaderMaterial


static func pop_in(piece: Node3D) -> void:
	var glow := _glow_material()
	var tween := piece.create_tween().set_parallel()
	for mesh in _meshes(piece):
		var full := mesh.scale
		mesh.scale = full * POP_FROM
		mesh.material_overlay = glow
		mesh.set_instance_shader_parameter("glow", GLOW_COLOR.a)
		tween.tween_property(mesh, "scale", full, POP_TIME).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		tween.tween_method(_set_glow.bind(mesh), GLOW_COLOR.a, 0.0, GLOW_TIME)
	tween.chain().tween_callback(_clear_overlay.bind(piece))
	if piece.is_inside_tree():
		_press_out(piece)


## Call before the piece is freed: leaves its short-lived pieces.
static func break_up(piece: Node3D) -> void:
	var parent := piece.get_parent()
	if parent == null:
		return
	var material: Material = CLAY
	for geometry in _meshes(piece):
		if geometry is MeshInstance3D and geometry.name != CRACKS_NAME:
			material = (geometry as MeshInstance3D).get_active_material(0)
			break
	var debris := TileDebris.make(_slant(piece), material)
	parent.add_child(debris)
	debris.global_transform = piece.global_transform * debris.transform
	if not debris.is_inside_tree():
		return
	debris.knock(_away_from_nearest(piece))
	_add_dust(piece)


# Clay squeezed out along the edges as the piece lands in its place.
static func _press_out(piece: Node3D) -> void:
	var slant := _slant(piece)
	var crumbs := ClayBurst.of(ClayBurst.Kind.CRUMB)
	for i in ClayBurst.share_of(PRESSED_CRUMBS):
		var side := Vector3.RIGHT.rotated(Vector3.UP, i * PI * 0.5)
		var spot := side * 0.5 + side.cross(Vector3.UP) * randf_range(-0.45, 0.45)
		var at := piece.global_basis * (slant * spot)
		var speed := piece.global_basis * side * randf_range(0.7, 1.5) + Vector3.UP * randf_range(0.5, 1.3)
		crumbs.add(
			at, speed, Vector3.ONE * randf_range(0.025, 0.05), randf_range(0.25, 0.4), EDGE_COLOR, ClayBurst.NO_FLOOR
		)
	crumbs.go(piece.get_parent(), piece.global_position)


static func _add_dust(piece: Node3D) -> void:
	var slant := _slant(piece)
	var dust := ClayBurst.of(ClayBurst.Kind.PUFF)
	for i in ClayBurst.share_of(BREAK_PUFFS):
		var spot := Vector3(randf_range(-0.35, 0.35), -0.05, randf_range(-0.35, 0.35))
		var speed := ClayBurst.scattered(-0.3) * randf_range(0.8, 2.0)
		var size := Vector3.ONE * randf_range(0.12, 0.24)
		dust.add(piece.global_basis * (slant * spot), speed, size, randf_range(0.3, 0.5), DUST_COLOR)
	dust.go(piece.get_parent(), piece.global_position)


# The way a blow from the nearest player pushes: every peer works it out for itself.
static func _away_from_nearest(piece: Node3D) -> Vector3:
	var nearest := Vector3.ZERO
	var least := INF
	for node: Node in piece.get_tree().get_nodes_in_group("players"):
		var from := piece.global_position - (node as Node3D).global_position
		if from.length() < least:
			least = from.length()
			nearest = from
	return nearest.normalized() if least < HITTER_WITHIN else Vector3.ZERO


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


static func _set_glow(amount: float, mesh: GeometryInstance3D) -> void:
	mesh.set_instance_shader_parameter("glow", amount)


static func _glow_material() -> ShaderMaterial:
	if _glow == null:
		_glow = ShaderMaterial.new()
		_glow.shader = Shader.new()
		_glow.shader.code = GLOW_SHADER
		_glow.set_shader_parameter("color", GLOW_COLOR)
	return _glow


static func _clear_overlay(piece: Node3D) -> void:
	for mesh in _meshes(piece):
		mesh.material_overlay = null
