class_name TileDebris
extends MeshInstance3D

## What is left of a broken floor or ramp for a moment: the tile itself, cracked into
## pieces that fit together (ClayFracture), knocked away from whoever stands nearest,
## tumbling, landing on a floor below and shrinking away. One draw call, flown by the
## graphics card (tile_debris.gdshader), no collision; frees itself. BuildFx.break_up
## makes it on every peer.

const WORLD_RENDER_LAYER := 1
const SHADER := preload("res://building/tile_debris.gdshader")
const LIFETIME := 0.6
## How hard the pieces are knocked away (m/s).
const BLOW := 2.4
## Room for the pieces' whole flight.
const REACH := AABB(Vector3(-3.5, -4, -3.5), Vector3(7, 6, 7))

static var _material: ShaderMaterial

var _age := 0.0


## `slant` is the shape of the piece compared to a floor, `material` what it wore
## (its tint is kept). The owner places it, then aims it with knock().
static func make(slant: Transform3D, material: Material) -> TileDebris:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		_material.set_shader_parameter("life", LIFETIME)
	var debris := TileDebris.new()
	debris.name = "Debris"
	debris.layers = WORLD_RENDER_LAYER
	debris.mesh = ClayFracture.mesh_of(randi() % ClayFracture.KINDS)
	debris.material_override = _material
	debris.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	debris.custom_aabb = REACH
	# A tile looks the same from all four sides, so each kind breaks four ways.
	debris.transform = slant * Transform3D(Basis(Vector3.UP, randi() % 4 * PI * 0.5), Vector3.ZERO)
	debris.set_instance_shader_parameter("age", 0.0)
	var worn := material as BaseMaterial3D
	debris.set_instance_shader_parameter("dye", worn.albedo_color if worn else Color.WHITE)
	return debris


## Once it stands in the world: which way the blow went, and the floor under it.
func knock(way: Vector3) -> void:
	set_instance_shader_parameter("blow", way * BLOW)
	var under := ClayBurst.floor_under(get_tree(), global_position + Vector3.DOWN * 0.5)
	set_instance_shader_parameter("drop", under + 0.5)


func _process(delta: float) -> void:
	_age += delta
	if _age >= LIFETIME:
		queue_free()
		return
	set_instance_shader_parameter("age", _age)
