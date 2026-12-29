extends SceneTree

## Dev only: films game-feel moments through the player's eyes in a real hosted game, at an
## exact number of frames a second whatever the machine does, and writes down numbers for
## every frame (FeelLog). Based on animation/studio/reel.gd. Use feel_reel.sh:
##   sh feel/studio/feel_reel.sh NAME key=value ...
## do=     the script: "0.5:light 1.0:heavy 2.0:+w 3.0:-w 3.0:hop" (seconds:what)
##         +w -w +a +s +d  hop  +hop -hop  slide
##         turn=deg (by that much, + is left)  look=deg (to there, + is up)  both over 0.3 s
##         light heavy  throw (holds F) release  hold (holds the attack button)
##         bat build cross ortho zone impulse smoke  floor ramp
##         foe=METRES     the opponent stands there, straight ahead
##         ko             the opponent's health is low: the next hit knocks it out
##         hurt=X,Z hurtheavy=X,Z   the opponent hits you from X metres right, Z ahead
##         blast=X,Z      an impulse grenade goes off on the ground there
##         flag capture   take the enemy flag; be on your home floor (with it: a capture)
##         fall=LEVELS    dropped from that many levels up
## secs=3  fps=60  foe=METRES (from the start)  start=3 (cell)  hold=bat
## ground=flat|ramp|edge  levels=2 (edge: height of the drop)
## hud=0 hides the HUD   film=0 numbers only   ticks=1 physics ticks too
## eye=1 draws from the player's true eye even when there is a FeelCamera

const FIRST_PORT := 20000
const PORTS := 20000
const TURN_TIME := 0.3
const TAP_TIME := 0.05
## Seconds before filming starts, for the view to come to rest.
const SETTLE_TIME := 2.0
const JPG_QUALITY := 0.92
const USEC := 1000000.0
const KEYS: Dictionary[String, Key] = {"w": KEY_W, "a": KEY_A, "s": KEY_S, "d": KEY_D}

var _args: Dictionary[String, String] = {}
var _stage := FeelStage.new()
var _me: Player
var _events: Array[Array] = []
var _turn_from := 0.0
var _turn_to := 0.0
var _turn_left := 0.0
var _look_from := 0.0
var _look_to := 0.0
var _look_left := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		var cut := arg.find("=")
		if cut > 0:
			_args[arg.left(cut)] = arg.substr(cut + 1)
	var size := _value("size", "960x540").split("x")
	root.mode = Window.MODE_WINDOWED
	root.unfocusable = true
	root.size = Vector2i(size[0].to_int(), size[1].to_int())
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if not await _stage.host(self, FIRST_PORT + OS.get_process_id() % PORTS):
		printerr("could not host")
		quit(1)
		return
	_me = _stage.me
	await _stage.build(_value("ground", "flat"), _value("levels", "2").to_int(), _value("start", "3").to_float())
	_me.held_items.equip(_value("hold", HeldItems.BAT))
	if _value("foe", "") != "":
		_stage.place_foe(0.0, _value("foe", "1").to_float())
	if _value("hud", "1") == "0":
		_hide_hud()
	if _value("eye", "0") == "1":
		_me.camera.current = true
	for step in _value("do", "").split(" ", false):
		var cut := step.find(":")
		_events.append([step.left(cut).to_float(), step.substr(cut + 1)])
	_events.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var fps := _value("fps", "60").to_int()
	for i in int(SETTLE_TIME * fps):
		await process_frame
	await _film(_value("out", "build/feel/reel"), fps)
	quit()


func _film(out: String, fps: int) -> void:
	var filming := _value("film", "1") == "1"
	DirAccess.make_dir_recursive_absolute(out + "/frames")
	var ticks := FeelTicks.new(_stage, out if _value("ticks", "0") == "1" else "")
	_stage.main.add_child(ticks)
	var numbers := FeelLog.new(_me, ticks, out)
	var frames := int(_value("secs", "3").to_float() * fps)
	var began := Time.get_ticks_usec()
	for frame in frames:
		var clock := float(frame) / fps
		var words := PackedStringArray()
		while not _events.is_empty() and float(_events[0][0]) <= clock + 0.0001:
			var word := (_events.pop_front() as Array)[1] as String
			words.append(word)
			_do(word)
		_turn(1.0 / fps)
		await process_frame
		await RenderingServer.frame_post_draw
		numbers.write_row(clock, words)
		if filming:
			root.get_texture().get_image().save_jpg("%s/frames/%04d.jpg" % [out, frame], JPG_QUALITY)
		# Never faster than real time: some of the game's rules read the wall clock.
		var ahead := clock * USEC - float(Time.get_ticks_usec() - began)
		if ahead > 0.0:
			OS.delay_usec(int(ahead))
	numbers.close()
	ticks.close()
	print("saved ", frames, " frames at ", fps, " fps in ", out)


