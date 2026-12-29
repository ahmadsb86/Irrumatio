class_name ToolHintTests
extends RefCounted

## The held tool's hints (ToolHints): every tool has some, they fade when nothing
## is left, and the buttons they name do what they show. Looks hints up by what they
## show, never by a fixed button. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_every_tool_has_hints",
	"test_bat_throw_hint_needs_a_bat",
	"test_empty_tools_fade",
	"test_build_hints_use_the_input_map",
	"test_teleport_hints_follow_the_kind",
	"test_only_teleports_have_a_line",
	"test_ramp_hint_builds_a_ramp",
	"test_smoke_drop_hint_drops_a_smoke",
]
const MAX_WORD := 8
const MAX_LINE := 60
## Teleport kind -> the diagram that shows its reach.
const REACH: Dictionary[String, HintDiagram.Kind] = {
	TeleportPiece.CROSS: HintDiagram.Kind.REACH_CROSS,
	TeleportPiece.ORTHO: HintDiagram.Kind.REACH_ORTHO,
	TeleportPiece.ZONE: HintDiagram.Kind.REACH_ZONE,
}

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
	for kind in TeleportPiece.KINDS:
		teleports[kind] = count
	items.set_teleport_counts(teleports)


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
			var name := "%s with %d" % [item, count]
			var hints := _hints(item)
			t.check(not hints.is_empty(), "%s has hints" % name)
			var seen: Array[String] = []
			for hint in hints:
				t.check(not hint.word.is_empty(), "%s: a hint has a word" % name)
				t.check(hint.word.length() <= MAX_WORD, "%s: '%s' is short" % [name, hint.word])
				var button := _button(hint.press)
				t.check(not button.is_empty(), "%s: '%s' has a button" % [name, hint.word])
				t.check(not seen.has(button), "%s: '%s' has a button of its own" % [name, hint.word])
				seen.append(button)
	return true


func test_bat_throw_hint_needs_a_bat() -> bool:
	_stock(0)
	t.check(_find(_hints(HeldItems.BAT), HintDiagram.Kind.BAT_THROW) == null, "fists can't be thrown")
	_stock(1)
	var throw := _find(_hints(HeldItems.BAT), HintDiagram.Kind.BAT_THROW)
	t.check(throw != null, "a bat can")
	if throw:
		t.check_eq(throw.word, "THROW", "and says so")
		t.check(throw.hold, "by holding the button")
	return true


func test_empty_tools_fade() -> bool:
	var uses: Dictionary[HintDiagram.Kind, String] = {
		HintDiagram.Kind.SMOKE_THROW: HeldItems.SMOKE,
		HintDiagram.Kind.SMOKE_DROP: HeldItems.SMOKE,
		HintDiagram.Kind.IMPULSE: HeldItems.IMPULSE,
		REACH[t.player.held_items.teleport_kind]: HeldItems.TELEPORT,
	}
	for count: int in [0, 1]:
		_stock(count)
		for kind in uses:
			var hint := _find(_hints(uses[kind]), kind)
			t.check(hint != null, "%s with %d still shows its use" % [uses[kind], count])
			if hint:
				t.check_eq(hint.ready, count > 0, "%s '%s' ready with %d" % [uses[kind], hint.word, count])
	return true


func test_build_hints_use_the_input_map() -> bool:
	var hints := _hints(HeldItems.BUILD)
	var actions: Dictionary[StringName, HintDiagram.Kind] = {
		&"floor": HintDiagram.Kind.FLOOR,
		&"ramp": HintDiagram.Kind.RAMP,
	}
	for action in actions:
		var hint := _find(hints, actions[action])
		t.check(hint != null, "the build tool shows its %s" % action)
		if hint:
			t.check(hint.press.is_action(action), "on the %s action's own button" % action)
	return true


func test_teleport_hints_follow_the_kind() -> bool:
	_stock(1)
	t.check_eq(REACH.size(), TeleportPiece.KINDS.size(), "every kind is covered")
	for kind in TeleportPiece.KINDS:
		t.player.held_items.teleport_kind = kind
		var hints := _hints(HeldItems.TELEPORT)
		for other in REACH:
			t.check_eq(_find(hints, REACH[other]) != null, other == kind, "%s in hand, %s shown" % [kind, other])
	return true


func test_only_teleports_have_a_line() -> bool:
	for item in HeldItems.ORDER:
		t.player.held_items.equip(item)
		var line := ToolHints.line_for(t.player.held_items)
		t.check_eq(not line.is_empty(), item == HeldItems.TELEPORT, "only teleports have a line (%s)" % item)
		t.check(line.length() <= MAX_LINE, "and it is short (%s)" % item)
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


func test_smoke_drop_hint_drops_a_smoke() -> bool:
	t.player._server_equip()
	var hint := _find(_hints(HeldItems.SMOKE), HintDiagram.Kind.SMOKE_DROP)
	t.check(hint != null, "the smoke shows its drop")
	var before := t.player.smoke_left
	if hint:
		_press(hint)
	t.check_eq(t.player.smoke_left, before - 1, "the button shown uses one smoke")
	t.check(t.player.get_node_or_null("ThrownSmoke") == null, "dropped here, not thrown")
	return true
