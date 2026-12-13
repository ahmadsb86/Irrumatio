class_name PlayerImpulseNet
extends PlayerSmokeNet

## The impulse grenade's networking: the throw request, the server's checks,
## the launch broadcast and the blast. Player (player.gd) extends this, so
## these RPCs live on the same player node, and every peer runs it. Split out
## of player.gd only to keep files small; see CLAUDE.md rule 1.
##
## The owner asks (request_impulse); the server checks the sender, the stun,
## the count and the direction, picks the speed, and tells every peer to fly
## the same grenade (spawn_thrown_impulse). Only the server's copy decides
## where it goes off: the server pushes every player within reach through the
## usual knockback RPC (to its owning peer), and tells every peer to show the
## blast (impulse_blast). No damage, no stun.

## Server and owning peer: impulse grenades left this life. Changed only by
## spawn_thrown_impulse and respawns (refill_impulse).
var impulse_left := ImpulseThrow.PER_LIFE


## Owning peer: throw an impulse grenade with this much charge (0..1).
func _throw_impulse(charge: float) -> void:
	var eye := get_node("Camera3D") as Camera3D
	var direction := -eye.global_basis.z
	request_impulse.rpc_id(1, eye.global_position + direction * BatThrow.FORWARD_OFFSET, direction, charge)


@rpc("any_peer", "call_local", "reliable")
func request_impulse(origin: Vector3, direction: Vector3, charge: float) -> void:
	if not multiplayer.is_server() or not _sender_owns_me() or impulse_left <= 0:
		return
	if not _server_can_hit() or respawn_pending or not is_finite(charge):
		return
	if not BatThrow.server_direction_ok(direction, _server_yaw()):
		return
	var eye := get_node("Camera3D") as Camera3D
	var start := BatThrow.server_origin(origin, eye.global_position)
	spawn_thrown_impulse.rpc(start, ImpulseThrow.launch_velocity(direction, charge))


@rpc("authority", "call_local", "reliable")
func spawn_thrown_impulse(origin: Vector3, velocity: Vector3) -> void:
	_set_impulse_left(impulse_left - 1)
	var old := get_node_or_null("ThrownImpulse")
	if old:
		old.free()  # one in the air at a time; the older one never goes off
	var grenade := ThrownSmoke.new()
	grenade.name = "ThrownImpulse"
	add_child(grenade)
	grenade.launch(origin, velocity, multiplayer.is_server(), HeldItems.IMPULSE_SCENE)
	if multiplayer.is_server():
		grenade.landed.connect(_on_impulse_landed)


## Server only: the grenade stopped. Push everyone in reach (on its owning
## peer, where its movement runs), then show the blast on every peer.
func _on_impulse_landed(pos: Vector3, _velocity: Vector3) -> void:
	if pos.y < PlayerMovement.RESPAWN_Y:
		impulse_blast.rpc(Vector3.INF)
		return
	for node: Node in get_tree().get_nodes_in_group("players"):
		var p := node as PlayerCombatNet
		if p == null or p.respawn_pending:
			continue
		var push := ImpulseThrow.push_for(pos, p.global_position)
		if push != Vector3.ZERO:
			p.receive_knockback_rpc.rpc_id(p.synchronizer.get_multiplayer_authority(), push)
	impulse_blast.rpc(pos)


## Every peer: the grenade is gone and, unless `pos` is INF, it went off there.
@rpc("authority", "call_local", "reliable")
func impulse_blast(pos: Vector3) -> void:
	var grenade := get_node_or_null("ThrownImpulse")
	if grenade:
		grenade.name = "SpentImpulse"  # the server's copy may still be emitting `landed`
		grenade.queue_free()
	if not pos.is_finite():
		return
	var blast := ImpulseBlast.new()
	add_child(blast)
	blast.go_off(pos)
	_on_impulse_blast(pos)


## Owning peer: a blast went off at `pos` (Player shows the blue arc if it
## reached this player).
func _on_impulse_blast(_pos: Vector3) -> void:
	pass


## Server and owning peer: every impulse grenade back (a respawn).
func refill_impulse() -> void:
	_set_impulse_left(ImpulseThrow.PER_LIFE)


func _set_impulse_left(value: int) -> void:
	impulse_left = maxi(value, 0)
	var items := _held_items_or_null()
	if items:
		items.set_impulse_left(impulse_left)
