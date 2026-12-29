class_name ToolHints
extends RefCounted

## What the held tool's buttons do, as data: one Hint per button, without words,
## and one short line for the teleports. ToolHintPanel draws them over the hotbar.
## Must say what PlayerInput does: change both together. Owning peer only; pure
## data, no scene access.

## Teleport kind -> what it connects to (TeleportRules.reaches).
const TELEPORT_LINES: Dictionary[String, String] = {
	TeleportPiece.CROSS: "Teleporter - connects to teleporters on the same diagonal",
	TeleportPiece.ORTHO: "Teleporter - connects to teleporters in a straight line",
	TeleportPiece.ZONE: "Teleporter - connects to teleporters in the zone around it",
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
			_hint(use, HintDiagram.Kind.PLACE, false, items.count(held) > 0),
			_hint(other, HintDiagram.Kind.LIFT),
		]
	match held:
		HeldItems.BUILD:
			return [_hint(use, HintDiagram.Kind.FLOOR), _hint(other, HintDiagram.Kind.RAMP)]
		HeldItems.SMOKE, HeldItems.IMPULSE:
			# Only the throw, to keep it simple: the smoke's drop works but isn't shown.
			return [_hint(use, HintDiagram.Kind.THROW)]
	var out: Array[Hint] = [
		_hint(use, HintDiagram.Kind.LIGHT),
		_hint(other, HintDiagram.Kind.HEAVY),
	]
	if items.has_bat:
		out.append(_hint(_key(PlayerInput.THROW_KEY), HintDiagram.Kind.BAT_THROW, true))
	return out


## The one line of text over the hints, empty for most tools.
static func line_for(items: HeldItems) -> String:
	return TELEPORT_LINES.get(items.equipped, "")


static func _hint(press: InputEvent, diagram: HintDiagram.Kind, hold: bool = false, ready: bool = true) -> Hint:
	var out := Hint.new()
	out.press = press
	out.diagram = diagram
	out.hold = hold
	out.ready = ready
	return out


static func _mouse(button: MouseButton) -> InputEvent:
	var event := InputEventMouseButton.new()
	event.button_index = button
	return event


static func _key(key: Key) -> InputEvent:
	var event := InputEventKey.new()
	event.keycode = key
	return event
