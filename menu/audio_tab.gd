class_name AudioTab
extends RefCounted

## The pause menu's volumes. This machine only.


static func fill(column: VBoxContainer, unit: float) -> void:
	_add_volume(column, "Volume", SoundSettings.ALL, unit)
	_add_volume(column, "Music", SoundSettings.MUSIC, unit)
	_add_volume(column, "Effects", SoundSettings.EFFECTS, unit)


static func _add_volume(column: VBoxContainer, text: String, kind: String, unit: float) -> void:
	var slider := MenuKit.slider(0.0, 1.0, SoundSettings.volume(kind), unit)
	var changed := func(value: float) -> String:
		SoundSettings.set_volume(kind, value)
		return MenuKit.percent(value)
	column.add_child(MenuKit.slider_row(text, slider, MenuKit.percent(slider.value), unit, changed))
