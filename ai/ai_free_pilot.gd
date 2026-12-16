class_name AiFreePilot
extends Node

## Plays this peer's own player with a free policy (rl/free, exported by
## rl/free/fexport.py). Every DECISION_TICKS physics ticks it reads the game
## (AiFreeSenses), updates what it knows of its opponent (AiSight), plans a
## path to its target (AiFreeNav), runs the network (AiFreeObs + AiFreeNet)
## and picks one choice per head; every tick AiFreeDrive turns those into keys
## pressed through ReplayDriver.apply_action, the same path replays and a
## person's keys take. It owns no RPCs and changes no shared state directly:
## the bot is a normal client player. Owning peer only.

## Physics ticks per decision (sim/cpp/fb/fb.h DECISION_TICKS).
const DECISION_TICKS := 18
## The training game the clock input was learned on (rl/free/schedule.py GAMES "C").
const TARGET_POINTS := 7
const MAX_SECONDS := 200.0
const LOG_EVERY_SECONDS := 5

var net: AiFreeNet
var me: Player
var _rng := RandomNumberGenerator.new()
var _tick := 0
var _game_ticks := 0
var _last_points := -1
var _decide_ms := 0.0
var _drive := AiFreeDrive.new()
var _sight := AiSight.new()
var _sight_fresh := true  # a round (re)started: the memory restarts at the next decision
var _picked: Array = [1, 0, 0, 0, 0, 0, 0, 0]


static func start(main: Node, path: String) -> void:
	var loaded := AiFreeNet.load_file(path)
	if loaded == null:
		main.get_tree().quit(2)
		return
	var pilot := AiFreePilot.new()
	pilot.name = "AiPilot"
	pilot.net = loaded
	pilot.process_physics_priority = -1000  # keys before the player moves, like ReplayDriver
	main.add_child(pilot)
	main.multiplayer.server_disconnected.connect(main.get_tree().quit)
	print("[ai] free pilot loaded %s" % loaded.source)


func _physics_process(_delta: float) -> void:
	if me == null:
		me = _find_me()
		if me == null:
			return
		me.movement.keys.scripted = true
		me.movement.bhop_enabled = false  # the sim has no bunny-hop
		print("[ai] driving player %s" % me.name)
	_track_round()
	var snap := AiFreeSenses.snapshot(get_tree(), me, _opponent(), _game())
	var mine := AiSenses.me_index(me)
	var k := _tick % DECISION_TICKS
	if k == 0:
		_decide(snap, mine)
	ReplayDriver.apply_action(me, _drive.tick(snap["players"][mine], k))
	if _tick % (LOG_EVERY_SECONDS * Engine.physics_ticks_per_second) == 0:
		var p := me.global_position
		print(
			(
				"[ai] t=%ds at (%.1f, %.1f, %.1f) health %d points %d, heads %s, decision %.1f ms"
				% [
					_tick / Engine.physics_ticks_per_second,
					p.x,
					p.y,
					p.z,
					me.health.current,
					me.points,
					str(_picked),
					_decide_ms
				]
			)
		)
	_tick += 1
	_game_ticks += 1


func _game() -> Dictionary:
	var ticks := mini(_game_ticks, int(MAX_SECONDS * Engine.physics_ticks_per_second))
	return {"target_points": TARGET_POINTS, "max_seconds": MAX_SECONDS, "ticks": ticks}


func _decide(snap: Dictionary, mine: int) -> void:
	var start := Time.get_ticks_usec()
	_look(snap, mine)
	_drive.replan(snap, mine)
	var pl := {"has_tgt": _drive.has_tgt, "tgt": _drive.tgt}
	var flat := AiFreeObs.flat(snap, mine, _drive.nav, pl)
	var local := AiFreeObs.local(snap, mine, _drive.nav)
	var arena := AiFreeObs.arena(snap, mine)
	var mask := AiFreeSenses.masks(snap, mine, _drive.has_tgt)
	_picked = AiFreeNet.sample(net.logits(flat, local, arena, mask), _rng)
	_drive.begin(snap, mine, _picked)
	_decide_ms = (Time.get_ticks_usec() - start) / 1000.0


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
	snap["memory"] = [mem, mem]  # only this bot's own entry is read


func _find_me() -> Player:
	var id := multiplayer.get_unique_id()
	var node := get_parent().get_node_or_null(str(id)) as Player
	if node == null or node.player_input == null:
		return null
	return node


## The first player on the other side (host's side vs the joiners').
func _opponent() -> Player:
	var my_side := AiSenses.me_index(me)
	for node: Node in get_tree().get_nodes_in_group("players"):
		if node != me and node is Player and AiSenses.me_index(node as Player) != my_side:
			return node as Player
	return null


## A new game (the points went down) restarts the clock, the memory and the plan.
## A point alone keeps them, as in the sim (fb_env.cpp: only a new game resets rows).
func _track_round() -> void:
	var total := 0
	for node: Node in get_tree().get_nodes_in_group("players"):
		total += (node as Player).points
	if total < _last_points:
		_game_ticks = 0
		_sight_fresh = true
		_drive = AiFreeDrive.new()
	_last_points = total
