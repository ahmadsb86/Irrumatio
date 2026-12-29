extends SceneTree

## Dev only: films the game's animations frame by frame, at an exact 60 frames a
## second whatever the machine does, so moves can be judged pose by pose.
## Use reel.sh, which also makes the video and the contact sheet:
##   sh animation/studio/reel.sh NAME VIEW key=value ...
## VIEW  hand   a real game through the player's eyes, playing a script of keys and clicks
##       body   the same script played by an opponent, seen by a camera that follows it.
##              Its positions arrive late and uneven, like over the internet.
## do=      the script: "0.5:light 1.0:heavy 2.0:+w 3.0:-w 3.0:hop" (seconds:what)
##          light heavy hold release throw(hold F) +w -w +s +a +d hop +hop -hop slide
##          turn=deg (over 0.3 s) look=deg bat build cross ortho zone impulse smoke
##          floor hit=x,z hitheavy=x,z (from that side) die refill
## secs=3   cam=side|front|back|close|high   ping=60 (ms)   ground=flat|ramp
## hud=1 keeps the HUD   out=folder for the frames

const MAIN := "res://Main.tscn"
const FIRST_PORT := 20000
const PORTS := 20000
const FPS := 60
const TURN_TIME := 0.3
const KEYS: Dictionary[String, Key] = {"w": KEY_W, "a": KEY_A, "s": KEY_S, "d": KEY_D}
const CAMERAS: Dictionary[String, Vector3] = {
	"side": Vector3(0.25, 0.12, 1.15),
	"front": Vector3(1.25, 0.12, 0.35),
	"back": Vector3(-1.2, 0.35, 0.3),
	"close": Vector3(0.55, 0.1, 0.6),
	"far": Vector3(-1.0, 0.5, 1.5),
	"rear": Vector3(-0.8, 0.45, -1.1),
	"high": Vector3(-0.7, 1.1, 0.9),
}

var _args: Dictionary[String, String] = {}
var _main: Node
var _me: Player
var _actor: ReelActor
var _camera: Camera3D
var _follow := Vector3.ZERO
var _events: Array[Array] = []
var _turn_from := 0.0
var _turn_to := 0.0
var _turn_left := 0.0
var _clock := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var given := OS.get_cmdline_user_args()
	for arg in given:
		var cut := arg.find("=")
		if cut > 0:
			_args[arg.left(cut)] = arg.substr(cut + 1)
	var size := _value("size", "960x540").split("x")
	root.mode = Window.MODE_WINDOWED
	root.unfocusable = true
	root.size = Vector2i(size[0].to_int(), size[1].to_int())
	await _host()
	var body_view := given[0] == "body"
	if body_view:
		_make_actor()
	for step in _value("do", "").split(" ", false):
		var cut := step.find(":")
		_events.append([step.left(cut).to_float(), step.substr(cut + 1)])
	var out := _value("out", "reel")
	DirAccess.make_dir_recursive_absolute(out)
	for i in 30:
		_tick(0.0, body_view)
		await process_frame
	var frames := int(_value("secs", "3").to_float() * FPS)
	for frame in frames:
		while not _events.is_empty() and float(_events[0][0]) <= _clock + 0.0001:
			var next := _events.pop_front() as Array
			_do(next[1] as String, body_view)
		_tick(1.0 / FPS, body_view)
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_jpg("%s/%04d.jpg" % [out, frame], 0.92)
		_clock += 1.0 / FPS
	print("saved ", frames, " frames in ", out)
	quit()


func _value(key: String, otherwise: String) -> String:
	return _args.get(key, otherwise)


func _host() -> void:
	GameSession.launched = true
	PlayerShopNet.free_items = true
	_main = (load(MAIN) as PackedScene).instantiate()
	root.add_child(_main)
	current_scene = _main
	var session := _main.get("session") as GameSession
	session.port = FIRST_PORT + OS.get_process_id() % PORTS
	session.host()
	for i in 30:
		await process_frame
	var world := BuildWorld.of(self)
	for x in range(1, 23):
		for z in range(-2, 3):
			world.add_piece(Vector3(x, -1, z), PlacementRules.FLOOR, 1)
	if _value("ground", "flat") == "ramp":
		for x in 4:
			world.remove_piece(Vector3(4 + x, -1 + x, 0))
			world.add_piece(Vector3(4 + x, x, 0), BuildWorld.ramp_type(Vector3.RIGHT), 1)
	_me = _main.get_node("1") as Player
	_me.movement.slide.left = 99
	_me._server_stock_teleports({"cross": 2, "ortho": 2, "zone": 2})
	_me.movement.keys.scripted = true
	# The real mouse stays free, and never turns the filmed view.
	_me.set_process_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var waited := 0
	while waited < 60 or not _me.movement.on_floor():
		await process_frame
		waited += 1
	_me.rotation.y = -PI / 2.0
	_me.camera.rotation.x = deg_to_rad(-6.0)
	_me.held_items.equip(_value("hold", "bat"))
	for i in 60:
		await process_frame
	PauseMenu.of(self).visible = false
	if _value("hud", "") == "":
		for child in _me.hud.get_children():
			if child is CanvasItem and child is not SubViewportContainer:
				(child as CanvasItem).modulate.a = 0.0


