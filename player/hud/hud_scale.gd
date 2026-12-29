class_name HudScale
extends Control

## Holds the HUD's pieces and enlarges them with the window, so they take up the same
## share of a 1440p or 4K screen as of a small one. Pieces inside lay
## themselves out in this control's own size. The shop and the menus sit in one each, as all
## letters in a window are drawn for the same enlargement. Owning peer only.

## Window height up to which the HUD is drawn at its own size.
const FULL_SIZE_HEIGHT := 900.0


func _init() -> void:
	name = "HudScale"
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	get_viewport().size_changed.connect(_fit)
	_fit()


static func factor_for(window: Vector2) -> float:
	return maxf(window.y / FULL_SIZE_HEIGHT, 1.0)


func _fit() -> void:
	var window := get_viewport_rect().size
	var factor := factor_for(window)
	scale = Vector2.ONE * factor
	size = window / factor
	# Letters are drawn at the size they end up on screen, or they would blur.
	get_viewport().oversampling_override = factor if factor > 1.0 else 0.0
