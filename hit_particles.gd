class_name HitParticles
extends GPUParticles3D

## One-shot hit VFX, spawned on every peer where a hit lands: the scene's clay
## crumbs, plus smaller and faster ones, a chunky shock ring and a short light
## flash, all made here in code. Purely visual; frees itself.

const BIT_COUNT := 14
const BIT_LIFETIME := 0.24
const BIT_SPEED := Vector2(5.0, 9.0)
const BIT_DAMPING := Vector2(10.0, 16.0)
const BIT_SCALE := Vector2(0.28, 0.55)
const RING_COLOR := Color(1.0, 0.94, 0.84, 0.7)
const RING_TIME := 0.18
const RING_SIZE := 0.55
const RING_SIDES := 12
const FLASH_COLOR := Color(1.0, 0.85, 0.6)
const FLASH_ENERGY := 3.0
const FLASH_RANGE := 3.0
const FLASH_TIME := 0.12


func _ready() -> void:
	_add_bits()
	_add_flash()
	# The spawner sets our position right after adding us; aim the ring after that.
	_add_ring.call_deferred()
	emitting = true
	# Wait for the particles to finish before freeing the node.
	await get_tree().create_timer(lifetime + 0.5).timeout
	queue_free()


# The same crumbs, small and fast: they give the hit its snap.
func _add_bits() -> void:
	var bits := GPUParticles3D.new()
	bits.amount = BIT_COUNT
	bits.lifetime = BIT_LIFETIME
	bits.one_shot = true
	bits.explosiveness = 1.0
	bits.fixed_fps = fixed_fps
	bits.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bits.material_override = material_override
	bits.draw_pass_1 = draw_pass_1
	var process := process_material.duplicate() as ParticleProcessMaterial
	process.initial_velocity_min = BIT_SPEED.x
	process.initial_velocity_max = BIT_SPEED.y
	process.damping_min = BIT_DAMPING.x
	process.damping_max = BIT_DAMPING.y
	process.scale_min = BIT_SCALE.x
	process.scale_max = BIT_SCALE.y
	bits.process_material = process
	add_child(bits)
	bits.emitting = true


func _add_ring() -> void:
	var ring := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.41
	mesh.outer_radius = 0.5
	mesh.rings = RING_SIDES
	mesh.ring_segments = 4
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = RING_COLOR
	mesh.material = material
	ring.mesh = mesh
	ring.scale = Vector3.ONE * 0.1
	add_child(ring)
	# Face the camera so the ring reads as a flat shock wave.
	var camera := get_viewport().get_camera_3d()
	if camera and not camera.global_position.is_equal_approx(ring.global_position):
		ring.look_at(camera.global_position, Vector3.UP)
		ring.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(ring, "scale", Vector3.ONE * RING_SIZE, RING_TIME)
	tween.tween_property(material, "albedo_color:a", 0.0, RING_TIME)
	tween.chain().tween_callback(ring.queue_free)


func _add_flash() -> void:
	var light := OmniLight3D.new()
	light.light_color = FLASH_COLOR
	light.light_energy = FLASH_ENERGY
	light.omni_range = FLASH_RANGE
	add_child(light)
	var tween := create_tween()
	tween.tween_property(light, "light_energy", 0.0, FLASH_TIME)
	tween.tween_callback(light.queue_free)
