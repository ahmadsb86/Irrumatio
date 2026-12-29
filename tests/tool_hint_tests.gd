class_name ToolHintTests
extends RefCounted

## The held tool's hints (ToolHints): every tool has some, they fade when nothing
## is left, and the buttons they name do what they show. Looks hints up by what they
## show, never by a fixed button. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_every_tool_has_hints",
	"test_bat_throw_hint_needs_a_bat",
	"test_empty_tools_fade",
	"test_hints_follow_the_slot",
	"test_teleport_lines",
	"test_ramp_hint_builds_a_ramp",
	"test_grenades_show_only_the_throw",
]
const MAX_LINE := 60

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


# --- helpers -----------------------------------------------------------------


# Puts `count` of everything in stock, and the bat with it when there is any.
func _stock(count: int) -> void:
	var items := t.player.held_items
	items.set_has_bat(count > 0)
	items.set_smoke_left(count)
	items.set_impulse_left(count)
	var teleports: Dictionary[String, int] = {}
	var owned: Dictionary[String, int] = {}
	for kind in TeleportPiece.KINDS:
		teleports[kind] = count
		owned[kind] = 1  # placed ones too, so its tool can still be taken out
	items.set_teleports(teleports, owned)


func _hints(item: String) -> Array[ToolHints.Hint]:
	t.player.held_items.equip(item)
	return ToolHints.for_items(t.player.held_items)


# The hint that shows `kind`, or null.
func _find(hints: Array[ToolHints.Hint], kind: HintDiagram.Kind) -> ToolHints.Hint:
	for hint in hints:
		if hint.diagram == kind:
			return hint
	return null


# Which button or key an event is, whatever else it carries; "" for neither.
func _button(event: InputEvent) -> String:
	var mouse := event as InputEventMouseButton
	if mouse:
		return "mouse %d" % mouse.button_index
	var key := event as InputEventKey
	if key:
		return "key %d" % (key.keycode if key.keycode != KEY_NONE else key.physical_keycode)
	return ""


# Presses the hint's button, as the player's _input gets it.
func _press(hint: ToolHints.Hint) -> void:
	var event := hint.press.duplicate() as InputEvent
	event.set(&"pressed", true)
	t.player.player_input.handle(event)


# --- tests -------------------------------------------------------------------


func test_every_tool_has_hints() -> bool:
	for count: int in [0, 1]:
		_stock(count)
		for item in HeldItems.ORDER:
			if not t.player.held_items.has(item):
				continue  # it can't be taken out
			var name := "%s with %d" % [item, count]
			var hints := _hints(item)
			t.check(not hints.is_empty(), "%s has hints" % name)
			var seen: Array[String] = []
			for hint in hints:
				var button := _button(hint.press)
				t.check(not button.is_empty(), "%s: every hint has a button" % name)
				t.check(not seen.has(button), "%s: and one of its own" % name)
				seen.append(button)
	return true


func test_bat_throw_hint_needs_a_bat() -> bool:
	_stock(0)
	t.check(_find(_hints(HeldItems.BAT), HintDiagram.Kind.BAT_THROW) == null, "fists can't be thrown")
	_stock(1)
	var throw := _find(_hints(HeldItems.BAT), HintDiagram.Kind.BAT_THROW)
	t.check(throw != null, "a bat can")
	if throw:
		t.check(throw.hold, "by holding the button")
	return true


func test_empty_tools_fade() -> bool:
	for count: int in [0, 1]:
		_stock(count)
		for kind in TeleportPiece.KINDS:
			var hints := _hints(kind)
			var place := _find(hints, HintDiagram.Kind.PLACE)
			t.check(place != null, "%s with %d shows its use" % [kind, count])
			if place:
				t.check_eq(place.ready, count > 0, "%s can be placed with %d" % [kind, count])
			var lift := _find(hints, HintDiagram.Kind.LIFT)
			t.check(lift != null and lift.ready, "a placed %s can always be picked up" % kind)
	return true


func test_teleport_lines() -> bool:
	_stock(1)
	var seen: Array[String] = []
	for item in HeldItems.ORDER:
		t.player.held_items.equip(item)
		var line := ToolHints.line_for(t.player.held_items)
		t.check_eq(not line.is_empty(), HeldItems.is_teleport(item), "only teleports have a line (%s)" % item)
		t.check(line.length() <= MAX_LINE, "and it is short (%s)" % item)
		if not line.is_empty():
			t.check(not seen.has(line), "each kind has its own (%s)" % item)
			seen.append(line)
	return true


func test_hints_follow_the_slot() -> bool:
	_stock(1)
	var bar := Rect2(100, 600, 500, 58)
	var panel := ToolHintPanel.new()
	t.root.add_child(panel)
	for slot_x: float in [100.0, 300.0, 542.0]:
		var slot := Rect2(slot_x, 595, 58, 58)
		panel.update(t.player.held_items, slot, bar)
		t.check(panel.visible, "shown over a slot")
		var box := panel._box()
		t.check(box.end.y <= slot.position.y, "above it")
	panel.update(t.player.held_items, Rect2(), bar)
	t.check(not panel.visible, "hidden without a slot (bare fists, the shop)")
	panel.free()
	return true


func test_ramp_hint_builds_a_ramp() -> bool:
	t.player.rotation.y = 0.0
	t.player.camera.rotation.x = -0.5  # at the floor ahead
	var hint := _find(_hints(HeldItems.BUILD), HintDiagram.Kind.RAMP)
	await t.physics_frame
	await t.physics_frame
	t.player.build_ray.force_raycast_update()
	var cell := Vector3(0, 0, -1)
	t.check(not t.player.building_registry.has(cell), "nothing on the floor ahead yet")
	t.check(hint != null, "the build tool shows its ramp")
	if hint:
		_press(hint)
	var built: String = t.player.building_registry.get(cell, "")
	t.check_eq(built, BuildWorld.ramp_type(Vector3.FORWARD), "the button shown builds a ramp there")
	return true


func test_grenades_show_only_the_throw() -> bool:
	t.player._server_equip()
	for item: String in [HeldItems.SMOKE, HeldItems.IMPULSE]:
		var hints := _hints(item)
		t.check_eq(hints.size(), 1, "%s shows one button" % item)
		t.check_eq(hints[0].diagram, HintDiagram.Kind.THROW, "%s: a plain throw" % item)
		_press(hints[0])
		t.check(t.player.player_input.is_charging(), "%s: that button throws it" % item)
		t.player.player_input.cancel_charge()
	return true
