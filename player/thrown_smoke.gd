class_name ThrownSmoke
extends Node3D

## A thrown grenade (smoke or impulse; the model is passed in): a little
## sphere on a parabola. Every peer flies its
## own copy from the same launch (player.gd spawn_thrown_smoke), so nothing is
## synced per frame. Every copy stops where it meets the world and waits
## there; only the server's copy reports where (landed), and player.gd pops
## the cloud or sets off the blast on every peer (pop_smoke, impulse_blast). It flies through players. Never sends RPCs.

## Server: the grenade stopped at `pos` while flying at `velocity`, or fell
## out of the arena (pos below PlayerMovement.RESPAWN_Y).
signal landed(pos: Vector3, velocity: Vector3)

## Built pieces (bit 8) and any other static world (bits 1, 2); not players.
const WORLD_MASK := 1 | 2 | 8
const WORLD_RENDER_LAYER := 1
const SMOKE_SCENE := preload("res://Items/SmokeItem.tscn")
## The held model is sized for the viewmodel; in the world it is shrunk.
const MODEL_SCALE := 0.6
## The model's pivot is under the ball; tumble about the ball's middle (scene units).
const MODEL_MIDDLE := 0.08
const MAX_FLIGHT_TIME := 6.0
## A grenade that never hears back from the server (lost packet) tidies itself up.
const ORPHAN_TIME := 3.0
const TUMBLE_SPEED := 9.0  # radians per second
## The clay it leaves along its way (ClayTrail).
const SMOKE_TRAIL := Color("#fff1dc")
const OTHER_TRAIL := Color("#6fb7e8")

var flying := false
var _reports := false
var _velocity := Vector3.ZERO
var _age := 0.0
var _ball: Node3D


## Every peer: start flying from `origin`. `reports` only on the server.
## `model` is the held item's scene, shrunk for the world.
func launch(origin: Vector3, velocity: Vector3, reports: bool, model_scene: PackedScene = SMOKE_SCENE) -> void:
	_reports = reports
	_velocity = velocity
	top_level = true
	global_position = origin
	_ball = Node3D.new()
	add_child(_ball)
	var model := model_scene.instantiate() as Node3D
	model.scale = Vector3.ONE * MODEL_SCALE
	model.position = Vector3.DOWN * MODEL_MIDDLE * MODEL_SCALE
	_ball.add_child(model)
	for mesh: Node in model.find_children("*", "MeshInstance3D"):
		(mesh as MeshInstance3D).layers = WORLD_RENDER_LAYER
		(mesh as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	flying = true
	ClayTrail.follow(self, SMOKE_TRAIL if model_scene == SMOKE_SCENE else OTHER_TRAIL)


func _physics_process(delta: float) -> void:
	_age += delta
	if not flying:
		if _age > MAX_FLIGHT_TIME + ORPHAN_TIME:
			queue_free()
		return
	var from := global_position
	_velocity.y -= BatThrow.GRAVITY * delta
	var to := from + _velocity * delta
	var space := get_world_3d().direct_space_state
	var wall := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK))
	var end: Vector3 = wall.get("position", to)
	global_position = end
	_ball.rotate_object_local(Vector3.RIGHT, -TUMBLE_SPEED * delta)
	if not wall.is_empty() or end.y < PlayerMovement.RESPAWN_Y or _age > MAX_FLIGHT_TIME:
		flying = false
		if _reports:
			landed.emit(end, _velocity)
