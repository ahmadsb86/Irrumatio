class_name SmokeCloud
extends Node3D

## A smoke cloud filling SmokeThrow.cloud_box (a 1.5 m cube centred on the landing
## cell's centre), never rotated, so its sides stay parallel to the cell walls.
## From outside it is round clay puffs over a solid block (SmokePuffs); for a camera
## inside it, one closed mesh (models/src/smoke_cloud.scad) that shows only a calm
## cream. Opaque: the solid block alone decides what is hidden, the puffs are trimming.
## No collision: players walk through it and build in it. It pops out of the grenade
## with a skirt of puffs, holds, then shrinks away while the last puffs come loose, and
## frees itself. Every peer makes its own (player.gd pop_smoke); never sends RPCs.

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
const POP_PUFFS := 16
const LAST_PUFFS := 18
const PUFF_COLOR := Color("#dccbd6")

static var _material: ShaderMaterial

## The landing cell it is centred on; AiSight and AiSenses read it.
var base := Vector3.ZERO
var _age := 0.0
var _lifetime := SmokeThrow.CLOUD_TIME
var _body: MeshInstance3D
var _puffs: SmokePuffs
var _breaking := false
## The size it was last given, as a share of full.
var _share := -1.0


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
	_body.material_override = shared_material()
	_body.layers = WORLD_RENDER_LAYER
	_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_body)
	_puffs = SmokePuffs.new()
	add_child(_puffs)
	_apply_scale()
	_burst_out()


func _process(delta: float) -> void:
	_age += delta
	if _age >= _lifetime:
		queue_free()
		return
	if not _breaking and _age >= _lifetime - SHRINK_TIME:
		_breaking = true
		_come_loose()
	_apply_scale()


## Share of full size now: pops out fast, holds, shrinks away at the end.
func size_share() -> float:
	var grow := clampf(_age / POP_TIME, 0.0, 1.0)
	var shrink := clampf((_lifetime - _age) / SHRINK_TIME, 0.0, 1.0)
	var t := minf(1.0 - pow(1.0 - grow, 3.0), shrink * shrink * (3.0 - 2.0 * shrink))
	return lerpf(START_SCALE, 1.0, t)


# Puffs rolling out over the floor ahead of the cloud as it pops.
func _burst_out() -> void:
	if _camera_inside():
		return
	var puffs := ClayBurst.of(ClayBurst.Kind.PUFF)
	var count := ClayBurst.share_of(POP_PUFFS)
	for i in count:
		var way := Vector3.RIGHT.rotated(Vector3.UP, (i + randf_range(-0.3, 0.3)) * TAU / count)
		var low := randf_range(-0.42, -0.3) if i % 3 else randf_range(0.0, 0.4)
		var size := Vector3.ONE * randf_range(0.22, 0.42)
		puffs.add(way * 0.2 + Vector3.UP * low, way * randf_range(6.2, 8.0), size, randf_range(0.4, 0.6), PUFF_COLOR)
	puffs.go(self, global_position)


# Puffs left behind as the cloud draws in, each shrinking on its own.
func _come_loose() -> void:
	if _camera_inside():
		return
	var puffs := ClayBurst.of(ClayBurst.Kind.PUFF)
	for i in ClayBurst.share_of(LAST_PUFFS):
		var way := ClayBurst.scattered(-0.7)
		var size := Vector3.ONE * randf_range(0.28, 0.5)
		var speed := way * randf_range(0.2, 0.7) + Vector3.UP * 0.35
		puffs.add(way * randf_range(0.4, 0.62), speed, size, randf_range(0.4, SHRINK_TIME), PUFF_COLOR)
	puffs.go(self, global_position)


# From inside, only a calm cream shows: no puff in front of the eyes.
func _camera_inside() -> bool:
	var camera := get_viewport().get_camera_3d()
	return camera != null and SmokeThrow.cloud_box(base).grow(0.15).has_point(camera.global_position)


func _apply_scale() -> void:
	if _body == null:
		return
	var share := size_share()
	if share != _share:  # it holds one size for most of its life
		_share = share
		_body.scale = Vector3.ONE * share * VISUAL_SIZE / MODEL_SIZE
		_puffs.set_size(share * VISUAL_SIZE / MODEL_SIZE)
	var inside := _camera_inside()
	if inside != _body.visible or inside == _puffs.visible:
		_body.visible = inside
		_puffs.visible = not inside


## What the camera sees from inside (the loading screen shows it once).
static func shared_material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material
