class_name KeybindTests
extends RefCounted

## Keys the player set themselves (Keybinds): they work at once, nothing is left without one,
## they are saved, the HUD shows them, and scripted players never notice. Run by
## tests/test_runner.gd, which never loads this PC's own keys.

const TESTS: Array[String] = [
	"test_every_item_key_can_be_set",
	"test_a_set_key_replaces_the_default",
	"test_a_taken_key_is_swapped",
	"test_keys_and_buttons_mix",
	"test_held_keys_follow",
	"test_keys_are_saved",
	"test_the_hud_shows_set_keys",
	"test_replays_keep_the_defaults",
	"test_the_tab_takes_the_next_press",
]
const FILE := "user://keybinds_test.cfg"
const LEFT := -MOUSE_BUTTON_LEFT

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


# --- helpers -----------------------------------------------------------------


func _event(code: int, pressed := true) -> InputEvent:
	var event := Keybinds.event_for(code)
	event.set(&"pressed", pressed)
	return event


# The whole way a real event goes: the Input state first, then Player._input.
func _send(code: int, pressed: bool) -> void:
	Input.parse_input_event(_event(code, pressed))
	Input.flush_buffered_events()


func _tap(code: int) -> void:
	_send(code, true)
	_send(code, false)


# What a press of `code` comes out as; NONE when it does nothing.
func _means(code: int) -> int:
	var event := Keybinds.translate(_event(code))
	return Keybinds.code_of(event) if event else Keybinds.NONE


func _done() -> bool:
	Keybinds.reset()
	return true


# --- tests -------------------------------------------------------------------


func test_every_item_key_can_be_set() -> bool:
	for item in HeldItems.KEYS:
		t.check(Keybinds.ACTIONS.has(HeldItems.KEYS[item]), "%s is in the menu" % item)
	var others: Array[int] = [PlayerInput.THROW_KEY, PlayerInput.SHOP_KEY, PlayerInput.TELEPORT_KEY]
	for code: int in others + [SlideMove.KEY, DebugHud.TOGGLE_KEY]:
		t.check(Keybinds.ACTIONS.has(code), "%s is in the menu" % Keybinds.name_of(code))
	for action in Keybinds.INPUT_ACTIONS:
		var press := _event(Keybinds.INPUT_ACTIONS[action])
		t.check(press.is_action_pressed(action), "%s is on its own default key" % action)
	return true


func test_a_set_key_replaces_the_default() -> bool:
	var items := t.player.held_items
	items.equip(HeldItems.BAT)
	Keybinds.rebind(KEY_2, KEY_T)
	_tap(KEY_2)
	t.check_eq(items.equipped, HeldItems.BAT, "the old key does nothing now")
	_tap(KEY_T)
	t.check_eq(items.equipped, HeldItems.BUILD, "the new one takes the tool out")
	t.check_eq(_means(KEY_ESCAPE), KEY_ESCAPE, "Escape still opens the menu")
	t.check(not Keybinds.rebind(KEY_2, KEY_ESCAPE), "and can't be taken")
	Keybinds.rebind(KEY_2, KEY_2)
	t.check(Keybinds.is_default(), "set back by hand")
	return _done()


func test_a_taken_key_is_swapped() -> bool:
	Keybinds.rebind(KEY_X, KEY_Q)
	t.check_eq(_means(KEY_Q), KEY_X, "the key does what it was set to")
	t.check_eq(_means(KEY_X), KEY_Q, "and what had it got the old one")
	Keybinds.rebind(KEY_Z, KEY_Q)
	var used: Array[int] = []
	for action in Keybinds.ACTIONS:
		var code := Keybinds.bound(action)
		t.check(code not in used, "%s has a key of its own" % Keybinds.ACTIONS[action])
		t.check_eq(_means(code), action, "which does just that")
		used.append(code)
	return _done()


func test_keys_and_buttons_mix() -> bool:
	Keybinds.rebind(LEFT, KEY_G)
	Keybinds.rebind(KEY_F, LEFT)
	t.check(Keybinds.translate(_event(KEY_G)).is_action_pressed("attack"), "a key attacks")
	t.check(Keybinds.translate(_event(KEY_G, false)).is_action_released("attack"), "and lets go")
	var echo := _event(KEY_G)
	echo.set(&"echo", true)
	t.check(Keybinds.translate(echo) == null, "holding it is one click, not many")
	t.check_eq(_means(LEFT), KEY_F, "a button throws")
	return _done()


