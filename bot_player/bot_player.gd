class_name BotPlayer
extends Node

## The learned bot (bot/) as a player of the real game. It runs in a game of its own, which
## joined like anyone's (--join): it presses that player's keys, and the network, the server's
## checks and the rules are the ones a person gets. bot/show.py starts it with
## `-- --join --bot=PORT` and does the thinking: it is sent the match as this machine knows it
## (BotSenses) and answers with the keys of the next ticks. Local socket only, no RPCs.

const FLAG := "--bot="
## Most of a tick may pass waiting for an answer; longer, and the last keys stay down.
const WAIT_USEC := 4000
const POLL_USEC := 100
## What stays held while an answer is late: walking and jumping, never a new press.
const HELD := (
	ReplayClip.BIT_FORWARD | ReplayClip.BIT_BACK | ReplayClip.BIT_LEFT | ReplayClip.BIT_RIGHT | ReplayClip.BIT_JUMP
)
const BUILD_HELD := ReplayClip.BIT_HOLD_FLOOR | ReplayClip.BIT_HOLD_RAMP | ReplayClip.BIT_CAPTURE

var _line := StreamPeerTCP.new()
var _senses := BotSenses.new()
## The keys still to press, a tick each: [bits, yaw change, pitch change].
var _keys: Array = []
var _held := 0
var _asked := false
var _heard := ""
var _since := 0.0


## Called from main.gd's _ready with the launch flags; does nothing without its own.
static func start_from_args(main: Node, args: PackedStringArray) -> void:
	for arg in args:
		if arg.begins_with(FLAG):
			var bot := BotPlayer.new()
			bot.name = "BotPlayer"
			bot.process_physics_priority = -1000  # keys before the player moves
			bot._line.connect_to_host("127.0.0.1", arg.trim_prefix(FLAG).to_int())
			main.add_child(bot)


func _ready() -> void:
	Engine.max_fps = Engine.physics_ticks_per_second  # nobody watches this one
	var quit := func() -> void: get_tree().quit()
	multiplayer.server_disconnected.connect(quit)
	multiplayer.connection_failed.connect(quit)


func _physics_process(delta: float) -> void:
	_line.poll()
	if _line.get_status() in [StreamPeerTCP.STATUS_ERROR, StreamPeerTCP.STATUS_NONE]:
		get_tree().quit()  # the bot's mind is gone
		return
	var me := get_parent().get_node_or_null(str(multiplayer.get_unique_id())) as Player
	var other := _opponent(me)
	if other == null or _line.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return
	me.movement.keys.scripted = true
	_since += delta
	_senses.tick(me, delta)
	if _keys.is_empty():
		if not _asked:
			_line.put_data((JSON.stringify(_senses.read(me, other, _since)) + "\n").to_utf8_buffer())
			_asked = true
			_since = 0.0
		_listen()
	var now: Array = [_held, 0.0, 0.0]
	if not _keys.is_empty():
		now = _keys.pop_front()
		_held = int(now[0]) & (HELD | BUILD_HELD)
	ReplayDriver.apply_action(me, now)


func _opponent(me: Player) -> Player:
	if me == null or me.player_input == null:
		return null
	for node in get_tree().get_nodes_in_group("players"):
		if node != me and node is Player:
			return node as Player
	return null


func _listen() -> void:
	var until := Time.get_ticks_usec() + WAIT_USEC
	while true:
		_line.poll()
		var size := _line.get_available_bytes()
		if size > 0:
			_heard += _line.get_utf8_string(size)
		if _heard.ends_with("\n"):
			_keys = JSON.parse_string(_heard) as Array
			_heard = ""
			_asked = false
			return
		if Time.get_ticks_usec() >= until:
			return
		OS.delay_usec(POLL_USEC)
