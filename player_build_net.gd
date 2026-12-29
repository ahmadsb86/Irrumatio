class_name PlayerBuildNet
extends CharacterBody3D

## The building half of the player's networking: build and delete requests,
## the server's checks, the spawn / delete broadcasts and the world snapshot
## for joining clients. Player (player.gd) extends this, so these RPCs live on
## the same player node with the same names as before, and every peer runs it.
## Split out of player.gd only to keep files small; see CLAUDE.md rule 1.

const SERVER_REACH := 4.5
## Server: builds and deletions may be this much further away than a hit,
## since the build ray reaches past the player's own body.
const BUILD_REACH_SLACK := 2.0

# Building tracker: grid cell (Vector3) -> "floor" or "ramp:x,y,z". One shared
# copy per machine (BuildWorld), updated only by spawn_* / delete_piece.
var building_registry: Dictionary:
	get:
		return BuildWorld.of(get_tree()).registry

var particle_scene: PackedScene = preload("res://HitParticles.tscn")


## Server: false while this player may not build (Player: while stunned).
func _server_can_act() -> bool:
	return true


## Server: false while this player may not swing or break pieces (Player: in a heavy stun).
func _server_can_hit() -> bool:
	return true


## Server: true when a heavy swing is allowed now; it then counts as swung
## (Player: refuses heavies faster than their cooldown).
func _server_take_heavy() -> bool:
	return true


## Server: takes the price of one build, or returns false when it can't be paid (PlayerShopNet).
func _server_pay_for_build() -> bool:
	return true


## Server: this player broke a piece (PlayerShopNet pays for it).
func _server_piece_broken() -> void:
	pass


## A match starts, on every peer (PlayerMatchNet).
func _on_match_started() -> void:
	pass


func is_buildable_at_location(target_pos: Vector3) -> bool:
	return BuildWorld.of(get_tree()).has_piece(target_pos)


# True when the RPC being handled was sent by the peer that owns this player,
# so a client can't act through another player's node (and their position).
func _sender_owns_me() -> bool:
	return ReplayDriver.active or multiplayer.get_remote_sender_id() == str(name).to_int()  # replay owns both


@rpc("authority", "call_local", "unreliable")
func play_hit_effects(pos: Vector3) -> void:
	var p := particle_scene.instantiate() as Node3D
	get_tree().root.add_child(p)
	p.global_position = pos


@rpc("any_peer", "call_local")
func request_floor(pos: Vector3) -> void:
	if not multiplayer.is_server() or not _sender_owns_me() or not _server_can_act():
		return
	pos = BuildWorld.cell_of(pos)
	var in_reach := global_position.distance_to(pos) <= SERVER_REACH + BUILD_REACH_SLACK
	if not in_reach or not PlacementRules.is_allowed(PlacementRules.FLOOR, pos, Vector3.ZERO, building_registry):
		return
	if _server_pay_for_build():
		spawn_floor.rpc(pos)


@rpc("any_peer", "call_local")
func request_ramp(pos: Vector3, dir: Vector3) -> void:
	if not multiplayer.is_server() or not _sender_owns_me() or not _server_can_act():
		return
	pos = BuildWorld.cell_of(pos)
	var in_reach := global_position.distance_to(pos) <= SERVER_REACH + BUILD_REACH_SLACK
	if TeleportWorld.of(get_tree()).would_bury(pos):
		return
	if not in_reach or not PlacementRules.is_allowed(PlacementRules.RAMP, pos, dir, building_registry):
		return
	if _server_pay_for_build():
		spawn_ramp.rpc(pos, dir.round())


@rpc("authority", "call_local", "reliable")
func spawn_floor(pos: Vector3) -> void:
	BuildWorld.of(get_tree()).add_piece(pos, PlacementRules.FLOOR, str(name).to_int())


@rpc("authority", "call_local", "reliable")
func spawn_ramp(pos: Vector3, dir: Vector3) -> void:
	BuildWorld.of(get_tree()).add_piece(pos, BuildWorld.ramp_type(dir), str(name).to_int())


# Pieces are addressed by grid cell, which is the same on every peer. A heavy
# swing breaks the piece; a light one damages it first and breaks it on the
# second hit (AttackRules).
@rpc("any_peer", "call_local")
func request_deletion(cell: Vector3, heavy: bool) -> void:
	if not multiplayer.is_server() or not _sender_owns_me() or not _server_can_hit():
		return
	if heavy and not _server_take_heavy():
		return
	cell = BuildWorld.cell_of(cell)
	var world := BuildWorld.of(get_tree())
	var piece := world.piece_at(cell)
	if SeedLayout.is_fixed_cell(cell):
		return  # the spawn floors and mints are what the match is played on
	if piece == null or global_position.distance_to(piece.global_position) > SERVER_REACH + BUILD_REACH_SLACK:
		return
	_server_hit_piece(cell, heavy)


## Server only: a hit on the piece at `cell` (a swing, or a thrown bat as a
## light hit). Heavy, or light on a damaged piece, breaks it; a first light
## hit damages it. The spawn floors, mints and floors with a teleport are never hit.
func _server_hit_piece(cell: Vector3, heavy: bool) -> void:
	var world := BuildWorld.of(get_tree())
	if SeedLayout.is_fixed_cell(cell) or not world.has_piece(cell):
		return
	if TeleportWorld.of(get_tree()).has_piece(cell):
		return
	if heavy or world.is_damaged(cell):
		delete_piece.rpc(cell)
		_server_piece_broken()
	else:
		damage_piece.rpc(cell)


@rpc("authority", "call_local", "reliable")
func damage_piece(cell: Vector3) -> void:
	var world := BuildWorld.of(get_tree())
	var piece := world.piece_at(cell)
	if piece:
		play_hit_effects(piece.global_position)
	world.mark_damaged(cell)


@rpc("authority", "call_local", "reliable")
func delete_piece(cell: Vector3) -> void:
	var world := BuildWorld.of(get_tree())
	var piece := world.piece_at(cell)
	if piece:
		play_hit_effects(piece.global_position)
	world.remove_piece(cell)


func _ask_for_world_state() -> void:
	request_world_state.rpc_id(1)


# A client that just joined asks for the arena as the server has it now.
@rpc("any_peer", "reliable")
func request_world_state() -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	var joined := multiplayer.get_remote_sender_id()
	receive_world_state.rpc_id(joined, building_registry, BuildWorld.of(get_tree()).owners)
	_server_welcome(joined)


## Server: `peer_id` has just joined and loaded (PlayerMatchNet starts the match).
func _server_welcome(_peer_id: int) -> void:
	pass


@rpc("authority", "reliable")
func receive_world_state(pieces: Dictionary, builders: Dictionary) -> void:
	BuildWorld.of(get_tree()).apply_snapshot(pieces, builders)
	if str(name).to_int() == SeedLayout.HOST_PEER:
		_on_match_started()  # a joiner's snapshot comes through its own node, a new match through the host's
