class_name HitParticles
extends GPUParticles3D

## One-shot hit VFX, spawned on every peer where a hit lands: the scene's
## white chunks, plus fast streaking sparks, a flat shock ring and a short
## light flash, all made here in code. Purely visual; frees itself.

const SPARK_COUNT := 28
const SPARK_LIFETIME := 0.22
const SPARK_SPEED := Vector2(5.0, 9.0)
const SPARK_SIZE := Vector3(0.012, 0.012, 0.12)
const SPARK_COLOR := Color(1.0, 0.85, 0.6)
const RING_TIME := 0.18
const RING_SIZE := 0.5
const FLASH_ENERGY := 3.0
const FLASH_RANGE := 3.0
const FLASH_TIME := 0.12


func _ready() -> void:
	_add_sparks()
	_add_flash()
	# The spawner sets our position right after adding us; aim the ring after that.
	_add_ring.call_deferred()
	emitting = true
	# Wait for the particles to finish before freeing the node.
	await get_tree().create_timer(lifetime + 0.5).timeout
	queue_free()


func _add_sparks() -> void:
	var sparks := GPUParticles3D.new()
	sparks.amount = SPARK_COUNT
	sparks.lifetime = SPARK_LIFETIME
	sparks.one_shot = true
	sparks.explosiveness = 1.0
	sparks.fixed_fps = fixed_fps
	sparks.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 180.0
	process.initial_velocity_min = SPARK_SPEED.x
	process.initial_velocity_max = SPARK_SPEED.y
	process.gravity = Vector3(0, -9.8, 0)
	process.damping_min = 8.0
	process.damping_max = 12.0
	process.scale_min = 0.5
	process.scale_max = 1.2
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(SPARK_COLOR, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	sparks.process_material = process
	var mesh := BoxMesh.new()
	mesh.size = SPARK_SIZE
	var material := _glow_material(SPARK_COLOR)
	material.vertex_color_use_as_albedo = true  # the colour ramp fades each spark
	mesh.material = material
	sparks.draw_pass_1 = mesh
	add_child(sparks)
	sparks.emitting = true


func _add_ring() -> void:
	var ring := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.47
	mesh.outer_radius = 0.5
	var material := _glow_material(Color(1.0, 1.0, 1.0, 0.5))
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
	light.light_color = SPARK_COLOR
	light.light_energy = FLASH_ENERGY
	light.omni_range = FLASH_RANGE
	add_child(light)
	var tween := create_tween()
	tween.tween_property(light, "light_energy", 0.0, FLASH_TIME)
	tween.tween_callback(light.queue_free)


func _glow_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	return material
