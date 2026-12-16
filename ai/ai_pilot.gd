class_name AiPilot
extends Node

## Plays this peer's own player with the trained policy (rl/, exported to
## ai/policy.json). Started by main.gd with `-- --join --ai=res://ai/policy.json`
## (tools/play_vs_ai.ps1). Every REPEAT physics ticks it reads the game
## (AiSenses), runs the network (AiObs + AiNet) and picks keys; every tick it
## presses them through ReplayDriver.apply_action, the same path replays and a
## person's keys take. It owns no RPCs and changes no shared state directly:
## the bot is a normal client player. Owning peer only.

## Physics ticks per decision (rl/spaces.py REPEAT).
const REPEAT := 6
## Seconds of a training round, for the clock input (rl/env.py round_seconds).
const ROUND_SECONDS := 20.0
const MOVE_BITS: Array[int] = [0, 1, 1 | 4, 4, 2 | 4, 2, 2 | 8, 8, 1 | 8]
const ACTION_BITS: Array[int] = [
	0, ReplayClip.BIT_EQUIP_BAT | ReplayClip.BIT_ATTACK, ReplayClip.BIT_FLOOR, ReplayClip.BIT_RAMP
]
const TURN_DEG: Array[float] = [0.0, 1.0, -1.0, 3.0, -3.0, 8.0, -8.0, 20.0, -20.0, 45.0, -45.0]
const PITCH_DEG: Array[float] = [0.0, 2.0, -2.0, 8.0, -8.0, 25.0, -25.0]
const MOVE := 0
const JUMP := 1
const ACTION := 2
const TURN := 3
const PITCH := 4
## Ticks between status lines in the log.
const LOG_EVERY_SECONDS := 5

var net: AiNet
var me: Player
var _rng := RandomNumberGenerator.new()
var _tick := 0
var _last: Array = [0, 0, 0, 0, 0]
var _round_start_ms := 0
var _last_points := -1
var _decide_ms := 0.0


## Called from main.gd's _ready; does nothing without --ai=PATH.
static func start_from_args(main: Node, args: PackedStringArray) -> void:
	var path := ""
	for arg: String in args:
		if arg.begins_with("--ai="):
			path = arg.trim_prefix("--ai=")
	if path.is_empty():
		return
	if AiFreeNet.is_free(path):
		AiFreePilot.start(main, path)
		return
	if AiMacroNet.is_macro(path):
		AiMacroPilot.start(main, path)
		return
	var loaded := AiNet.load_file(path)
	if loaded == null:
		main.get_tree().quit(2)
		return
	var pilot := AiPilot.new()
	pilot.name = "AiPilot"
	pilot.net = loaded
	pilot.process_physics_priority = -1000  # keys before the player moves, like ReplayDriver
	main.add_child(pilot)
	# The bot's game has nothing to do once the host is gone.
	main.multiplayer.server_disconnected.connect(main.get_tree().quit)
	print("[ai] pilot loaded %s" % loaded.source)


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
	if _tick % REPEAT == 0:
		_decide()
	_press(_tick % REPEAT == 0)
	if _tick % (LOG_EVERY_SECONDS * Engine.physics_ticks_per_second) == 0:
		var p := me.global_position
		print(
			(
				"[ai] t=%ds at (%.1f, %.1f, %.1f) health %d points %d, decision %.1f ms"
				% [_tick / Engine.physics_ticks_per_second, p.x, p.y, p.z, me.health.current, me.points, _decide_ms]
			)
		)
	_tick += 1


func _find_me() -> Player:
	var id := multiplayer.get_unique_id()
	var node := get_parent().get_node_or_null(str(id)) as Player
	if node == null or node.player_input == null:
		return null
	return node


func _opponent() -> Player:
	for node: Node in get_tree().get_nodes_in_group("players"):
		if node != me and node is Player:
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


func _decide() -> void:
	var start := Time.get_ticks_usec()
	var round_frac := minf((Time.get_ticks_msec() - _round_start_ms) / 1000.0 / ROUND_SECONDS, 1.0)
	var snap := AiSenses.snapshot(get_tree(), me, _opponent(), round_frac, _last)
	var obs := AiObs.build(snap, AiSenses.me_index(me))
	var picked := AiNet.sample(net.logits(obs), _rng)
	_last = picked
	_decide_ms = (Time.get_ticks_usec() - start) / 1000.0


func _press(first_tick: bool) -> void:
	var bits := MOVE_BITS[int(_last[MOVE])]
	if int(_last[JUMP]) == 1:
		bits |= ReplayClip.BIT_JUMP
	if first_tick:
		bits |= ACTION_BITS[int(_last[ACTION])]
	var dyaw := deg_to_rad(TURN_DEG[int(_last[TURN])]) / REPEAT
	var dpitch := deg_to_rad(PITCH_DEG[int(_last[PITCH])]) / REPEAT
	ReplayDriver.apply_action(me, [bits, dyaw, dpitch])
