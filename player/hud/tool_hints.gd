class_name ToolHints
extends RefCounted

## What the held tool's buttons do, as data: one Hint per button, without words, and one
## short line for the teleports. ToolHintPanel draws them over the hotbar. The keys are read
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
	var diagram := HintDiagram.Kind.LIGHT
	## False draws it faded: nothing left to use it on.
	var ready := true


static func for_items(items: HeldItems) -> Array[Hint]:
	var held := items.equipped
	var use := _mouse(MOUSE_BUTTON_LEFT)
	var other := _mouse(PlayerInput.HEAVY_BUTTON)
	if HeldItems.is_teleport(held):
		return [
			_hint(use, REACH[held], false, items.count(held) > 0),
			_hint(other, HintDiagram.Kind.LIFT),
		]
	match held:
		HeldItems.FLOOR:
			return [
				_hint(use, HintDiagram.Kind.FLOOR),
				_hint(_bound("ramp"), HintDiagram.Kind.RAMP),
			]
		HeldItems.RAMP:
			return [
				_hint(use, HintDiagram.Kind.RAMP),
				_hint(_bound("floor"), HintDiagram.Kind.FLOOR),
			]
		HeldItems.SMOKE:
			return [
				_hint(use, HintDiagram.Kind.SMOKE_THROW, true),
				_hint(other, HintDiagram.Kind.SMOKE_DROP),
			]
		HeldItems.IMPULSE:
			return [_hint(use, HintDiagram.Kind.IMPULSE, true)]
	var out: Array[Hint] = [
		_hint(use, HintDiagram.Kind.LIGHT),
		_hint(other, HintDiagram.Kind.HEAVY),
	]
	if items.has_bat:
		out.append(_hint(_key(PlayerInput.THROW_KEY), HintDiagram.Kind.BAT_THROW, true))
	return out


## The one line of text over the hints, empty for most tools.
static func line_for(items: HeldItems) -> String:
	return TELEPORT_LINE if HeldItems.is_teleport(items.equipped) else ""


static func _hint(press: InputEvent, diagram: HintDiagram.Kind, hold: bool = false, ready: bool = true) -> Hint:
	var out := Hint.new()
	out.press = press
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