# Another player on this machine whose owner is a hidden copy of the movement
# code; what it does reaches the shown body late, like over the network.
func _make_actor() -> void:
	(_me.hud.get_node("SubViewportContainer") as CanvasItem).modulate.a = 0.0
	var shown := (load("res://player.tscn") as PackedScene).instantiate() as Player
	shown.name = "2"
	_main.add_child(shown)
	_actor = ReelActor.new()
	_main.add_child(_actor)
	_actor.start(shown, Vector3(2, -0.6, 0), -PI / 2.0, _value("ping", "60").to_float() / 1000.0)
	_camera = Camera3D.new()
	_camera.fov = _value("fov", "40").to_float()
	_camera.cull_mask = _me.camera.cull_mask
	_main.add_child(_camera)
	_camera.current = true
	_follow = _actor.shown.global_position


func _tick(delta: float, body_view: bool) -> void:
	if _turn_left > 0.0:
		_turn_left = maxf(_turn_left - delta, 0.0)
		var yaw := lerpf(_turn_to, _turn_from, ease(_turn_left / TURN_TIME, -2.0))
		if body_view:
			_actor.ghost.rotation.y = yaw
		else:
			_me.rotation.y = yaw
	if body_view:
		var at := _actor.shown.global_position
		if _value("still", "") == "":
			_follow = Vector3(at.x, lerpf(_follow.y, at.y, 0.2), at.z)
		_camera.position = _follow + CAMERAS[_value("cam", "side")] * _value("far", "1").to_float()
		_camera.look_at(_follow + Vector3(0, -0.08, 0))


func _do(what: String, body_view: bool) -> void:
	var cut := what.find("=")
	var text := what.substr(cut + 1) if cut > 0 else ""
	var word := what.left(cut) if cut > 0 else what
	var keys := _actor.movement.keys if body_view else _me.movement.keys
	if word in ["+hop", "-hop"]:
		_set_held(keys.held_actions, &"ui_accept", word == "+hop")
	elif word == "hop":
		_tap(keys.held_actions, &"ui_accept")
	elif word == "slide":
		_tap(keys.held_keys, SlideMove.KEY)
	elif word.length() == 2 and KEYS.has(word.substr(1)):
		_set_held(keys.held_keys, KEYS[word.substr(1)], word[0] == "+")
	elif word == "turn":
		_turn_from = _actor.ghost.rotation.y if body_view else _me.rotation.y
		_turn_to = _turn_from + deg_to_rad(text.to_float())
		_turn_left = TURN_TIME
	elif body_view:
		_actor.act(word, text)
	else:
		_act(word, text)


func _set_held(held: Dictionary, what: Variant, down: bool) -> void:
	if down:
		held[what] = true
	else:
		held.erase(what)


func _tap(held: Dictionary, what: Variant) -> void:
	held[what] = true
	create_timer(0.05).timeout.connect(func() -> void: held.erase(what))


func _act(word: String, text: String) -> void:
	match word:
		"look":
			create_tween().set_trans(Tween.TRANS_SINE).tween_property(
				_me.camera, "rotation:x", deg_to_rad(text.to_float()), TURN_TIME
			)
		"light", "hold":
			_click("attack", true)
			if word == "light":
				_click("attack", false)
		"release":
			_click("attack", false)
			_key(PlayerInput.THROW_KEY, false)
		"throw":
			_key(PlayerInput.THROW_KEY, true)
		"heavy":
			var press := InputEventMouseButton.new()
			press.button_index = PlayerInput.HEAVY_BUTTON
			press.pressed = true
			_me.player_input.handle(press)
		"floor", "ramp":
			_click(word, true)
			_click(word, false)
		"hit", "hitheavy":
			var from := text.split_floats(",")
			_me.set_stunned(AttackRules.STUN_TIME, word == "hitheavy")
			_me.receive_knockback_rpc(Vector3(-from[0], 0.35, -from[1]).normalized() * MeleeHitArea.KNOCKBACK_STRENGTH)
		"fists":
			_me.has_bat = false
			_me.held_items.set_has_bat(false)
		"refill":
			_me.has_bat = true
			_me.held_items.set_has_bat(true)
		_:
			_me.held_items.equip(word)


func _click(action: StringName, pressed: bool) -> void:
	var event := InputMap.action_get_events(action)[0].duplicate() as InputEventMouseButton
	event.pressed = pressed
	_me.player_input.handle(event)


func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	_me.player_input.handle(event)
