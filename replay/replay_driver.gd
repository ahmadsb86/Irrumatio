class_name ReplayDriver
extends Node

## Dev only: plays a ReplayClip in one headless process and records the game
## state after every physics tick (ReplayRecorder), so the GPU simulator in
## sim/ can be checked against the real game ("round trip"). Started by
## main.gd with `-- --replay=<clip.json> --replay-out=<state.json>`; run the
## engine with `--headless --fixed-fps 165` so every frame is one physics tick.
## Normal play and real host / join never create it.
##
## Both players live in this one process with no network peer. Inputs go
## through the same code a person's do: held keys via PlayerKeys, presses as
## input events into PlayerInput.handle, look changes as rotations.

## The collision layer of player.tscn (bit value 4).
const PLAYER_LAYER := 4

## True while a replay runs (player.gd lets this process own both players).
static var active := false

var clip: ReplayClip
var players: Array[Player] = []
var recorder: ReplayRecorder
var _tick := 0


## Called from main.gd's _ready when the replay flags are present.
static func start_from_args(main: Node, args: PackedStringArray) -> void:
	var clip_path := ""
	var out_path := ""
	for arg: String in args:
		if arg.begins_with("--replay="):
			clip_path = arg.trim_prefix("--replay=")
		elif arg.begins_with("--replay-out="):
			out_path = arg.trim_prefix("--replay-out=")
	if clip_path.is_empty():
		return
	var clip := ReplayClip.load_file(clip_path)
	if clip == null:
		main.get_tree().quit(2)
		return
	active = true
	var driver := ReplayDriver.new()
	driver.name = "ReplayDriver"
	driver.clip = clip
	driver.process_physics_priority = -1000  # inputs before every player moves
	main.add_child(driver)
	driver._set_up(main, out_path)


func _set_up(main: Node, out_path: String) -> void:
	if clip.is_match:  # before the world exists
		PlayerShopNet.free_items = false
		SeedLayout.with_line = false
		PlayerHealth.respawn_delay = clip.respawn_delay
		MatchRules.buy_time = clip.buy_time
	ReplayClock.tick = 0
	for peer_id: int in [1, 2]:
		main.call("add_player_character", peer_id)
		var player := main.get_node(str(peer_id)) as Player
		players.append(player)
		player.movement.keys.scripted = true
		player.movement.bhop_enabled = clip.is_match  # off on the old line
	var world := BuildWorld.of(get_tree())
	for cell: Vector3 in clip.pieces:
		world.add_piece(cell, clip.pieces[cell])
	for i in players.size():
		var start: Dictionary = clip.starts[i] if i < clip.starts.size() else {}
		if not start.is_empty():
			players[i].global_position = start["pos"]
			players[i].rotation.y = start["yaw"]
			players[i].camera.rotation.x = start["pitch"]
			players[i].velocity = Vector3.ZERO
	recorder = ReplayRecorder.new()
	recorder.name = "ReplayRecorder"
	recorder.players = players
	recorder.out_path = out_path
	recorder.total_ticks = clip.ticks
	recorder.process_physics_priority = 1000  # after every player moved
	main.add_child(recorder)
	if players[1].player_input == null:
		push_warning("ReplayDriver: player 2 is not owned by this process; it will stand still")


func _physics_process(_delta: float) -> void:
	if _tick >= clip.ticks:
		return
	ReplayClock.tick = _tick + 1
	if clip.is_match and _tick == 0:
		players[0]._server_start_match()  # what the second player's joining does
	for event: Dictionary in clip.events.get(_tick, []):
		_apply_event(event)
	for player in players:
		hide_waiting(player)
	for i in players.size():
		apply_action(players[i], clip.action(i, _tick))
	_tick += 1


## Nobody hits a player that waits to respawn. Every other peer does this to its
## copy (RemotePresence); a replay owns both players, so it has no such copy.
static func hide_waiting(player: Player) -> void:
	player.collision_layer = 0 if player.movement.respawn_left > 0.0 else PLAYER_LAYER


# Sets up a situation: a player put somewhere, a piece with its builder, a purse,
# or the match clock.
func _apply_event(event: Dictionary) -> void:
	var player := players[int(event.get("player", 0))]
	match String(event["kind"]):
		"move":
			var p: Array = event["pos"]
			player.global_position = Vector3(p[0], p[1], p[2])
			player.rotation.y = float(event["yaw"])
			player.camera.rotation.x = float(event["pitch"])
			player.velocity = Vector3.ZERO
		"piece":
			var c: Array = event["cell"]
			BuildWorld.of(get_tree()).add_piece(Vector3(c[0], c[1], c[2]), String(event["type"]), int(event["owner"]))
		"purse":
			player.credits = int(event["credits"])
			player.bricks = int(event["bricks"])
		"health":
			player.health.current = float(event["health"])
		"points":
			player.points = int(event["points"])
		"hit_off":
			player.movement.walk_off.hit_off = true
		"clock":
			MatchState.of(get_tree()).match_time = float(event["time"])


