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


func is_buildable_at_location(target_pos: Vector3) -> bool:
	return BuildWorld.of(get_tree()).has_piece(target_pos)


# True when the RPC being handled was sent by the peer that owns this player,
# so a client can't act through another player's node (and their position).
func _sender_owns_me() -> bool:
	return multiplayer.get_remote_sender_id() == str(name).to_int()


@rpc("authority", "call_local", "unreliable")
func play_hit_effects(pos: Vector3) -> void:
	var p := particle_scene.instantiate() as Node3D
	get_tree().root.add_child(p)
	p.global_position = pos


# Server: this player's build quota has room (rebuilding a line cell is free).
func _quota_ok(cell: Vector3) -> bool:
	return SeedLayout.is_line_cell(cell) or BuildWorld.of(get_tree()).quota_left(str(name).to_int()) > 0


@rpc("any_peer", "call_local")
func request_floor(pos: Vector3) -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	pos = BuildWorld.cell_of(pos)
	var in_reach := global_position.distance_to(pos) <= SERVER_REACH + BUILD_REACH_SLACK
	var allowed := (
		_quota_ok(pos) and PlacementRules.is_allowed(PlacementRules.FLOOR, pos, Vector3.ZERO, building_registry)
	)
	if in_reach and allowed:
		spawn_floor.rpc(pos)


@rpc("any_peer", "call_local")
func request_ramp(pos: Vector3, dir: Vector3) -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	pos = BuildWorld.cell_of(pos)
	var in_reach := global_position.distance_to(pos) <= SERVER_REACH + BUILD_REACH_SLACK
	if in_reach and _quota_ok(pos) and PlacementRules.is_allowed(PlacementRules.RAMP, pos, dir, building_registry):
		spawn_ramp.rpc(pos, dir.round())


@rpc("authority", "call_local", "reliable")
func spawn_floor(pos: Vector3) -> void:
	BuildWorld.of(get_tree()).add_piece(pos, PlacementRules.FLOOR, str(name).to_int())


@rpc("authority", "call_local", "reliable")
func spawn_ramp(pos: Vector3, dir: Vector3) -> void:
	BuildWorld.of(get_tree()).add_piece(pos, BuildWorld.ramp_type(dir), str(name).to_int())


# Pieces are addressed by grid cell, which is the same on every peer.
@rpc("any_peer", "call_local")
func request_deletion(cell: Vector3) -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	var piece := BuildWorld.of(get_tree()).piece_at(cell)
	if SeedLayout.is_spawn_cell(BuildWorld.cell_of(cell)):
		return  # the spawn floors are what the match is played on
	if piece and global_position.distance_to(piece.global_position) <= SERVER_REACH + BUILD_REACH_SLACK:
		delete_piece.rpc(BuildWorld.cell_of(cell))


@rpc("authority", "call_local", "reliable")
func delete_piece(cell: Vector3) -> void:
	var world := BuildWorld.of(get_tree())
	var piece := world.piece_at(cell)
	if piece:
		play_hit_effects(piece.global_position)
	world.credit_break(cell, str(name).to_int())
	world.remove_piece(cell)


## Server only, training only (AiPilot's --ai-shuffle flag): remove one random
## piece and add one connected piece (WorldShuffle), for every peer. Added
## pieces belong to nobody, so they use no one's quota.
func server_shuffle_world(rng: RandomNumberGenerator) -> void:
	if not multiplayer.is_server():
		return
	var players: Array[Vector3] = []
	for p: Node in get_tree().get_nodes_in_group("players"):
		players.append((p as Node3D).global_position)
	var change := WorldShuffle.pick(building_registry, players, rng)
	var remove: Variant = change["remove"]
	var add: Variant = change["add"]
	if remove == null and add == null:
		return
	var remove_cell: Vector3 = remove if remove != null else Vector3.ZERO
	var add_cell: Vector3 = add if add != null else Vector3.ZERO
	world_shuffle.rpc(remove != null, remove_cell, add != null, add_cell, change["type"])


@rpc("authority", "call_local", "reliable")
func world_shuffle(has_remove: bool, remove_cell: Vector3, has_add: bool, add_cell: Vector3, add_type: String) -> void:
	var world := BuildWorld.of(get_tree())
	if has_remove:
		world.remove_piece(remove_cell)
	if has_add:
		world.add_piece(add_cell, add_type)


func _ask_for_world_state() -> void:
	request_world_state.rpc_id(1)


# A client that just joined asks for the arena as the server has it now.
@rpc("any_peer", "reliable")
func request_world_state() -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	receive_world_state.rpc_id(multiplayer.get_remote_sender_id(), building_registry)


@rpc("authority", "reliable")
func receive_world_state(pieces: Dictionary) -> void:
	BuildWorld.of(get_tree()).apply_snapshot(pieces)
