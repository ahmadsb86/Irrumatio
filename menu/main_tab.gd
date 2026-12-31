class_name MainTab
extends RefCounted

## The pause menu's first tab: the host's addresses (a click copies one), mouse
## sensitivity, the weapon's bob, the minimap and the camera's shake. This machine only.

const COPIED_TIME := 1.0


static func fill(column: VBoxContainer, unit: float, addresses: HostAddress) -> void:
	if addresses:
		for row in addresses.rows():
			_add_address(column, row[0], row[1], addresses.internet == HostAddress.Internet.ASKING, unit)
	var sensitivity := MenuKit.slider(Settings.MIN_SENSITIVITY, Settings.MAX_SENSITIVITY, Settings.sensitivity, unit)
	var turned := func(value: float) -> String:
		Settings.sensitivity = value
		return "%.2f" % value
	column.add_child(MenuKit.slider_row("Sensitivity", sensitivity, "%.2f" % Settings.sensitivity, unit, turned))
	var bob := MenuKit.slider(0.0, Settings.MAX_BOB, HandSway.bob, unit)
	var bobbed := func(value: float) -> String:
		HandSway.bob = value
		return MenuKit.percent(value)
	column.add_child(MenuKit.slider_row("Weapon bob", bob, MenuKit.percent(HandSway.bob), unit, bobbed))
	var size := MenuKit.slider(Settings.MIN_MAP_SIZE, Settings.MAX_MAP_SIZE, Settings.map_size, unit)
	var resized := func(value: float) -> String:
		Settings.map_size = value
		return MenuKit.percent(value)
	column.add_child(MenuKit.slider_row("Map size", size, MenuKit.percent(Settings.map_size), unit, resized))
	var zoom := MenuKit.slider(1.0, Settings.MAX_MAP_ZOOM, Settings.map_zoom, unit)
	var zoomed := func(value: float) -> String:
		Settings.map_zoom = value
		return MenuKit.percent(value)
	column.add_child(MenuKit.slider_row("Map zoom", zoom, MenuKit.percent(Settings.map_zoom), unit, zoomed))
	var shake := MenuKit.button(_shake_text(), unit)
	shake.pressed.connect(
		func() -> void:
			Settings.toggle_shake()
			shake.text = _shake_text().to_upper()
	)
	column.add_child(shake)


static func _shake_text() -> String:
	return "Camera shake on" if FeelCamera.shake_on else "Camera shake off"


static func _add_address(column: VBoxContainer, kind: String, address: String, asking: bool, unit: float) -> void:
	var shown := address
	if address.is_empty():
		shown = "···" if asking else "Unavailable"
	var button := MenuKit.button(shown, unit)
	button.disabled = address.is_empty()
	button.pressed.connect(_copy.bind(button, address))
	column.add_child(MenuKit.named_row(kind, button, unit))


static func _copy(button: Button, address: String) -> void:
	DisplayServer.clipboard_set(address)
	button.text = "COPIED"
	await button.get_tree().create_timer(COPIED_TIME).timeout
	if is_instance_valid(button):
		button.text = address
