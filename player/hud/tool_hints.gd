class_name ToolHints
extends RefCounted

## What the held tool's buttons do, as data: one Hint per button, and one short
## line for the teleports. ToolHintPanel draws them over the hotbar. The keys are read
## from where the game reads them (PlayerInput, HeldItems, the input map), so a changed
## binding shows up here by itself. Owning peer only; pure data, no scene access.

const TELEPORT_LINE := "Link two. Step on one to jump to the other."
const REACH: Dictionary[String, HintDiagram.Kind] = {
	TeleportPiece.CROSS: HintDiagram.Kind.REACH_CROSS,
	TeleportPiece.ORTHO: HintDiagram.Kind.REACH_ORTHO,
	TeleportPiece.ZONE: HintDiagram.Kind.REACH_ZONE,
}


class Hint:
	extends RefCounted
	## The mouse button or key to press.
	var press: InputEvent
	## True when it is held and let go rather than clicked.
	var hold := false
	var word := ""
	var diagram := HintDiagram.Kind.LIGHT
	## False draws it faded: nothing left to use it on.
	var ready := true


static func for_items(items: HeldItems) -> Array[Hint]:
	match items.equipped:
		HeldItems.BUILD:
			return [
				_hint(_bound("floor"), "FLOOR", HintDiagram.Kind.FLOOR),
				_hint(_bound("ramp"), "RAMP", HintDiagram.Kind.RAMP),
			]
		HeldItems.SMOKE:
			var left := items.smoke_left > 0
			return [
				_hint(_mouse(MOUSE_BUTTON_LEFT), "THROW", HintDiagram.Kind.SMOKE_THROW, true, left),
				_hint(_mouse(PlayerInput.HEAVY_BUTTON), "DROP", HintDiagram.Kind.SMOKE_DROP, false, left),
			]
		HeldItems.IMPULSE:
			var ready := items.impulse_left > 0
			return [_hint(_mouse(MOUSE_BUTTON_LEFT), "THROW", HintDiagram.Kind.IMPULSE, true, ready)]
		HeldItems.TELEPORT:
			var stocked := items.teleports_left() > 0
			return [
				_hint(_mouse(MOUSE_BUTTON_LEFT), "PLACE", REACH[items.teleport_kind], false, stocked),
				_hint(_mouse(PlayerInput.HEAVY_BUTTON), "PICK UP", HintDiagram.Kind.LIFT),
				_hint(_key(HeldItems.KEYS[HeldItems.TELEPORT]), "NEXT", HintDiagram.Kind.NEXT_KIND),
			]
	var out: Array[Hint] = [
		_hint(_mouse(MOUSE_BUTTON_LEFT), "LIGHT", HintDiagram.Kind.LIGHT),
		_hint(_mouse(PlayerInput.HEAVY_BUTTON), "HEAVY", HintDiagram.Kind.HEAVY),
	]
	if items.has_bat:
		out.append(_hint(_key(PlayerInput.THROW_KEY), "THROW", HintDiagram.Kind.BAT_THROW, true))
	return out


## The one line of text over the hints, empty for most tools.
static func line_for(items: HeldItems) -> String:
	return TELEPORT_LINE if items.equipped == HeldItems.TELEPORT else ""


static func _hint(
	press: InputEvent, word: String, diagram: HintDiagram.Kind, hold: bool = false, ready: bool = true
) -> Hint:
	var out := Hint.new()
	out.press = press
	out.word = word
	out.diagram = diagram
	out.hold = hold
	out.ready = ready
	return out


# The first event bound to an input action.
static func _bound(action: String) -> InputEvent:
	return InputMap.action_get_events(action)[0]


static func _mouse(button: MouseButton) -> InputEvent:
	var event := InputEventMouseButton.new()
	event.button_index = button
	return event


static func _key(key: Key) -> InputEvent:
	var event := InputEventKey.new()
	event.keycode = key
	return event
