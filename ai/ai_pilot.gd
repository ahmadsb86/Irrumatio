class_name AiPilot
extends Node

## Lets a trained AI (AiBrain) play this peer's player in place of a person.
## Added by main.gd only when the game is launched with --ai=<genome.json>
## (after "--"); without that flag nothing here runs. It drives the player
## through AiActions (the normal input path) and sends no RPCs, so the game
## and its networking are the same as with a person playing.
##
## Flags (after "--", next to --host / --join / --port=N):
##   --ai=PATH          genome file to play with (training/genome.py format)
##   --ai-out=PATH      write the match result (AiMatchStats) here, then quit
##   --ai-seconds=N     game seconds the match lasts (0 or missing = endless)
##   --ai-speed=K       run the game K times faster (training; both peers must match)
##   --ai-wait=N        real seconds to wait for an opponent before giving up (0 = forever)
##   --ai-shuffle=1     host only, training: every SHUFFLE_MIN..SHUFFLE_MAX game seconds
##                      the server removes one random piece and adds one (WorldShuffle)

const DECISIONS_PER_SECOND := 15.0
const DEFAULT_WAIT := 60.0
const SHUFFLE_MIN := 8.0
const SHUFFLE_MAX := 15.0

var _brain: AiBrain
var _senses: AiSenses
var _actions: AiActions
var _stats: AiMatchStats
var _out_path := ""
var _match_seconds := 0.0
var _wait_seconds := DEFAULT_WAIT
var _decision_timer := 0.0
var _announced := false
var _finished := false
var _shuffle := false
var _shuffle_timer := 0.0
var _rng := RandomNumberGenerator.new()


## Adds a pilot under `main` when the command line asks for one.
static func attach_from_args(main: Node) -> void:
	var flags := _flags()
	if not flags.has("ai"):
		return
	var brain := AiBrain.load_file(flags["ai"])
	if brain == null:
		main.get_tree().quit(3)
		return
	if brain.inputs != AiSenses.INPUT_SIZE or brain.outputs != AiActions.OUTPUT_SIZE:
		push_error(
			(
				"AiPilot: genome is %d -> %d, the game needs %d -> %d"
				% [brain.inputs, brain.outputs, AiSenses.INPUT_SIZE, AiActions.OUTPUT_SIZE]
			)
		)
		main.get_tree().quit(3)
		return
	var pilot := AiPilot.new()
	pilot.name = "AiPilot"
	pilot._brain = brain
	pilot._out_path = flags.get("ai-out", "")
	pilot._match_seconds = float(flags.get("ai-seconds", "0"))
	pilot._wait_seconds = float(flags.get("ai-wait", str(DEFAULT_WAIT)))
	pilot._shuffle = flags.get("ai-shuffle", "0") == "1"
	_set_speed(float(flags.get("ai-speed", "1")))
	main.add_child(pilot)


# "--name=value" user args as name -> value.
static func _flags() -> Dictionary:
	var out: Dictionary = {}
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--") and "=" in arg:
			var at := arg.find("=")
			out[arg.substr(2, at - 2)] = arg.substr(at + 1)
	return out


# Same physics step, just more of them per real second, so the game plays the
# same, only faster (timers and countdowns follow time_scale).
static func _set_speed(speed: float) -> void:
	if speed <= 1.0:
		return
	var ticks: int = ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60)
	Engine.time_scale = speed
	Engine.physics_ticks_per_second = roundi(ticks * speed)
	Engine.max_physics_steps_per_frame = maxi(8, ceili(speed * 8.0))


func _ready() -> void:
	multiplayer.server_disconnected.connect(_finish)
	multiplayer.peer_disconnected.connect(func(_id: int) -> void: _finish())


func _physics_process(delta: float) -> void:
	if _finished:
		return
	var me := _my_player()
	var opponent := _opponent_of(me)
	if me == null or opponent == null or me.movement == null or me.player_input == null:
		if me != null and not _announced:
			_announced = true
			print("[ai] ready")  # training/match.py starts the client once the host says this
		if _wait_seconds > 0.0 and Time.get_ticks_msec() / 1000.0 > _wait_seconds and _stats == null:
			print("[ai] no opponent came")
			_finish()
		return
	if _stats == null:
		_senses = AiSenses.new(str(me.name).to_int() == SeedLayout.HOST_PEER)
		_actions = AiActions.new(me)
		_stats = AiMatchStats.new()
		print("[ai] match started")
	_stats.tick(me, opponent, _senses, _actions, delta)
	_tick_shuffle(me, delta)
	if _match_seconds > 0.0 and _stats.seconds >= _match_seconds:
		_finish()
		return
	if me.movement.respawn_left > 0.0:
		_actions.release_all()  # frozen anyway; don't keep keys down into the next life
		return
	_decision_timer -= delta
	if _decision_timer > 0.0:
		return
	var step := 1.0 / DECISIONS_PER_SECOND
	_decision_timer += step
	_actions.apply(_brain.think(_senses.observe(me, opponent, step)))


# Only the server changes the arena; the pilot just says when (see --ai-shuffle).
func _tick_shuffle(me: Player, delta: float) -> void:
	if not _shuffle or not multiplayer.is_server():
		return
	_shuffle_timer -= delta
	if _shuffle_timer > 0.0:
		return
	_shuffle_timer = _rng.randf_range(SHUFFLE_MIN, SHUFFLE_MAX)
	if _stats.seconds > 1.0:  # not at the very start
		me.server_shuffle_world(_rng)


func _my_player() -> Player:
	var peer := multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer:
		return null
	if peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return null
	return get_parent().get_node_or_null(str(multiplayer.get_unique_id())) as Player


func _opponent_of(me: Player) -> Player:
	if me == null:
		return null
	for p: Node in get_tree().get_nodes_in_group("players"):
		if p != me:
			return p as Player
	return null


func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _actions:
		_actions.release_all()
	if _stats and not _out_path.is_empty():
		_stats.save(_out_path)
	print("[ai] done: %s" % (JSON.stringify(_stats.to_dict()) if _stats else "no match"))
	print("[ai] world: %s" % _world_summary())
	get_tree().quit()  # match over, or the other side left (e.g. closed its window)


# Piece count and hash, so a run can check both peers ended with the same arena.
func _world_summary() -> String:
	var cells: Array[String] = []
	var registry := BuildWorld.of(get_tree()).registry
	for cell: Vector3 in registry:
		cells.append("%s=%s" % [cell, registry[cell]])
	cells.sort()
	return "%d pieces, hash %d" % [cells.size(), "|".join(cells).hash()]
