class_name BodyFall
extends Node3D

## What is seen of a player who is out: a copy of its body as it was, knocked away
## tumbling over the ground, or, when nothing hit it (a new round), just folding up.
## It shrinks to nothing and frees itself. The real body is hidden at once and
## is not part of this. Every peer but the owner; visual only, never sends RPCs.

const LENGTH := 0.95
const FOLD_LENGTH := 0.22
const SHRINK_TIME := 0.24
const GRAVITY := 11.0
const POP_UP := 1.7
const AWAY_MOST := 3.0
const AWAY_LEAST := 1.2
const SPIN := 11.0
const BOUNCE := 0.42
const GRIP := 0.6
const GROUND_MASK := 8
## The body's middle, above its feet, and how near the ground it rolls (metres).
const MIDDLE := 0.27
const ROLL_HEIGHT := 0.15

var _velocity := Vector3.ZERO
var _axis := Vector3.RIGHT
var _spin := 0.0
var _left := LENGTH


## Leaves a copy of `figure` behind in the world, flying off with `velocity` when `hit`.
static func leave(figure: Node3D, velocity: Vector3, hit: bool) -> void:
	var fall := BodyFall.new()
	var world := figure.get_tree().current_scene if figure.get_tree().current_scene else figure.get_tree().root
	world.add_child(fall)
	fall.global_position = figure.global_position + Vector3.UP * MIDDLE
	var copy := figure.duplicate(0) as Node3D
	fall.add_child(copy)
	copy.global_transform = figure.global_transform
	for found: Node in copy.find_children("*", "", true, false):
		if found is FlagModel:
			found.queue_free()
		elif found is MeshInstance3D:
			(found as MeshInstance3D).material_overlay = null
	if not hit:
		fall._left = FOLD_LENGTH
		return
	var away := Vector3(velocity.x, 0.0, velocity.z)
	if away.length() < AWAY_LEAST:
		away = (away.normalized() if away.length() > 0.1 else figure.global_basis.z.normalized() * -1.0) * AWAY_LEAST
	away = away.limit_length(AWAY_MOST)
	fall._velocity = away + Vector3.UP * POP_UP
	fall._axis = Vector3.UP.cross(away).normalized()
	fall._spin = SPIN


func _process(delta: float) -> void:
	_left -= delta
	if _left <= 0.0:
		queue_free()
		return
	if _spin != 0.0:
		_fly(delta)
	var size := smoothstep(0.0, 1.0, clampf(_left / SHRINK_TIME, 0.0, 1.0))
	# A little fuller just before it goes.
	scale = Vector3.ONE * maxf(size * (1.0 + 0.35 * (1.0 - size)), 0.001)


func _fly(delta: float) -> void:
	_velocity.y -= GRAVITY * delta
	var next := global_position + _velocity * delta
	var ray := PhysicsRayQueryParameters3D.create(
		global_position + Vector3.UP * ROLL_HEIGHT, next + Vector3.DOWN * ROLL_HEIGHT, GROUND_MASK
	)
	var ground := get_world_3d().direct_space_state.intersect_ray(ray)
	if _velocity.y < 0.0 and not ground.is_empty():
		next.y = (ground["position"] as Vector3).y + ROLL_HEIGHT
		_velocity = Vector3(_velocity.x * GRIP, -_velocity.y * BOUNCE, _velocity.z * GRIP)
		_spin *= GRIP
	var turn := Basis(_axis, _spin * delta)
	global_position = next
	basis = turn * basis.orthonormalized()
