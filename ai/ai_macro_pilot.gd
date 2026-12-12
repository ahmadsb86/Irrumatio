class_name AiMacroPilot
extends Node

## Plays this peer's own player with a macro policy (rl/mtrain.py, exported by
## rl/mexport.py). Every DECISION_TICKS physics ticks it reads the game
## (AiSenses), works out the allowed options (AiPlan), runs the network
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


static func start(main: Node, path: String) -> void:
	var loaded := AiMacroNet.load_file(path)
	if loaded == null:
		main.get_tree().quit(2)
		return
	var pilot := AiMacroPilot.new()
	pilot.name = "AiPilot"
	pilot.net = loaded
	pilot.process_physics_priority = -1000  # keys before the player moves, like ReplayDriver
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
	var out := _steer.tick(snap["players"][mine], snap["players"][1 - mine], snap["pieces"])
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
	return AiSenses.snapshot(get_tree(), me, _opponent(), round_frac, [0, 0, 0, 0, 0])


func _decide(snap: Dictionary, mine: int) -> void:
	var start := Time.get_ticks_usec()
	var pl := AiPlan.observe(snap, mine)
	var obs := AiMacroObs.build(snap, mine, _last_option, pl.mask)
	_last_option = AiMacroNet.sample(net.logits(obs), _rng)
	_steer.start(pl.plan(_last_option), pl.nav, pl.node)
	_decide_ms = (Time.get_ticks_usec() - start) / 1000.0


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
