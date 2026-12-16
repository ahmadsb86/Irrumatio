class_name AiMacroPilot
extends Node

## Plays this peer's own player with a macro policy (rl/mtrain.py, exported by
## rl/mexport.py). Every DECISION_TICKS physics ticks it reads the game
## (AiSenses), updates what it knows of its opponent (AiSight: in sight now,
## or where it was last seen and how long ago), works out the allowed options (AiPlan), runs the network
## (AiMacroObs + AiMacroNet) and picks one; every tick AiSteer turns that plan
## into keys pressed through ReplayDriver.apply_action, the same path replays
## and a person's keys take. It owns no RPCs and changes no shared state
## directly: the bot is a normal client player. Owning peer only.

## Physics ticks per decision (rl/options.py DECISION_TICKS).
const DECISION_TICKS := 18
const ROUND_SECONDS := 20.0
const LOG_EVERY_SECONDS := 5

var net: AiMacroNet
var me: Player
var _rng := RandomNumberGenerator.new()
var _tick := 0
var _last_option := AiPlan.WAIT
var _round_start_ms := 0
var _last_points := -1
var _decide_ms := 0.0
var _steer := AiSteer.new()
var _sight := AiSight.new()
var _sight_fresh := true  # a round (re)started: the memory restarts at the next decision
var _vision_path := ""
var _record: AiGameRecord  # --ai-record: a whole game for the viewer (rl/viz/showcase.py)


static func start(main: Node, path: String) -> void:
	var loaded := AiMacroNet.load_file(path)
	if loaded == null:
		main.get_tree().quit(2)
		return
	var pilot := AiMacroPilot.new()
	pilot.name = "AiPilot"
	pilot.net = loaded
	pilot.process_physics_priority = -1000  # keys before the player moves, like ReplayDriver
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--ai-vision="):
			pilot._vision_path = arg.trim_prefix("--ai-vision=")
			print("[ai] writing the bot's view to %s (python -m rl.viz --live)" % pilot._vision_path)
	pilot._record = AiGameRecord.from_args(OS.get_cmdline_user_args())
	main.add_child(pilot)
	main.multiplayer.server_disconnected.connect(main.get_tree().quit)
	print("[ai] macro pilot loaded %s" % loaded.source)


func _physics_process(_delta: float) -> void:
	if me == null:
		me = _find_me()
		if me == null:
			return
		me.movement.keys.scripted = true
		me.movement.bhop_enabled = false  # the sim has no bunny-hop
		_round_start_ms = Time.get_ticks_msec()
		print("[ai] driving player %s" % me.name)
	_track_round()
	var snap := _snapshot()
	var mine := AiSenses.me_index(me)
	if _tick % DECISION_TICKS == 0:
		_decide(snap, mine)
	# The opponent as last seen, unless it was in sight at the decision (rl/pilot.py).
	var opp: Dictionary = (
		snap["players"][1 - mine] if _sight.seen else AiSight.believed(snap, mine)["players"][1 - mine]
	)
	var out := _steer.tick(snap["players"][mine], opp, snap["pieces"])
	ReplayDriver.apply_action(me, out)
	if _tick % (LOG_EVERY_SECONDS * Engine.physics_ticks_per_second) == 0:
		var p := me.global_position
		print(
			(
				"[ai] t=%ds at (%.1f, %.1f, %.1f) health %d points %d, option %d, decision %.1f ms"
				% [
					_tick / Engine.physics_ticks_per_second,
					p.x,
					p.y,
					p.z,
					me.health.current,
					me.points,
					_last_option,
					_decide_ms
				]
			)
		)
	_tick += 1


func _snapshot() -> Dictionary:
	var round_frac := minf((Time.get_ticks_msec() - _round_start_ms) / 1000.0 / ROUND_SECONDS, 1.0)
	var snap := AiSenses.snapshot(get_tree(), me, _opponent(), round_frac, [0, 0, 0, 0, 0])
	var mem := _sight.as_dict()
	snap["memory"] = [mem, mem]  # only this bot's own entry is read
	return snap


func _decide(snap: Dictionary, mine: int) -> void:
	var start := Time.get_ticks_usec()
	_look(snap, mine)
	var pl := AiPlan.observe(snap, mine)
	var obs := AiMacroObs.build(snap, mine, _last_option, pl.mask)
	_last_option = AiMacroNet.sample(net.logits(obs), _rng)
	_steer.start(pl.plan(_last_option), pl.nav, pl.node)
	_decide_ms = (Time.get_ticks_usec() - start) / 1000.0
	var option_name := AiPlan.NAMES[AiPlan.category(_last_option)]
	if not _vision_path.is_empty():
		var t := (Time.get_ticks_msec() - _round_start_ms) / 1000.0
		AiVision.write(_vision_path, AiVision.frame(snap, mine, t, option_name))
	if _record != null and _record.add(AiVision.frame(snap, mine, 0.0, option_name), _score(), _opponent() != null):
		print("[ai] game over %s, saved %s" % [_score(), _record.path])
		get_tree().quit()


## Points of the host's side and the other side.
func _score() -> Array:
	var out := [0, 0]
	for node: Node in get_tree().get_nodes_in_group("players"):
		out[AiSenses.me_index(node as Player)] += (node as Player).points
	return out


## Updates the memory of the opponent and puts it in `snap` (snap["memory"][mine]).
func _look(snap: Dictionary, mine: int) -> void:
	var opp: Dictionary = snap["players"][1 - mine]
	var node := _opponent()
	if _sight_fresh:
		_sight.reset(opp)
		_sight_fresh = false
	var in_sight := false
	if node != null and not bool(opp["pending"]):
		var space := me.get_world_3d().direct_space_state
		in_sight = AiSight.visible(space, me.camera.global_position, node, snap["clouds"])
	_sight.update(opp, 1 - mine, in_sight, DECISION_TICKS / float(Engine.physics_ticks_per_second))
	var mem := _sight.as_dict()
	snap["memory"] = [mem, mem]


func _find_me() -> Player:
	var id := multiplayer.get_unique_id()
	var node := get_parent().get_node_or_null(str(id)) as Player
	if node == null or node.player_input == null:
		return null
	return node


## The first player on the other side (host's side vs the joiners'), so with
## several bots joined (play_vs_ai.ps1 -Bots) each goes after the host, not a teammate.
func _opponent() -> Player:
	var my_side := AiSenses.me_index(me)
	for node: Node in get_tree().get_nodes_in_group("players"):
		if node != me and node is Player and AiSenses.me_index(node as Player) != my_side:
			return node as Player
	return null


## A training round starts fresh after every point, so the clock restarts at each score.
func _track_round() -> void:
	var total := 0
	for node: Node in get_tree().get_nodes_in_group("players"):
		total += (node as Player).points
	if total != _last_points:
		_last_points = total
		_round_start_ms = Time.get_ticks_msec()
		_last_option = AiPlan.WAIT
		_sight_fresh = true