## One tick of scripted input: [bits, yaw change, pitch change] (ReplayClip's
## action).
static func apply_action(player: Player, action: Array) -> void:
	var bits := int(action[0])
	var keys := player.movement.keys
	keys.held_keys.clear()
	keys.held_actions.clear()
	keys.held_buttons.clear()
	for pair: Array in [
		[ReplayClip.BIT_FORWARD, KEY_W],
		[ReplayClip.BIT_BACK, KEY_S],
		[ReplayClip.BIT_LEFT, KEY_A],
		[ReplayClip.BIT_RIGHT, KEY_D],
		[ReplayClip.BIT_SLIDE, SlideMove.KEY],
		[ReplayClip.BIT_CAPTURE, PlayerInput.CAPTURE_KEY]
	]:
		if ReplayClip.has_bit(bits, pair[0]):
			keys.held_keys[pair[1]] = true
	if ReplayClip.has_bit(bits, ReplayClip.BIT_JUMP):
		keys.held_keys[KEY_SPACE] = true
		keys.held_actions[&"ui_accept"] = true
	for pair: Array in [
		[ReplayClip.BIT_HOLD_FLOOR, &"floor"],
		[ReplayClip.BIT_HOLD_RAMP, &"ramp"],
		[ReplayClip.BIT_HOLD_LEFT, &"attack"]
	]:
		if ReplayClip.has_bit(bits, pair[0]):
			keys.held_actions[pair[1]] = true
	if ReplayClip.has_bit(bits, ReplayClip.BIT_HOLD_RIGHT):
		keys.held_buttons[PlayerInput.HEAVY_BUTTON] = true
	for i in ReplayClip.GOODS.size():  # the shop also works while waiting to respawn
		if ReplayClip.has_bit(bits, 1 << (ReplayClip.BUY_SHIFT + i)):
			player.buy(ReplayClip.GOODS[i])
		if ReplayClip.has_bit(bits, 1 << (ReplayClip.REFUND_SHIFT + i)):
			player.refund(ReplayClip.GOODS[i])
	if player.player_input == null or player.movement.respawn_left > 0.0:
		return  # PlayerInput.handle ignores everything while waiting to respawn
	# Order inside a tick: items, the attack release, the throw key (press,
	# then release: both in one tick is a tap throw), then one press, then
	# looking (the build ray still points where it did after the last physics
	# tick, as in the game).
	for pair: Array in [
		[ReplayClip.BIT_EQUIP_BAT, HeldItems.KEYS[HeldItems.BAT]],
		[ReplayClip.BIT_EQUIP_BUILD, HeldItems.KEYS[HeldItems.BUILD]],
		[ReplayClip.BIT_EQUIP_SMOKE, HeldItems.KEYS[HeldItems.SMOKE]],
		[ReplayClip.BIT_EQUIP_IMPULSE, HeldItems.KEYS[HeldItems.IMPULSE]],
		[ReplayClip.BIT_EQUIP_CROSS, HeldItems.KEYS[HeldItems.CROSS]],
		[ReplayClip.BIT_EQUIP_ORTHO, HeldItems.KEYS[HeldItems.ORTHO]],
		[ReplayClip.BIT_EQUIP_ZONE, HeldItems.KEYS[HeldItems.ZONE]]
	]:
		if ReplayClip.has_bit(bits, pair[0]):
			player.player_input.handle(_key_event(pair[1]))
	if ReplayClip.has_bit(bits, ReplayClip.BIT_WHEEL_DOWN):
		player.player_input.handle(_button_event(MOUSE_BUTTON_WHEEL_DOWN))
	if ReplayClip.has_bit(bits, ReplayClip.BIT_WHEEL_UP):
		player.player_input.handle(_button_event(MOUSE_BUTTON_WHEEL_UP))
	if ReplayClip.has_bit(bits, ReplayClip.BIT_RELEASE):
		player.player_input.handle(_button_event(MOUSE_BUTTON_LEFT, false))
	if ReplayClip.has_bit(bits, ReplayClip.BIT_THROW):
		player.player_input.handle(_key_event(PlayerInput.THROW_KEY))
	if ReplayClip.has_bit(bits, ReplayClip.BIT_THROW_RELEASE):
		player.player_input.handle(_key_event(PlayerInput.THROW_KEY, false))
	if ReplayClip.has_bit(bits, ReplayClip.BIT_FLOOR):
		player.player_input.handle(_button_event(MOUSE_BUTTON_XBUTTON1))
	elif ReplayClip.has_bit(bits, ReplayClip.BIT_RAMP):
		player.player_input.handle(_button_event(MOUSE_BUTTON_MIDDLE))
	elif ReplayClip.has_bit(bits, ReplayClip.BIT_ATTACK):
		player.player_input.handle(_button_event(MOUSE_BUTTON_LEFT))
	elif ReplayClip.has_bit(bits, ReplayClip.BIT_HEAVY):
		player.player_input.handle(_button_event(MOUSE_BUTTON_RIGHT))
	var yaw_change := float(action[1])
	var pitch_change := float(action[2])
	if yaw_change != 0.0:
		player.rotate_y(yaw_change)
	if pitch_change != 0.0:
		var limit := deg_to_rad(PlayerInput.PITCH_LIMIT_DEG)
		player.camera.rotation.x = clampf(player.camera.rotation.x + pitch_change, -limit, limit)


static func _key_event(code: Key, pressed := true) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = pressed
	return e


static func _button_event(button: MouseButton, pressed := true) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	return e