func test_held_keys_follow() -> bool:
	var keys := PlayerKeys.new()
	Keybinds.rebind(KEY_W, KEY_UP)
	Keybinds.rebind(-MOUSE_BUTTON_XBUTTON1, KEY_G)
	Keybinds.rebind(KEY_SPACE, -MOUSE_BUTTON_WHEEL_DOWN)
	_send(KEY_W, true)
	t.check(not keys.key(KEY_W), "the old key doesn't walk")
	_send(KEY_W, false)
	_send(KEY_UP, true)
	_send(KEY_G, true)
	t.check(keys.key(KEY_W), "the new one does")
	t.check(keys.action("floor"), "a held key goes on building")
	_send(KEY_UP, false)
	_send(KEY_G, false)
	t.check(not keys.key(KEY_W) and not keys.action("floor"), "until it is let go")
	_tap(-MOUSE_BUTTON_WHEEL_DOWN)
	t.check(keys.key(KEY_SPACE), "the wheel jumps")
	t.check(keys.action("ui_accept"), "both ways the game asks")
	for i in 3:
		await t.physics_frame
	t.check(not keys.key(KEY_SPACE), "once")
	return _done()


func test_keys_are_saved() -> bool:
	Keybinds.rebind(KEY_X, KEY_BRACKETLEFT)
	Keybinds.rebind(LEFT, -MOUSE_BUTTON_XBUTTON2)
	Keybinds.save(FILE)
	Keybinds.reset()
	Keybinds.load_all(FILE)
	t.check_eq(Keybinds.bound(KEY_X), KEY_BRACKETLEFT, "a key comes back")
	t.check_eq(Keybinds.bound(LEFT), -MOUSE_BUTTON_XBUTTON2, "and a button")
	var file := ConfigFile.new()
	file.set_value(Keybinds.SECTION, "cross", KEY_Q)
	file.set_value(Keybinds.SECTION, "impulse", KEY_Q)
	file.save(FILE)
	Keybinds.load_all(FILE)
	t.check(Keybinds.is_default(), "two things on one key: the defaults")
	file = ConfigFile.new()
	file.set_value(Keybinds.SECTION, "slide", PlayerInput.CAPTURE_KEY)  # from before there was a capture key
	file.save(FILE)
	Keybinds.load_all(FILE)
	t.check_eq(Keybinds.bound(KEY_CTRL), PlayerInput.CAPTURE_KEY, "a key set before a new action came stays")
	t.check_eq(Keybinds.bound(PlayerInput.CAPTURE_KEY), KEY_CTRL, "and the new one gets the freed key")
	Keybinds.load_all("user://no_such_file.cfg")
	t.check(Keybinds.is_default(), "no file: the defaults")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	return _done()


func test_the_hud_shows_set_keys() -> bool:
	Keybinds.rebind(KEY_1, KEY_BRACKETLEFT)
	Keybinds.rebind(KEY_F, KEY_G)
	var items := t.player.held_items
	items.set_has_bat(true)
	items.equip(HeldItems.BAT)
	var bar := t.player.player_hud.hotbar
	bar.update(items)
	t.check_eq(bar._numbers[0].text, "[", "the hotbar")
	var codes := ToolHints.for_items(items).map(func(hint: ToolHints.Hint) -> int: return Keybinds.code_of(hint.press))
	t.check(KEY_G in codes and KEY_F not in codes, "and the tool hints")
	Keybinds.reset()
	bar.update(items)
	t.check_eq(bar._numbers[0].text, "1", "at once, both ways")
	return true


func test_replays_keep_the_defaults() -> bool:
	Keybinds.rebind(KEY_W, KEY_UP)
	Keybinds.rebind(KEY_2, KEY_T)
	var keys := PlayerKeys.new()
	keys.scripted = true
	keys.held_keys[KEY_W] = true
	t.check(keys.key(KEY_W), "a scripted player walks with the default key")
	t.player.held_items.equip(HeldItems.BAT)
	t.player.player_input.handle(_event(KEY_2))
	t.check_eq(t.player.held_items.equipped, HeldItems.BUILD, "and switches with it")
	return _done()


func test_the_tab_takes_the_next_press() -> bool:
	var tab := KeybindsTab.new(1.0)
	t.root.add_child(tab)
	var button := tab._buttons[KEY_X]
	button.pressed.emit()
	t.check(Keybinds.capturing and Keybinds.translate(_event(KEY_W)) == null, "the game hears nothing meanwhile")
	tab._input(_event(KEY_ESCAPE))
	t.check(not Keybinds.capturing and Keybinds.is_default(), "Escape leaves it as it was")
	t.check_eq(button.text, "X", "and shows it again")
	button.pressed.emit()
	tab.hide()
	t.check(not Keybinds.capturing, "so does leaving the tab")
	tab.free()
	return _done()
