class_name SmokeCloud
extends Node3D

## A smoke cloud filling SmokeThrow.cloud_box (a 1.5 m cube centred on the
## landing cell's centre): clay puffs grown together over a solid block
## (models/src/smoke_cloud.scad), a touch bigger than the box. It is never rotated,
## so its sides stay parallel to the cell walls.
## Opaque, so nothing behind it shows, and drawn from inside too
## (smoke_cloud.gdshader), so a camera in the cloud sees only a calm cream. It
## has no collision: players walk through it and build in it. It pops out of
## the grenade, holds, then shrinks away and frees itself. Every peer makes
## its own (player.gd pop_smoke); purely visual, never sends RPCs.

const WORLD_RENDER_LAYER := 1
## Seconds to pop out to full size, and to shrink away at the end.
const POP_TIME := 0.25
const SHRINK_TIME := 0.6
## The size it pops out from and shrinks back to (share of full).
const START_SCALE := 0.15
## The cloud's nominal size (metres): the box plus a little. The solid block in it
## is the box itself, and the puffs' tops stand up to 0.15 m out of the box.
const VISUAL_SIZE := SmokeThrow.CLOUD_SIZE + 0.1
## The size models/smoke_cloud.obj is made for.
const MODEL_SIZE := 1.6
const MESH := preload("res://models/smoke_cloud.obj")
const SHADER := preload("res://player/smoke_cloud.gdshader")

static var _material: ShaderMaterial

## The landing cell it is centred on; AiSight and AiSenses read it.
var base := Vector3.ZERO
var _age := 0.0
var _lifetime := SmokeThrow.CLOUD_TIME
var _body: MeshInstance3D


## Every peer: fill around the cell `cell`, from now for `lifetime` seconds.
func pop(cell: Vector3, lifetime := SmokeThrow.CLOUD_TIME) -> void:
	_lifetime = lifetime
	base = cell
	top_level = true
	var box := SmokeThrow.cloud_box(cell)
	global_position = box.get_center()  # the landing cell's centre
	global_basis = Basis.IDENTITY  # grid-aligned whatever the thrower faced
	_body = MeshInstance3D.new()
	_body.mesh = MESH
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
		_body.scale = Vector3.ONE * size_share() * VISUAL_SIZE / MODEL_SIZE


static func _shared_material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material
