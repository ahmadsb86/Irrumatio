class_name ToolSwitchTests
extends RefCounted

## Switching items (the rules at the top of player/held_items.gd), through real
## key and mouse events. Run by tests/test_runner.gd. The test player "1" is
## also the server; most tests stand it on (0, -1, 0) of _path, facing -Z.

const TESTS: Array[String] = [
	"test_every_item_has_its_key",
	"test_nothing_empty_comes_out",
	"test_wheel_follows_the_slots",
	"test_getting_items_leaves_the_hand_alone",
	"test_several_teleport_kinds",
	"test_running_out_goes_back",
	"test_going_back_skips_what_is_used_up",
	"test_picking_up_brings_that_kind_to_hand",
	"test_placed_kind_still_comes_out",
	"test_held_button_lays_no_floor_after_a_teleport",
	"test_losing_everything_ends_on_the_bat_slot",
	"test_floor_and_ramp_without_side_buttons",
	"test_holding_right_click_goes_on_with_ramps",
	"test_side_buttons_take_out_and_build",
	"test_bar_shows_only_what_you_have",
]
const Y := -1.0
## Far enough from the spawns for teleports to be placed.
const HERE := Vector3(0, Y, 20)
const NORTH := HERE + Vector3(0, 0, -1)
const WEST := HERE + Vector3(-1, 0, 0)
const YAW_NORTH := 0.0
const YAW_WEST := PI / 2
const YAW_SOUTH := PI
## At the middle of the next floor from the middle of this one (radians).
const PITCH := -0.5
const FLOOR_BUTTON := MOUSE_BUTTON_XBUTTON1
const RAMP_BUTTON := MOUSE_BUTTON_MIDDLE

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


# --- helpers -----------------------------------------------------------------


func _items() -> HeldItems:
	return t.player.held_items


func _expect(item: String, label: String) -> void:
	t.check_eq(_items().equipped, item, label)


## The whole way a real event goes: the Input state first, then Player._input.
func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		_send(event)


