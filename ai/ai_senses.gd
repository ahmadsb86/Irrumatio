class_name AiSenses
extends RefCounted

## Reads the game into the snapshot AiObs expects (the sim's state names).
## Runs on the AI's own machine only, reads synced or local state, never sends
## or receives RPCs. The opponent is a remote player here, so values the
## client can't see (its swing cooldown, knockback timer, build tool) use the
## values a fresh player has.


static func snapshot(tree: SceneTree, me: Player, other: Player, round_frac: float, last_action: Array) -> Dictionary:
	var me_index := 0 if _peer_of(me) == SeedLayout.HOST_PEER else 1
	var players: Array = [{}, {}]
	players[me_index] = _own(tree, me)
	players[1 - me_index] = _remote(tree, other) if other != null else _absent(me_index)
	var actions: Array = [[0, 0, 0, 0, 0], [0, 0, 0, 0, 0]]
	actions[me_index] = last_action
	return {"players": players, "pieces": pieces(tree), "round_frac": round_frac, "last_action": actions}


static func me_index(me: Player) -> int:
	return 0 if _peer_of(me) == SeedLayout.HOST_PEER else 1


static func _peer_of(p: Player) -> int:
	return str(p.name).to_int()


static func _v(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func _own(tree: SceneTree, p: Player) -> Dictionary:
	var build := p.build_controller
	var input := p.player_input
	return {
		"pos": _v(p.global_position),
		"vel": _v(p.velocity),
		"yaw": p.rotation.y,
		"pitch": p.camera.rotation.x,
		"on_floor": p.is_on_floor(),
		"grounded": build.grounded_time if build != null else 0.0,
		"health": p.health.current,
		"quota": BuildWorld.of(tree).quota_left(_peer_of(p)),
		"can_attack": input != null and bool(input.get("_can_attack")),
		"build_equipped": p.held_items != null and p.held_items.equipped == HeldItems.BUILD,
		"last_ramp": build != null and build.last_build == BuildController.RAMP,
		"kb_timer": p.movement.knockback_timer,
		"respawn_left": p.movement.respawn_left,
		"pending": p.respawn_pending,
	}


static func _remote(tree: SceneTree, p: Player) -> Dictionary:
	var hidden := float(p.get("_hidden_left")) != INF
	return {
		"pos": _v(p.global_position),
		"vel": _v(p.sync_velocity),
		"yaw": p.rotation.y,
		"pitch": p.camera.rotation.x,
		"on_floor": true,
		"grounded": 1.0,
		"health": p.health.current,
		"quota": BuildWorld.of(tree).quota_left(_peer_of(p)),
		"can_attack": true,
		"build_equipped": false,
		"last_ramp": false,
		"kb_timer": 0.0,
		"respawn_left": 0.0,
		"pending": hidden or p.respawn_pending,
	}


## No opponent yet: one standing on its spawn floor.
static func _absent(me_index: int) -> Dictionary:
	var x := SeedLayout.LINE_LENGTH - 1.0 if me_index == 0 else 0.0
	var yaw := PI / 2.0 if me_index == 0 else -PI / 2.0
	return {
		"pos": [x, SeedLayout.LINE_Y + 0.4, 0.0],
		"vel": [0.0, 0.0, 0.0],
		"yaw": yaw,
		"pitch": 0.0,
		"on_floor": true,
		"grounded": 1.0,
		"health": PlayerHealth.MAX_HEALTH,
		"quota": BuildWorld.player_share(),
		"can_attack": true,
		"build_equipped": false,
		"last_ramp": false,
		"kb_timer": 0.0,
		"respawn_left": 0.0,
		"pending": false,
	}


## [x, y, z, kind, rdir, owner] per piece (kind 1 floor, 2 ramp; rdir: PlacementRules.AXES
## index; owner 0 nobody, 1 the host's player, 2 the other, as in the sim).
static func pieces(tree: SceneTree) -> Array:
	var out: Array = []
	var world := BuildWorld.of(tree)
	var registry: Dictionary = world.registry
	for cell: Vector3 in registry:
		var type := str(registry[cell])
		var kind := AiObs.KIND_FLOOR
		var rdir := 0
		if type.begins_with(PlacementRules.RAMP):
			kind = AiObs.KIND_RAMP
			var parts := type.split(":")[1].split(",")
			var dir := Vector3(parts[0].to_float(), 0.0, parts[2].to_float())
			rdir = maxi(0, PlacementRules.AXES.find(dir))
		var owner := 0
		if world.owners.has(cell):
			owner = 1 if int(world.owners[cell]) == SeedLayout.HOST_PEER else 2
		out.append([roundi(cell.x), roundi(cell.y), roundi(cell.z), kind, rdir, owner])
	return out
