class_name MainMenu
extends CanvasLayer

## The first screen: host, join at an address, quit. It only shows itself and
## emits what was pressed; Main does the networking.

signal host_pressed
signal join_pressed(address: String)
signal cancel_pressed

const WIDTH := 340.0
const TITLE := "Irrumatio"
const TITLE_SIZE := 58.0
const BACKGROUND := Color(0.07, 0.08, 0.08)

var _root: Control
var _field: LineEdit
var _address := ""
var _status := ""
var _bad := false
var _busy := false


func _init() -> void:
	name = "Menu"


func _ready() -> void:
	_address = Settings.address
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_root.resized.connect(_build)
	_build()


## One word under the buttons; `bad` shows it in red. While `busy` (joining)
## the only thing to press is cancel.
func show_status(text: String, bad := false, busy := false) -> void:
	_status = text
	_bad = bad
	_busy = busy
	if is_node_ready():
		_build()


# Built anew for every window size and state, so text is drawn at its real size.
func _build() -> void:
	for child in _root.get_children():
		child.queue_free()
	var unit := MenuKit.unit_for(_root.size)
	var background := ColorRect.new()
	background.color = BACKGROUND
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(background)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(centre)
	var column := MenuKit.column(WIDTH, unit)
	centre.add_child(column)
	var title := HudStyle.label(roundi(TITLE_SIZE * unit))
	title.text = TITLE
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", HudStyle.display_font())
	column.add_child(title)
	column.add_child(_gap(14.0 * unit))
	if _busy:
		_add_button(column, "Cancel", unit, cancel_pressed.emit)
	else:
		_add_button(column, "Host", unit, host_pressed.emit)
		_add_join(column, unit)
		_add_button(column, "Quit", unit, get_tree().quit)
	var status := MenuKit.label(_status, unit, HudStyle.DANGER if _bad else HudStyle.TEXT)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.custom_minimum_size.y = roundf(20.0 * unit)
	column.add_child(status)


func _add_join(column: VBoxContainer, unit: float) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(10.0 * unit))
	column.add_child(row)
	_field = MenuKit.field(_address, "Address", unit)
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.text_changed.connect(func(text: String) -> void: _address = text)
	_field.text_submitted.connect(func(_text: String) -> void: _join())
	row.add_child(_field)
	var button := MenuKit.button("Join", unit)
	button.pressed.connect(_join)
	row.add_child(button)


func _unhandled_key_input(event: InputEvent) -> void:
	if _busy and event.is_action_pressed("ui_cancel"):
		cancel_pressed.emit()


func _join() -> void:
	join_pressed.emit(_address.strip_edges())


func _add_button(column: VBoxContainer, text: String, unit: float, action: Callable) -> void:
	var button := MenuKit.button(text, unit)
	button.pressed.connect(action)
	column.add_child(button)


func _gap(height: float) -> Control:
	var out := Control.new()
	out.custom_minimum_size.y = roundf(height)
	return out