func _button(button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	_send(event)


func _click(button: MouseButton) -> void:
	_button(button, true)
	_button(button, false)


func _look(yaw: float) -> void:
	await t._look(PITCH, yaw)


## Only these floors, all the test player's own, and no teleports; it stands on HERE.
func _path(cells: Array[Vector3]) -> void:
	var floors: Dictionary = {}
	var builders: Dictionary = {}
	for cell in cells:
		floors[cell] = PlacementRules.FLOOR
		builders[cell] = 1
	BuildWorld.of(t).apply_snapshot(floors, builders)
	BuildWorld.of(t).owners = builders  # add_piece keeps no builder for the arena's own cells
	t.player.set_teleports([])
	t.player._server_clear_teleport_stock()
	t.player.velocity = Vector3.ZERO
	t.player.global_position = HERE + Vector3(0, GridBody.FEET_BELOW_ORIGIN, 0)
	await _look(YAW_NORTH)


func _stock(kinds: Dictionary) -> void:
	t.player._server_stock_teleports(kinds)


## A bat and this many grenades, as at a respawn.
func _loadout(smokes: int, impulses: int) -> void:
	t.player._apply_loadout(true, smokes, impulses)


func _placed(cell: Vector3) -> String:
	var pieces := TeleportWorld.of(t).pieces
	return pieces[cell].kind if pieces.has(cell) else ""


# --- tests -------------------------------------------------------------------


func test_every_item_has_its_key() -> bool:
	_loadout(1, 1)
	_stock({TeleportPiece.CROSS: 1, TeleportPiece.ORTHO: 1, TeleportPiece.ZONE: 1})
	var keys: Array[Array] = [
		[KEY_2, HeldItems.BUILD],
		[KEY_X, HeldItems.CROSS],
		[KEY_V, HeldItems.ORTHO],
		[KEY_Z, HeldItems.ZONE],
		[KEY_Q, HeldItems.IMPULSE],
		[KEY_E, HeldItems.SMOKE],
		[KEY_1, HeldItems.BAT],
	]
	t.check_eq(keys.size(), HeldItems.ORDER.size(), "one key for each slot")
	for pair in keys:
		_key(pair[0] as Key)
		_expect(pair[1] as String, "%s takes it out" % OS.get_keycode_string(pair[0] as Key))
		_key(pair[0] as Key)
		_expect(pair[1] as String, "and again changes nothing")
	return true


func test_nothing_empty_comes_out() -> bool:
	_loadout(0, 0)
	_key(KEY_2)
	for code: Key in [KEY_X, KEY_V, KEY_Z, KEY_Q, KEY_E]:
		_key(code)
		_expect(HeldItems.BUILD, "%s does nothing with none of it" % OS.get_keycode_string(code))
	_items().set_has_bat(false)
	_key(KEY_1)
	_expect(HeldItems.BAT, "the bat slot always comes out: fists")
	return true


func test_wheel_follows_the_slots() -> bool:
	_loadout(1, 1)
	_stock({TeleportPiece.CROSS: 1, TeleportPiece.ORTHO: 1, TeleportPiece.ZONE: 1})
	var all: Array[String] = ["bat", "build", "cross", "ortho", "zone", "impulse", "smoke"]
	_check_wheel(all, "with everything")
	t.player._server_clear_teleport_stock()
	_stock({TeleportPiece.ORTHO: 1})
	_loadout(1, 0)
	_check_wheel(["bat", "build", "ortho", "smoke"], "past what there is none of")
	t.player._server_clear_teleport_stock()
	_loadout(0, 0)
	_check_wheel(["bat", "build"], "with nothing bought")
	return true


# Once round from the bat slot each way.
func _check_wheel(slots: Array[String], label: String) -> void:
	_key(KEY_1)
	for i in slots.size():
		_click(MOUSE_BUTTON_WHEEL_DOWN)
		_expect(slots[(i + 1) % slots.size()], "wheel down %s, step %d" % [label, i + 1])
	for i in slots.size():
		_click(MOUSE_BUTTON_WHEEL_UP)
		_expect(slots[slots.size() - 1 - i], "wheel up %s, step %d" % [label, i + 1])


func test_getting_items_leaves_the_hand_alone() -> bool:
	_loadout(0, 0)
	_key(KEY_2)
	_loadout(2, 2)
	_stock({TeleportPiece.CROSS: 1})
	_expect(HeldItems.BUILD, "new items don't push themselves into the hand")
	_key(KEY_X)
	_stock({TeleportPiece.ZONE: 1})
	_expect(HeldItems.CROSS, "nor does another teleport kind")
	return true


func test_several_teleport_kinds() -> bool:
	await _path([HERE, NORTH, WEST])
	_stock({TeleportPiece.CROSS: 2, TeleportPiece.ORTHO: 1, TeleportPiece.ZONE: 1})
	var items := _items()
	var counts := [items.count(HeldItems.CROSS), items.count(HeldItems.ORTHO), items.count(HeldItems.ZONE)]
	t.check_eq(counts, [2, 1, 1], "each kind has its own count")
	_key(KEY_X)
	_click(MOUSE_BUTTON_LEFT)
	t.check_eq(_placed(NORTH), TeleportPiece.CROSS, "the kind in hand is placed")
	t.check_eq(items.count(HeldItems.CROSS), 1, "one fewer of it")
	_expect(HeldItems.CROSS, "it stays in hand while there is one left")
	_click(MOUSE_BUTTON_LEFT)
	t.check_eq(items.count(HeldItems.CROSS), 1, "a taken floor takes no second one")
	_key(KEY_Z)
	await _look(YAW_WEST)
	_click(MOUSE_BUTTON_LEFT)
	t.check_eq(_placed(WEST), TeleportPiece.ZONE, "then another kind")
	counts = [items.count(HeldItems.CROSS), items.count(HeldItems.ORTHO), items.count(HeldItems.ZONE)]
	t.check_eq(counts, [1, 1, 0], "only what was placed is used")
	_expect(HeldItems.CROSS, "the last one of a kind goes back to the kind before")
	return true


func test_running_out_goes_back() -> bool:
	_loadout(1, 1)
	_key(KEY_2)
	_key(KEY_E)
	_key(KEY_Q)
	_click(MOUSE_BUTTON_LEFT)
	t.check_eq(t.player.impulse_left, 0, "the last impulse is thrown")
	_expect(HeldItems.SMOKE, "back to the smoke held before it")
	_click(MOUSE_BUTTON_LEFT)
	t.check_eq(t.player.smoke_left, 0, "then the last smoke")
	_expect(HeldItems.BUILD, "back to the build tool held before that")
	_loadout(2, 0)
	_key(KEY_E)
	_click(MOUSE_BUTTON_LEFT)
	_expect(HeldItems.SMOKE, "with one left it stays in hand")
	return true


func test_going_back_skips_what_is_used_up() -> bool:
	await _path([HERE, NORTH, WEST])
	_loadout(1, 0)
	_stock({TeleportPiece.CROSS: 1, TeleportPiece.ORTHO: 1})
	_key(KEY_2)
	_key(KEY_E)
	_key(KEY_X)
	t.player._set_smoke_left(0)
	_expect(HeldItems.CROSS, "something else running out changes nothing")
	_click(MOUSE_BUTTON_LEFT)
	_expect(HeldItems.BUILD, "past the used up smoke to the build tool")
	_key(KEY_X)
	_key(KEY_V)
	await _look(YAW_WEST)
	_click(MOUSE_BUTTON_LEFT)
	t.check_eq(_placed(WEST), TeleportPiece.ORTHO, "the last ortho is placed")
	_expect(HeldItems.BUILD, "past the cross, which is all placed")
	return true


func test_picking_up_brings_that_kind_to_hand() -> bool:
	await _path([HERE, NORTH])
	_stock({TeleportPiece.CROSS: 1, TeleportPiece.ORTHO: 1})
	_key(KEY_X)
	_click(MOUSE_BUTTON_LEFT)
	_key(KEY_V)
	_click(MOUSE_BUTTON_RIGHT)
	t.check_eq(_placed(NORTH), "", "right click picks up another kind than the one in hand")
	_expect(HeldItems.CROSS, "and it comes to hand")
	t.check_eq(_items().count(HeldItems.CROSS), 1, "ready to place")
	_click(MOUSE_BUTTON_LEFT)
	t.check_eq(_placed(NORTH), TeleportPiece.CROSS, "so a click puts it down again")
	_expect(HeldItems.ORTHO, "and the hand goes back to the ortho")
	return true


func test_placed_kind_still_comes_out() -> bool:
	await _path([HERE, NORTH, WEST])
	_loadout(0, 0)
	_stock({TeleportPiece.ZONE: 1})
	_key(KEY_Z)
	_click(MOUSE_BUTTON_LEFT)
	_expect(HeldItems.BAT, "none left to place: back to the bat")
	_key(KEY_Z)
	_expect(HeldItems.ZONE, "all placed, its key still takes it out")
	_key(KEY_1)
	_click(MOUSE_BUTTON_WHEEL_UP)
	_expect(HeldItems.ZONE, "and the wheel still stops at it")
	await _look(YAW_WEST)
	_click(MOUSE_BUTTON_LEFT)
	t.check_eq(_placed(WEST), "", "there is none to place")
	await _look(YAW_NORTH)
	_click(MOUSE_BUTTON_RIGHT)
	t.check_eq(_placed(NORTH), "", "but it picks up the placed one")
	_expect(HeldItems.ZONE, "which stays in hand")
	t.check_eq(_items().count(HeldItems.ZONE), 1, "to place again")
	return true


func test_held_button_lays_no_floor_after_a_teleport() -> bool:
	await _path([HERE, NORTH])
	_stock({TeleportPiece.CROSS: 1})
	_key(KEY_2)
	_key(KEY_X)
	_button(MOUSE_BUTTON_LEFT, true)
	t.check_eq(_placed(NORTH), TeleportPiece.CROSS, "the last teleport is placed")
	_expect(HeldItems.BUILD, "the build tool is back in hand")
	var before := t._count_buildables()
	for yaw: float in [YAW_WEST, YAW_SOUTH]:
		await _look(yaw)
		await t._physics_frames(5)
	t.check_eq(t._count_buildables(), before, "the button still held lays no floors")
	_button(MOUSE_BUTTON_LEFT, false)
	_button(MOUSE_BUTTON_LEFT, true)
	await _look(YAW_WEST)
	await t._physics_frames(5)
	_button(MOUSE_BUTTON_LEFT, false)
	t.check_eq(t._count_buildables(), before + 2, "pressed anew, it builds and drags on")
	return true


func test_losing_everything_ends_on_the_bat_slot() -> bool:
	await _path([HERE, NORTH])
	_loadout(1, 1)
	_stock({TeleportPiece.CROSS: 2, TeleportPiece.ZONE: 1})
	for code: Key in [KEY_E, KEY_Q, KEY_Z, KEY_X]:
		_key(code)
	_click(MOUSE_BUTTON_LEFT)
	t.check_eq(_placed(NORTH), TeleportPiece.CROSS, "one on the board, one in hand")
	PlayerShopNet.free_items = false
	t.player._server_start_match()
	t.check(not _items().has(HeldItems.CROSS) and not _items().has(HeldItems.ZONE), "a new match takes the teleports")
	t.check(not HeldItems.is_teleport(_items().equipped), "out of the hand too")
	t.player._server_equip()
	_expect(HeldItems.BAT, "with the grenades gone as well, the bat slot")
	t.check(_items().has_bat, "which always has the bat")
	return true


func test_floor_and_ramp_without_side_buttons() -> bool:
	await _path([HERE, NORTH])
	var world := BuildWorld.of(t)
	_key(KEY_2)
	_click(MOUSE_BUTTON_RIGHT)
	t.check(world.has_piece(NORTH + Vector3.UP), "right click builds a ramp")
	await _look(YAW_WEST)
	_click(MOUSE_BUTTON_LEFT)
	t.check_eq(world.registry.get(WEST), PlacementRules.FLOOR, "left click a floor")
	_expect(HeldItems.BUILD, "with the same tool")
	return true


func test_holding_right_click_goes_on_with_ramps() -> bool:
	await _path([HERE, NORTH, WEST])
	var world := BuildWorld.of(t)
	_key(KEY_2)
	_button(MOUSE_BUTTON_RIGHT, true)
	await _look(YAW_WEST)
	await t._physics_frames(5)
	_button(MOUSE_BUTTON_RIGHT, false)
	t.check(String(world.registry.get(WEST + Vector3.UP, "")).begins_with(PlacementRules.RAMP), "a second ramp")
	var before := t._count_buildables()
	await _look(YAW_SOUTH)
	await t._physics_frames(5)
	t.check_eq(t._count_buildables(), before, "and none once it is let go")
	return true


func test_side_buttons_take_out_and_build() -> bool:
	await _path([HERE, NORTH])
	var world := BuildWorld.of(t)
	_key(KEY_1)
	_click(RAMP_BUTTON)
	_expect(HeldItems.BUILD, "the ramp button takes the build tool out")
	t.check(world.has_piece(NORTH + Vector3.UP), "and builds a ramp in the same press")
	_key(KEY_1)
	await _look(YAW_WEST)
	_click(FLOOR_BUTTON)
	_expect(HeldItems.BUILD, "so does the floor button")
	t.check(world.has_piece(WEST), "with a floor")
	return true


func test_bar_shows_only_what_you_have() -> bool:
	var bar := t.player.player_hud.hotbar
	_loadout(0, 0)
	_items().set_has_bat(false)
	bar.update(_items())
	t.check_eq(_shown(bar), ["build"], "nothing bought: only the build tool")
	_loadout(1, 0)
	_stock({TeleportPiece.ZONE: 1})
	bar.update(_items())
	t.check_eq(_shown(bar), ["bat", "build", "zone", "smoke"], "what was bought joins it")
	return true


func _shown(bar: Hotbar) -> Array[String]:
	var out: Array[String] = []
	for i in HeldItems.ORDER.size():
		if bar._slots[i].visible:
			out.append(HeldItems.ORDER[i])
	return out
