class_name ThrownBat
extends Node3D

## A thrown bat flying on a parabola, spinning end over end. Every peer flies
## its own copy from the same launch (player.gd spawn_thrown_bat), so nothing
## is synced per frame. Every copy stops where it meets the world; only the
## server's copy looks for players and reports what happened through its
## signals, and player.gd ends the bat on every peer (end_thrown_bat).
## Never sends RPCs.

## Server: the bat reached this player (at `pos`, flying at `velocity`).
signal hit_player(target: Player, velocity: Vector3, pos: Vector3)
## Server: the bat stopped against the world, or fell out of the arena.
signal landed(pos: Vector3)
## Server: the bat stopped against this built piece (grid cell), at `pos`.
signal hit_piece(cell: Vector3, pos: Vector3)

const BAT_SCENE := preload("res://Items/BatItem.tscn")
## Built pieces (bit 8) and any other static world (bits 1, 2); not players.
const WORLD_MASK := 1 | 2 | 8
## Visible to the world camera, which leaves out the viewmodel's layer 16.
const WORLD_RENDER_LAYER := 1
const SPIN_SPEED := 18.0  # radians per second
## The held bat model is sized for the viewmodel; in the world it is shrunk.
const MODEL_SCALE := 1.0 / 3.0
## The bat model's pivot is its handle; spin it about its middle instead
## (BatItem.tscn units, before MODEL_SCALE).
const MODEL_MIDDLE := 0.37
## It is seen leaving the fist, its handle at GRIP from the launch point (metres), held
## the way the hand holds it (radians), and joins its true flight within this long
## (seconds). Looks only.
const JOIN_TIME := 0.1
const GRIP := Vector3(0.28, 0.03, -0.3)
const GRIP_TILT := Vector3(-0.1, 0.0, 0.12)
## So close to the eye its shadow would streak over the floor: it comes with this age.
const SHADOW_AGE := 0.08
const TRAIL_COLOR := Color("#e2a56f")
const LINGER_TIME := 0.1  # a stopped bat vanishes almost at once
const MAX_FLIGHT_TIME := 6.0
## A player's body, from its origin: the axis of a vertical capsule (around
## player.tscn's 0.6 m tall cylinder and the model's feet) and its radius, plus
## the bat's own thickness.
const BODY_BOTTOM := -0.4
const BODY_TOP := 0.25
const HIT_RADIUS := 0.25

var flying := false
var _thrower: Player
var _checks_players := false
var _velocity := Vector3.ZERO
var _age := 0.0
var _spinner: Node3D
## Carries the spinner from the hand onto the path.
var _joiner := Node3D.new()
var _speed := 0.0
var _trailing := false
var _meshes: Array[MeshInstance3D] = []


## Every peer: start flying from `origin`. `checks_players` only on the server.
func launch(thrower: Player, origin: Vector3, velocity: Vector3, checks_players: bool) -> void:
	_thrower = thrower
	_checks_players = checks_players
	_velocity = velocity
	top_level = true
	global_position = origin
	if velocity.length() > 0.01 and absf(velocity.normalized().dot(Vector3.UP)) < 0.99:
		look_at(origin + velocity, Vector3.UP)
	_spinner = Node3D.new()
	add_child(_joiner)
	_joiner.add_child(_spinner)
	var model := BAT_SCENE.instantiate() as Node3D
	model.scale = Vector3.ONE * MODEL_SCALE
	model.position = Vector3.DOWN * MODEL_MIDDLE * MODEL_SCALE
	_spinner.add_child(model)
	for mesh: Node in model.find_children("*", "MeshInstance3D"):
		(mesh as MeshInstance3D).layers = WORLD_RENDER_LAYER
		(mesh as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_meshes.append(mesh as MeshInstance3D)
	_speed = velocity.length()
	_join()
	flying = true


func _physics_process(delta: float) -> void:
	if not flying:
		return
	_age += delta
	var from := global_position
	_velocity.y -= BatThrow.GRAVITY * delta
	var to := from + _velocity * delta
	var space := get_world_3d().direct_space_state
	var wall := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK))
	var end: Vector3 = wall.get("position", to)
	if _checks_players:
		var target := first_player_hit(from, end, _thrower, get_tree().get_nodes_in_group("players"))
		if target:
			flying = false
			hit_player.emit(target, _velocity, from)
			return
	global_position = end
	_join()
	_spinner.rotate_object_local(Vector3.RIGHT, -SPIN_SPEED * delta)
	if not wall.is_empty() or end.y < PlayerMovement.RESPAWN_Y or _age > MAX_FLIGHT_TIME:
		flying = false
		if _checks_players:
			var cell: Variant = BuildWorld.piece_cell(wall.get("collider") as Node)
			if cell != null:
				hit_piece.emit(cell, end)
			else:
				landed.emit(end)


# From the hand onto the path, ever faster: at first it has hardly left.
func _join() -> void:
	var left := 1.0 - smoothstep(0.0, 1.0, minf(_age / JOIN_TIME, 1.0))
	var middle := GRIP + Basis.from_euler(GRIP_TILT) * Vector3.UP * MODEL_MIDDLE * MODEL_SCALE
	_joiner.position = (middle + Vector3.BACK * _speed * _age) * left
	_joiner.rotation = GRIP_TILT * left
	if _age >= SHADOW_AGE:
		for mesh in _meshes:
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_meshes.clear()
		if flying and not _trailing:
			_trailing = true  # not before: chips by the hand would cover the crosshair
			ClayTrail.follow(_joiner, TRAIL_COLOR, ClayBurst.Kind.SLIVER)


## Every peer: the server says the bat stops here. It shows there for a
## blink (LINGER_TIME), or not at all if it fell out of the arena.
func rest_at(pos: Vector3) -> void:
	flying = false
	global_position = pos
	_age = JOIN_TIME
	_join()
	if pos.y < PlayerMovement.RESPAWN_Y:
		queue_free()
		return
	get_tree().create_timer(LINGER_TIME).timeout.connect(queue_free)


## The player nearest `from` whose body the segment from -> to passes
## through, never the thrower or a teammate of it, or null.
static func first_player_hit(from: Vector3, to: Vector3, thrower: Player, players: Array[Node]) -> Player:
	var best: Player = null
	var best_dist := INF
	for node: Node in players:
		var p := node as Player
		if p == null or p == thrower or MeleeHitArea.is_teammate(p, thrower):
			continue
		var bottom := p.global_position + Vector3.UP * BODY_BOTTOM
		var top := p.global_position + Vector3.UP * BODY_TOP
		var closest := Geometry3D.get_closest_points_between_segments(from, to, bottom, top)
		if closest[0].distance_to(closest[1]) > HIT_RADIUS:
			continue
		var dist := from.distance_to(closest[0])
		if dist < best_dist:
			best = p
			best_dist = dist
	return best
