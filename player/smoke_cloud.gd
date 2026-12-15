class_name SmokeCloud
extends Node3D

## A smoke cloud filling SmokeThrow.cloud_box (3 x 3 x 3 cells): a lumpy
## block VISUAL_SIZE across, a touch bigger than the box, sitting on the
## landing cell's floor. It is never rotated, so its flat sides stay parallel
## to the cell walls; cartoon-shaded with flat grey blobs (smoke_cloud.gdshader). Opaque white, so nothing
## behind it shows, and drawn from inside too, so a camera in the cloud sees
## only white. It has no collision: players walk
## through it and build in it. It pops out of the grenade, holds, then
## shrinks away and frees itself. Every peer makes its own (player.gd
## pop_smoke); purely visual, never sends RPCs.

const WORLD_RENDER_LAYER := 1
## Seconds to pop out to full size, and to shrink away at the end.
const POP_TIME := 0.25
const SHRINK_TIME := 0.6
## The size it pops out from and shrinks back to (share of full).
const START_SCALE := 0.15
## The block's size (metres): the 3 m box plus a little, so it covers the
## pieces' edges without reaching far into the next cells.
const VISUAL_SIZE := SmokeThrow.CLOUD_CELLS + 0.1
## Mesh subdivisions per side, so the shader can lump it.
const SUBDIVISIONS := 36
const SHADER := preload("res://player/smoke_cloud.gdshader")

static var _material: ShaderMaterial

var _age := 0.0
var _lifetime := SmokeThrow.CLOUD_TIME
var _body: MeshInstance3D


## Every peer: fill the cell `base`, from now for `lifetime` seconds.
func pop(base: Vector3, lifetime := SmokeThrow.CLOUD_TIME) -> void:
	_lifetime = lifetime
	top_level = true
	var box := SmokeThrow.cloud_box(base)
	# Centred over the cell, resting on its floor.
	global_position = Vector3(box.get_center().x, box.position.y + VISUAL_SIZE * 0.5, box.get_center().z)
	global_basis = Basis.IDENTITY  # grid-aligned whatever the thrower faced
	_body = MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * VISUAL_SIZE
	mesh.subdivide_width = SUBDIVISIONS
	mesh.subdivide_height = SUBDIVISIONS
	mesh.subdivide_depth = SUBDIVISIONS
	_body.mesh = mesh
	_body.material_override = _shared_material()
	_body.layers = WORLD_RENDER_LAYER
	_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_body)
	_apply_scale()


func _process(delta: float) -> void:
	_age += delta
	if _age >= _lifetime:
		queue_free()
		return
	_apply_scale()


## Share of full size now: pops out fast, holds, shrinks away at the end.
func size_share() -> float:
	var grow := clampf(_age / POP_TIME, 0.0, 1.0)
	var shrink := clampf((_lifetime - _age) / SHRINK_TIME, 0.0, 1.0)
	var t := minf(1.0 - pow(1.0 - grow, 3.0), shrink * shrink * (3.0 - 2.0 * shrink))
	return lerpf(START_SCALE, 1.0, t)


func _apply_scale() -> void:
	if _body:
		_body.scale = Vector3.ONE * size_share()


static func _shared_material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material
