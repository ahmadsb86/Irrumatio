class_name BotSenses
extends RefCounted

## What the learned bot needs to know of the match, as this machine knows it: its own
## player from its components, the other one from the synced state, and the shared worlds.
## bot/live.py puts it into the sim's arrays under the same names. It only reads; no
## networking. Runs in the bot's own game (BotPlayer).

const TELEPORT_KINDS := TeleportPiece.KINDS
## Seconds the server keeps a fresh player safe, and out of flags and captures: it does not
## tell the player, so the bot counts for itself from when it is back at its spawn.
const FRESH := PlayerCombatNet.SPAWN_PROTECTION
const AT_SPAWN := 0.3
const JUMPED := 1.0

var _world_seen := []
var _fresh_left := 0.0
var _last_at := Vector3.INF


## Every physics tick, so a respawn isn't missed.
func tick(me: Player, delta: float) -> void:
	_fresh_left = maxf(_fresh_left - delta, 0.0)
	var at := me.global_position
	var spawn := SeedLayout.spawn_position(str(me.name).to_int())
	if at.distance_to(spawn) < AT_SPAWN and (_last_at == Vector3.INF or at.distance_to(_last_at) > JUMPED):
		_fresh_left = FRESH
	_last_at = at


## The pieces only come along when they changed.
func read(me: Player, other: Player, seconds: float) -> Dictionary:
	var tree := me.get_tree()
	return {
		"p": _side(me),
		"seconds": seconds,
		"me": _own_body(me),
		"you": _other_body(other),
		"match": _match(MatchState.of(tree)),
		"teleports": _teleports(TeleportWorld.of(tree)),
		"stock": me.teleport_stock.map(func(piece: TeleportPiece) -> int: return TELEPORT_KINDS.find(piece.kind)),
		"clouds": _clouds([me, other]),
		"pieces": _pieces(BuildWorld.of(tree)),
	}


static func _side(player: Player) -> int:
	return SeedLayout.team_of(str(player.name).to_int())


func _own_body(p: Player) -> Dictionary:
	var move := p.movement
	var input := p.player_input
	var out := _shared(p)
	out.merge(
		{
			"pos": _list(p.global_position),
			"vel": _list(p.velocity),
			"yaw": p.rotation.y,
			"pitch": p.camera.rotation.x,
			"item": ReplayClip.ITEM_NUMBERS[p.held_items.equipped],
			"has_bat": int(p.has_bat),
			"owns_bat": int(p.owns_bat),
			"health": p.health.current,
			"respawn_left": move.respawn_left,
			"on_floor": int(move.on_floor()),
			"can_attack": int(input.get("_can_attack")),
			"cooldown": maxf((int(input.get("_cooldown_ends_ms")) - ReplayClock.now_ms()) / 1000.0, 0.0),
			"kb_timer": move.knockback_timer,
			"credits": p.credits,
			"bricks": p.bricks,
			"buy": ReplayClip.GOODS.map(func(good: String) -> int: return ShopRules.pending_count(p.pending, good)),
			"impulse_left": p.held_items.impulse_left,
			"smoke_left": p.held_items.smoke_left,
			"charge_time": maxf(float(input.get("_charge_time")), -1.0),
			"charge_item": ReplayClip.ITEM_NUMBERS[input.get("_charge_item")],
			"slide_left": move.slide.left,
			"slide_cd": float(move.slide.get("_cooldown")),
			"slide_on": int(move.slide.active),
			"bhop_count": move.bhop_count,
			"time_on_ground": move.time_on_ground,
			"mom_on": int(move.momentum.active),
			"wall_on": int(move.wall.active),
			"wall_spent": int(move.wall.get("_spent")),
			"protect": _fresh_left,
			"pending": int(_fresh_left > 0.0),
			"tp_spent_on": int(p.teleport_step.get("_spent") != null),
		}
	)
	return out


func _other_body(p: Player) -> Dictionary:
	var bare := p.sync_item == 0
	var held := HeldItems.BAT if bare else HeldItems.ORDER[p.sync_item - 1]
	var out := _shared(p)
	(
		out
		. merge(
			{
				"pos": _list(p.sync_position),
				"vel": _list(p.sync_velocity),
				"yaw": p.sync_rotation,
				"pitch": p.sync_look,
				"item": ReplayClip.ITEM_NUMBERS[held],
				"has_bat": int(not bare),
				"respawn_left": p.movement.respawn_left,
			}
		)
	)
	return out


# What every machine is told of every player.
func _shared(p: Player) -> Dictionary:
	return {
		"points": p.points,
		"stun_left": p.stun_left,
		"stun_heavy": int(p.stun_heavy),
		"cap": [int(p.capture_cell != TeleportPiece.NOWHERE), p.capture_time],
		"bat": _flying(p, "ThrownBat"),
		"smoke": _flying(p, "ThrownSmoke"),
		"impulse": _flying(p, "ThrownImpulse"),
	}


# Where a thrown thing is and its speed; empty when none is in the air.
func _flying(p: Player, thing: String) -> Array:
	var thrown := p.get_node_or_null(thing) as Node3D
	if thrown == null or not thrown.get("flying"):
		return []
	var speed: Vector3 = thrown.get("_velocity")
	return _list(thrown.global_position) + _list(speed)


func _match(state: MatchState) -> Dictionary:
	var mints: Array = []
	for cell in state.mint_owner:
		mints.append([cell.x, cell.z, state.mint_owner[cell]])
	return {
		"time": state.match_time,
		"flag_state": state.flag_state,
		"flag_left": state.flag_return_left,
		"flag_carrier": state.flag_carrier.map(_player_number),
		"flag_pos": state.flag_position.map(_list),
		"mints": mints,
	}


func _teleports(world: TeleportWorld) -> Array:
	return world.all().map(
		func(piece: TeleportPiece) -> Array:
			return _list(piece.cell) + [TELEPORT_KINDS.find(piece.kind), _player_number(piece.builder)]
	)


func _clouds(owners: Array[Player]) -> Array:
	var out: Array = []
	for player in owners:
		for child in player.get_children():
			var cloud := child as SmokeCloud
			if cloud and not cloud.is_queued_for_deletion():
				out.append(_list(cloud.base) + [float(cloud.get("_age"))])
	return out


# x, y, z, kind, ramp direction, owner, damaged. Null when nothing changed since the last time.
func _pieces(world: BuildWorld) -> Variant:
	var now := [world.get_instance_id(), world.version, world.damaged.size()]
	if now == _world_seen:
		return null
	_world_seen = now
	var out: Array = []
	for cell: Vector3 in world.registry:
		var type := String(world.registry[cell]).split(":")
		var ramp := type[0] == PlacementRules.RAMP
		var way := PlacementRules.AXES.find(PlacementRules.parse_dir(type[1])) if ramp else 0
		var builder := _player_number(world.owners.get(cell, 0))
		out.append(_list(cell) + [2 if ramp else 1, way, builder, int(world.is_damaged(cell))])
	return out


# The sim's players are 1 and 2; 0 is nobody.
static func _player_number(peer: int) -> int:
	return 0 if peer == 0 else SeedLayout.team_of(peer) + 1


static func _list(v: Vector3) -> Array:
	return [v.x, v.y, v.z]
