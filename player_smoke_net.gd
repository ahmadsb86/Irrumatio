class_name PlayerSmokeNet
extends PlayerCombatNet

## The smoke grenade's networking: the throw and drop requests, the server's
## checks, the launch broadcast and the cloud popping on every peer. Player
## (player.gd) extends this, so these RPCs live on the same player node, and
## every peer runs it. Split out of player.gd only to keep files small; see
## CLAUDE.md rule 1.
##
## The owner asks (request_smoke); the server checks the sender, the stun,
## the count and the direction, picks the speed, and tells every peer to fly
## the same grenade (spawn_thrown_smoke). Only the server's copy decides where
## it lands; it tells every peer to pop the same cloud there (pop_smoke). A
## dropped smoke (request_smoke_here) pops at once in the cell the server
## sees the player standing in.

## Server and owning peer: smoke grenades left this life. Changed only by
## spawn_thrown_smoke and respawns (refill_smoke).
var smoke_left := SmokeThrow.PER_LIFE
## Every peer: counts this player's grenades, so each gets its own node name.
var _smoke_serial := 0
## Counts clouds popped, for unique cloud names: a thrown smoke's cloud and a
## dropped one can share a _smoke_serial, and a renamed duplicate ("@SmokeCloud@")
## is missed by everything that finds clouds as SmokeCloud* (bot sight, replays).
var _cloud_serial := 0

@onready var _smoke_eye: Camera3D = $Camera3D


## Server: the yaw this player really faces (Player: its latest synced yaw).
func _server_yaw() -> float:
	return rotation.y


## Server: where this player really is (Player: its latest synced position).
func _server_position() -> Vector3:
	return global_position


## Owning peer: the first-person hand's items (Player: held_items), or null.
func _held_items_or_null() -> HeldItems:
	return null


## Owning peer: throw a smoke grenade with this much charge (0..1).
func _throw_smoke(charge: float) -> void:
	var direction := -_smoke_eye.global_basis.z
	var origin := _smoke_eye.global_position + direction * BatThrow.FORWARD_OFFSET
	request_smoke.rpc_id(1, origin, direction, charge)


## Owning peer: drop a smoke on the cell this player stands in.
func _drop_smoke() -> void:
	request_smoke_here.rpc_id(1)


## Server: the sender may use a smoke now.
func _server_can_smoke() -> bool:
	return (
		multiplayer.is_server() and _sender_owns_me() and smoke_left > 0 and _server_can_hit() and not respawn_pending
	)


@rpc("any_peer", "call_local", "reliable")
func request_smoke(origin: Vector3, direction: Vector3, charge: float) -> void:
	if not _server_can_smoke():
		return
	if not is_finite(charge) or not BatThrow.server_direction_ok(direction, _server_yaw()):
		return
	var start := BatThrow.server_origin(origin, _smoke_eye.global_position)
	spawn_thrown_smoke.rpc(start, SmokeThrow.launch_velocity(direction, charge))


@rpc("any_peer", "call_local", "reliable")
func request_smoke_here() -> void:
	if not _server_can_smoke():
		return
	var cell := SmokeThrow.standing_cell(_server_position())
	if cell.y < PlayerMovement.RESPAWN_Y:
		return  # falling out of the arena: no cloud, and the smoke is kept
	drop_smoke.rpc(cell)


## Every peer: a smoke was used up by dropping it; the cloud pops at `base`.
@rpc("authority", "call_local", "reliable")
func drop_smoke(base: Vector3) -> void:
	_set_smoke_left(smoke_left - 1)
	_smoke_serial += 1
	_pop_cloud(base)


@rpc("authority", "call_local", "reliable")
func spawn_thrown_smoke(origin: Vector3, velocity: Vector3) -> void:
	_set_smoke_left(smoke_left - 1)
	_smoke_serial += 1
	var old := get_node_or_null("ThrownSmoke")
	if old:
		old.free()  # one in the air at a time; the older one never pops
	var grenade := ThrownSmoke.new()
	grenade.name = "ThrownSmoke"
	add_child(grenade)
	grenade.launch(origin, velocity, multiplayer.is_server())
	if multiplayer.is_server():
		grenade.landed.connect(_on_smoke_landed)


## Server only: the grenade stopped; pop the cloud there on every peer
## (nothing if it fell out of the arena).
func _on_smoke_landed(pos: Vector3, velocity: Vector3) -> void:
	if pos.y < PlayerMovement.RESPAWN_Y:
		pop_smoke.rpc(Vector3.INF)
		return
	pop_smoke.rpc(SmokeThrow.landing_cell(pos, velocity))


## Every peer: the grenade is gone and, unless `base` is INF, a cloud fills
## `base` and the cell above it.
@rpc("authority", "call_local", "reliable")
func pop_smoke(base: Vector3) -> void:
	var grenade := get_node_or_null("ThrownSmoke")
	if grenade:
		grenade.name = "PoppedSmoke"  # the server's copy may still be emitting `landed`
		grenade.queue_free()
	if base.is_finite():
		_pop_cloud(base)


func _pop_cloud(base: Vector3) -> void:
	var cloud := SmokeCloud.new()
	_cloud_serial += 1
	cloud.name = "SmokeCloud%d" % _cloud_serial
	add_child(cloud)
	cloud.pop(base)


## Server and owning peer: every smoke back (a respawn).
func refill_smoke() -> void:
	_set_smoke_left(SmokeThrow.PER_LIFE)


func _set_smoke_left(value: int) -> void:
	smoke_left = maxi(value, 0)
	var items := _held_items_or_null()
	if items:
		items.set_smoke_left(smoke_left)
