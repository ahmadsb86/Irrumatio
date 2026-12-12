class_name SmokeCloud
extends Node3D

## A smoke cloud filling exactly one grid cell (SmokeThrow.cloud_box):
## opaque white, so nothing behind it shows, and drawn from inside too, so a
## camera in the cloud sees only white. It has no collision: players walk
## through it and build in it. It pops out of the grenade, holds, then
## shrinks away and frees itself. Every peer makes its own (player.gd
## pop_smoke); purely visual, never sends RPCs.

const WORLD_RENDER_LAYER := 1
## Seconds to pop out to full size, and to shrink away at the end.
const POP_TIME := 0.25
const SHRINK_TIME := 0.6
## The size it pops out from and shrinks back to (share of full).
const START_SCALE := 0.15
const SHADER := """
shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert_wrap;

// Slow, soft brightness swirl so the flat white box reads as smoke.
void fragment() {
	vec3 p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float swirl = sin(p.x * 5.0 + TIME * 0.7) * sin(p.y * 4.0 - TIME * 0.5) * sin(p.z * 5.0 + TIME * 0.6);
	float shade = 0.94 + 0.06 * swirl;
	ALBEDO = vec3(shade);
	ROUGHNESS = 1.0;
	// Glow so even its shadowed sides read white, not grey.
	EMISSION = vec3(0.75 * shade);
}
"""

static var _material: ShaderMaterial

var _age := 0.0
var _lifetime := SmokeThrow.CLOUD_TIME
var _body: MeshInstance3D


## Every peer: fill the cell `base`, from now for `lifetime` seconds.
func pop(base: Vector3, lifetime := SmokeThrow.CLOUD_TIME) -> void:
	_lifetime = lifetime
	top_level = true
	var box := SmokeThrow.cloud_box(base)
	global_position = box.get_center()
	_body = MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box.size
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
		var shader := Shader.new()
		shader.code = SHADER
		_material = ShaderMaterial.new()
		_material.shader = shader
	return _material
