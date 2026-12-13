class_name ImpulseBlast
extends Node3D

## The impulse grenade going off: a blue shell that snaps out to the blast's
## reach (ImpulseThrow.RADIUS) and fades, with a bright flash at its centre.
## Every peer shows its own (player.gd impulse_blast); purely visual, never
## sends RPCs.

const WORLD_RENDER_LAYER := 1
const COLOR := Color(0.3, 0.7, 1.0)
const TIME := 0.35
const START_SCALE := 0.15
const FLASH_ENERGY := 3.0

var _age := 0.0
var _shell: MeshInstance3D
var _material: StandardMaterial3D


## Every peer: show the blast at `pos`.
func go_off(pos: Vector3) -> void:
	top_level = true
	global_position = pos
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.albedo_color = Color(COLOR, 0.6)
	var sphere := SphereMesh.new()
	sphere.radius = ImpulseThrow.RADIUS
	sphere.height = ImpulseThrow.RADIUS * 2.0
	_shell = MeshInstance3D.new()
	_shell.mesh = sphere
	_shell.material_override = _material
	_shell.layers = WORLD_RENDER_LAYER
	_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shell)
	var flash := OmniLight3D.new()
	flash.light_color = COLOR
	flash.light_energy = FLASH_ENERGY
	flash.omni_range = ImpulseThrow.RADIUS * 3.0
	add_child(flash)
	_tick(0.0)


func _process(delta: float) -> void:
	_tick(delta)


func _tick(delta: float) -> void:
	_age += delta
	if _age >= TIME:
		queue_free()
		return
	var t := _age / TIME
	_shell.scale = Vector3.ONE * lerpf(START_SCALE, 1.0, 1.0 - pow(1.0 - t, 3.0))
	_material.albedo_color.a = 0.6 * (1.0 - t)
	var flash := get_child(1) as OmniLight3D
	flash.light_energy = FLASH_ENERGY * (1.0 - t)
