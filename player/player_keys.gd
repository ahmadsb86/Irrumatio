class_name PlayerKeys
extends RefCounted

## Where movement and building read held keys and buttons: the real keyboard
## and mouse in normal play (the keys the player set, Keybinds), or a replay's scripted state (ReplayDriver), so
## two players in one process don't share one keyboard. Owning peer only; it
## never sends or receives RPCs.

## True while a replay drives this player; then only the held_* sets count.
var scripted := false
## Replay only: keys (Key) held this tick, as dictionary keys.
var held_keys: Dictionary = {}
## Replay only: input actions (StringName) held this tick, as dictionary keys.
var held_actions: Dictionary = {}
## Replay only: mouse buttons (MouseButton) held this tick, as dictionary keys.
var held_buttons: Dictionary = {}


func key(code: Key) -> bool:
	if scripted:
		return held_keys.has(code)
	return Keybinds.is_down(code)


func action(action_name: StringName) -> bool:
	if scripted:
		return held_actions.has(action_name)
	# An action can have more keys than its own (Enter jumps too), which may be set for other things.
	if Keybinds.is_default():
		return Input.is_action_pressed(action_name)
	return Keybinds.is_down(Keybinds.INPUT_ACTIONS[action_name])


func button(index: MouseButton) -> bool:
	if scripted:
		return held_buttons.has(index)
	return Keybinds.is_down(-index)
