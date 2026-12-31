class_name KeybindsTab
extends VBoxContainer

## The menu's keys: every action with the key it is on, in two columns. A click on one waits
## for the next key or mouse button, which is saved and works at once; Escape leaves it as it was.
## Local only.

const COLUMNS := 2
const GAP := 14.0
## Small enough that all of them show without scrolling (PauseMenu.PAGE_HEIGHT).
const ROW := 24.0
const ROW_GAP := 3.0
const RESET_GAP := 10.0
const KEY_WIDTH := 86.0
const NAME_WIDTH := 62.0
const TEXT_SIZE := 13.0
const PAD := 2.0
const WAITING := "···"

var _unit: float
var _buttons: Dictionary[int, Button] = {}
var _reset: Button
## The action waiting for its key.
var _waiting := Keybinds.NONE


## Fills a page of the pause menu.
static func fill(column: VBoxContainer, unit: float) -> void:
	column.add_child(KeybindsTab.new(unit))


func _init(unit: float) -> void:
	name = "KeybindsTab"
	_unit = unit
	add_theme_constant_override("separation", roundi(RESET_GAP * unit))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", roundi(GAP * unit))
	add_child(columns)
	var actions := Keybinds.ACTIONS.keys()
	var rows := ceili(actions.size() / float(COLUMNS))
	for i in COLUMNS:
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", roundi(ROW_GAP * unit))
		columns.add_child(column)
		for action: int in actions.slice(i * rows, (i + 1) * rows):
			column.add_child(_row(action))
	_reset = MenuKit.button("Reset", unit)
	_reset.custom_minimum_size.y = roundf(ROW * unit)
	_reset.add_theme_font_size_override("font_size", roundi(TEXT_SIZE * unit))
	_reset.pressed.connect(_on_reset)
	add_child(_reset)
	_show_keys()


func _exit_tree() -> void:
	_wait_for(Keybinds.NONE)


func _notification(what: int) -> void:
	# Another tab was picked.
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_wait_for(Keybinds.NONE)


func _input(event: InputEvent) -> void:
	if _waiting == Keybinds.NONE:
		return
	var code := Keybinds.code_of(event)
	if code == Keybinds.NONE:
		return
	get_viewport().set_input_as_handled()
	if not event.is_pressed() or event.is_echo():
		return
	if code == KEY_ESCAPE:
		_wait_for(Keybinds.NONE)
	elif Keybinds.rebind(_waiting, code):
		Keybinds.save()
		GameSound.press()
		_wait_for(Keybinds.NONE)


func _row(action: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	var title := MenuKit.label(Keybinds.ACTIONS[action], _unit)
	title.custom_minimum_size.x = roundf(NAME_WIDTH * _unit)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var button := MenuKit.button("", _unit)
	button.custom_minimum_size = Vector2(KEY_WIDTH, ROW) * _unit
	button.clip_text = true
	button.add_theme_font_size_override("font_size", roundi(TEXT_SIZE * _unit))
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var box := button.get_theme_stylebox(state).duplicate() as StyleBox
		box.content_margin_left = PAD * _unit
		box.content_margin_right = PAD * _unit
		button.add_theme_stylebox_override(state, box)
	button.pressed.connect(_wait_for.bind(action))
	row.add_child(button)
	_buttons[action] = button
	return row


func _wait_for(action: int) -> void:
	if action == _waiting:
		return
	_waiting = action
	Keybinds.capturing = action != Keybinds.NONE
	_show_keys()


func _show_keys() -> void:
	for action in _buttons:
		var button := _buttons[action]
		var waits := action == _waiting
		button.text = WAITING if waits else Keybinds.name_of(Keybinds.bound(action)).to_upper()
		button.add_theme_color_override("font_color", HudStyle.ACCENT if waits else HudStyle.TEXT)
	_reset.disabled = Keybinds.is_default()


func _on_reset() -> void:
	Keybinds.reset()
	Keybinds.save()
	_show_keys()