func _value(key: String, otherwise: String) -> String:
	return _args.get(key, otherwise)


func _hide_hud() -> void:
	for child in _me.hud.get_children():
		if child is CanvasItem and child is not SubViewportContainer:
			(child as CanvasItem).modulate.a = 0.0


# Before the frame, like the mouse: a tween would turn the eye after the camera has followed it.
func _turn(delta: float) -> void:
	if _turn_left > 0.0:
		_turn_left = maxf(_turn_left - delta, 0.0)
		_me.rotation.y = lerpf(_turn_to, _turn_from, ease(_turn_left / TURN_TIME, -2.0))
	if _look_left > 0.0:
		_look_left = maxf(_look_left - delta, 0.0)
		_me.camera.rotation.x = lerpf(_look_to, _look_from, ease(_look_left / TURN_TIME, -2.0))


func _do(what: String) -> void:
	var cut := what.find("=")
	var word := what.left(cut) if cut > 0 else what
	var text := what.substr(cut + 1) if cut > 0 else ""
	if not (_do_keys(word, text) or _do_stage(word, text) or _do_buttons(word)):
		if HeldItems.KEYS.has(word):
			_me.held_items.equip(word)
		else:
			printerr("unknown word in do=: ", what)


# Moving and looking. True when `word` was one of these.
func _do_keys(word: String, text: String) -> bool:
	var keys := _me.movement.keys
	if word in ["+hop", "-hop"]:
		_set_hop(word == "+hop")
	elif word == "hop":
		_set_hop(true)
		create_timer(TAP_TIME).timeout.connect(_set_hop.bind(false))
	elif word == "slide":
		keys.held_keys[SlideMove.KEY] = true
		create_timer(TAP_TIME).timeout.connect(func() -> void: keys.held_keys.erase(SlideMove.KEY))
	elif word.length() == 2 and word[0] in "+-" and KEYS.has(word[1]):
		if word[0] == "+":
			keys.held_keys[KEYS[word[1]]] = true
		else:
			keys.held_keys.erase(KEYS[word[1]])
	elif word == "turn":
		_turn_from = _me.rotation.y
		_turn_to = _turn_from + deg_to_rad(text.to_float())
		_turn_left = TURN_TIME
	elif word == "look":
		_look_from = _me.camera.rotation.x
		_look_to = deg_to_rad(text.to_float())
		_look_left = TURN_TIME
	else:
		return false
	return true


# The jump reads the action, the bunny-hop chain the key itself.
func _set_hop(down: bool) -> void:
	var keys := _me.movement.keys
	if down:
		keys.held_actions[&"ui_accept"] = true
		keys.held_keys[KEY_SPACE] = true
	else:
		keys.held_actions.erase(&"ui_accept")
		keys.held_keys.erase(KEY_SPACE)


# What the opponent, the server or the arena does. True when `word` was one of these.
func _do_stage(word: String, text: String) -> bool:
	var numbers := text.split_floats(",")
	var x := numbers[0] if not numbers.is_empty() else 0.0
	var z := numbers[1] if numbers.size() > 1 else 0.0
	match word:
		"foe":
			_stage.place_foe(0.0, x)
		"ko":
			_stage.weaken_foe()
		"hurt", "hurtheavy":
			_stage.hurt(x, z, word == "hurtheavy")
		"blast":
			_stage.blast(x, z)
		"flag":
			_stage.take_flag()
		"capture":
			_stage.go_home()
		"fall":
			_stage.drop(x)
		_:
			return false
	return true


# Mouse buttons and the throw key, through PlayerInput. True when `word` was one of these.
func _do_buttons(word: String) -> bool:
	match word:
		"light", "hold":
			_click("attack", true)
			if word == "light":
				_click("attack", false)
		"release":
			_click("attack", false)
			_throw_key(false)
		"throw":
			_throw_key(true)
		"heavy":
			var press := InputEventMouseButton.new()
			press.button_index = PlayerInput.HEAVY_BUTTON
			press.pressed = true
			_me.player_input.handle(press)
		"floor", "ramp":
			_click(word, true)
			_click(word, false)
		_:
			return false
	return true


func _click(action: StringName, pressed: bool) -> void:
	var event := InputMap.action_get_events(action)[0].duplicate() as InputEventMouseButton
	event.pressed = pressed
	_me.player_input.handle(event)


func _throw_key(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = PlayerInput.THROW_KEY
	event.pressed = pressed
	_me.player_input.handle(event)
