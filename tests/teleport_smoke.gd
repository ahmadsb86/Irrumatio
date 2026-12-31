class_name TeleportSmoke
extends RefCounted

## The teleport part of the two-process match (MatchSmoke): the client buys two
## orthos while dead, links two of its floors and goes through; the host
## sees the same pieces, the same link and the client arriving. Then the host captures
## one, and both see it change hands. Adds no RPCs.

const FIRST := Vector3(17, -1, 0)
const FIRST_FROM := Vector3(18, -1, 0)
const SECOND := Vector3(14, -1, 0)
const SECOND_FROM := Vector3(15, -1, 0)
## Too close to the client's spawn.
const BANNED := Vector3(19, -1, 0)
const COUNT := 2

var smoke: MatchSmoke
var _hops := 0


func _init(p_smoke: MatchSmoke) -> void:
	smoke = p_smoke


func _count_hops() -> void:
	_world().hopped.connect(func(_link: TeleportLink) -> void: _hops += 1)


## The client, waiting to respawn.
func buy() -> void:
	for i in COUNT:
		smoke.me.buy(TeleportPiece.ORTHO)
	await smoke._until("the orthos are bought", func() -> bool: return _pending(smoke.me) == COUNT)


## The client, alive again and holding them.
func play_client() -> void:
	_count_hops()
	await smoke._until("the orthos are in hand", func() -> bool: return smoke.me.teleport_stock.size() == COUNT)
	await smoke._wait(Player.RESPAWN_SYNC_GRACE + MatchSmoke.SETTLE)  # until then the server ignores us
	var from := FIRST_FROM
	for cell: Vector3 in [FIRST, Vector3(16, -1, 0), SECOND_FROM, SECOND]:
		await smoke._stand_on(from)
		smoke.me.request_floor.rpc_id(1, cell)
		await smoke._until("the floor at %s is built" % cell, smoke._world().has_piece.bind(cell))
		from = cell
	await smoke._stand_on(FIRST_FROM)
	smoke.me.request_place_teleport.rpc_id(1, TeleportPiece.ORTHO, BANNED)
	smoke.me.request_place_teleport.rpc_id(1, TeleportPiece.ORTHO, FIRST)
	await smoke._until("the first is placed", _world().has_piece.bind(FIRST))
	await smoke._stand_on(SECOND_FROM)
	smoke.me.request_place_teleport.rpc_id(1, TeleportPiece.ORTHO, SECOND)
	await smoke._until("they are linked", _is_linked)
	smoke._check("none so close to a spawn", not _world().has_piece(BANNED))
	smoke._tell("teleports", _text())
	await smoke._stand_on(FIRST_FROM + Vector3(-0.4, 0, 0))  # at the edge, as when walking over it
	smoke.me.rotation.y = PI * 0.5  # toward -X
	await smoke._stand_on(FIRST)
	smoke.me.movement.keys.scripted = true
	smoke.me.movement.keys.held_keys[PlayerInput.TELEPORT_KEY] = true
	await smoke._until("the key takes it through", func() -> bool: return _hops == 1)
	smoke.me.movement.keys.held_keys.clear()
	smoke.me.movement.keys.scripted = false
	smoke._check("the client went through", smoke.me.global_position.distance_to(SECOND) < 1.0 and _hops == 1)
	smoke.me.request_deletion.rpc_id(1, SECOND, true)
	await smoke._wait(MatchSmoke.SETTLE)
	smoke._check("its floor doesn't break", smoke._world().has_piece(SECOND))
	await smoke._until("the host is seen capturing", func() -> bool: return smoke._host().capture_time > 0.5)
	await _changes_hands()
	smoke._check("the client owns one less", smoke.me.teleports_owned()[TeleportPiece.ORTHO] == COUNT - 1)


## The host watches.
func watch_host() -> void:
	_count_hops()
	await smoke._until("the client's pieces are linked", _is_linked)
	smoke._tell("teleports", _text())
	await smoke._until("the client is seen going through", func() -> bool: return _hops == 1)
	var client := smoke._client()
	var off := client.global_position.distance_to(client.sync_position)
	smoke._check("it is there at once (%.2f m off)" % off, off < 0.3)
	await smoke._stand_on(SECOND_FROM)
	smoke.me.movement.keys.scripted = true
	smoke.me.movement.keys.held_keys[PlayerInput.CAPTURE_KEY] = true
	await _changes_hands()
	smoke.me.movement.keys.held_keys.clear()
	smoke.me.movement.keys.scripted = false


func _changes_hands() -> void:
	await smoke._until(
		"the host has captured it", func() -> bool: return _world().pieces[SECOND].builder == SeedLayout.HOST_PEER
	)
	smoke._check("its link is cut", _world().live.is_empty())
	smoke._tell("captured", _text())


func _world() -> TeleportWorld:
	return TeleportWorld.of(smoke.get_tree())


func _is_linked() -> bool:
	return _world().live.size() == 1


func _pending(p: Player) -> int:
	return ShopRules.pending_count(p.pending, TeleportPiece.ORTHO)


func _text() -> String:
	return str(_world().all().map(func(piece: TeleportPiece) -> Array: return piece.to_data()))
