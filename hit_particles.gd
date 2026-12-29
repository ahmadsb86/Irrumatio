class_name HitParticles
extends Node3D

## A hit landing, on every peer: splinters shoot out in a star that is gone at once,
## crumbs drop to the floor, a little dust and a short flash of light. On a player the
## clay is cream and coral, on a built piece it is the piece's purple. The spawner
## (PlayerBuildNet.play_hit_effects) adds it and then places it, so everything starts
## a moment later. Purely visual; frees itself.

const LIFETIME := 0.6
const CRUMBS := 14
const SPLINTERS := 9
const PUFFS := 4
const HIT_COLORS: Array[Color] = [Color("#ffedd0"), Color("#ffc26b"), Color("#ea7f61")]
const PIECE_COLORS: Array[Color] = [Color("#a59be6"), Color("#8478d2"), Color("#6b5cbc")]
const SPLINTER_COLOR := Color("#fff3dc")
const HIT_DUST := Color("#f6dcc0")
const PIECE_DUST := Color("#c3b8ea")
const FLASH_COLOR := Color(1.0, 0.85, 0.6)
const FLASH_ENERGY := 2.4
const FLASH_RANGE := 2.5
const FLASH_TIME := 0.1
## The camera this near (metres) is the one who was hit: only crumbs, or they'd see nothing.
const IN_THE_FACE := 0.6
## A built piece's place is a grid cell: whole numbers.
const ON_GRID := 0.001


func _ready() -> void:
	_burst.call_deferred()
	get_tree().create_timer(LIFETIME).timeout.connect(queue_free)


func _burst() -> void:
	var on_piece := global_position.distance_to(global_position.round()) < ON_GRID
	var colors := PIECE_COLORS if on_piece else HIT_COLORS
	_add_crumbs(colors, on_piece)
	var camera := get_viewport().get_camera_3d()
	if camera and camera.global_position.distance_to(global_position) < IN_THE_FACE:
		return
	_add_splinters(camera, on_piece)
	_add_puffs(PIECE_DUST if on_piece else HIT_DUST)
	if Graphics.level == Graphics.Level.HIGH:
		_add_flash()


func _add_crumbs(colors: Array[Color], on_piece: bool) -> void:
	var crumbs := ClayBurst.of(ClayBurst.Kind.CRUMB)
	var under := ClayBurst.floor_under(get_tree(), global_position + Vector3.UP * 0.05)
	for i in ClayBurst.share_of(CRUMBS):
		var way := ClayBurst.scattered(0.1 if on_piece else -0.4)
		var at := way * 0.1
		var speed := way * randf_range(1.4, 3.6) + Vector3.UP * 0.9
		var size := Vector3.ONE * randf_range(0.03, 0.085)
		var drop := 0.0 if on_piece else under
		crumbs.add(at, speed, size, randf_range(0.32, 0.55), colors[i % colors.size()], drop + at.y)
	crumbs.go(self, global_position)


# A star facing the camera, leaning a little in and out of its plane.
func _add_splinters(camera: Camera3D, on_piece: bool) -> void:
	var view := camera.global_basis if camera else Basis.IDENTITY
	var splinters := ClayBurst.of(ClayBurst.Kind.SLIVER)
	var turned := randf() * TAU
	var count := ClayBurst.share_of(SPLINTERS)
	for i in count:
		var angle := turned + (i + randf_range(-0.25, 0.25)) * TAU / count
		var way := (view * Vector3(cos(angle), sin(angle), randf_range(-0.3, 0.5))).normalized()
		if on_piece:
			way.y = absf(way.y)
		var length := randf_range(0.16, 0.34)
		var size := Vector3(length * 0.42, length, length * 0.42)
		splinters.add(way * 0.12, way * randf_range(3.5, 6.0), size, randf_range(0.11, 0.18), SPLINTER_COLOR)
	splinters.go(self, global_position)


func _add_puffs(color: Color) -> void:
	var puffs := ClayBurst.of(ClayBurst.Kind.PUFF)
	for i in ClayBurst.share_of(PUFFS):
		var way := ClayBurst.scattered(-0.2)
		puffs.add(
			way * 0.08,
			way * randf_range(0.8, 1.6),
			Vector3.ONE * randf_range(0.08, 0.15),
			randf_range(0.25, 0.4),
			color
		)
	puffs.go(self, global_position)


func _add_flash() -> void:
	var light := OmniLight3D.new()
	light.light_color = FLASH_COLOR
	light.light_energy = FLASH_ENERGY
	light.omni_range = FLASH_RANGE
	add_child(light)
	var tween := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(light, "light_energy", 0.0, FLASH_TIME)
	tween.tween_callback(light.queue_free)
