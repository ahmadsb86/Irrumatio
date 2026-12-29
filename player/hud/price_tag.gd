class_name PriceTag
extends Control

## A small brick and a number: what one build costs now, on its hotbar slot. Red
## while it can't be paid, a flash of the brick's colour when it goes up, hidden
## while building is free. Its position is the right end, halfway up. Owning
## peer only; it only shows what it is told.

const FONT_SIZE := 11
const BRICK_RADIUS := 5.0
const BRICK_GAP := 3.0
const FLASH_TIME := 1.2

var _price := -1
var _payable := true
## 1 when the price changes, down to 0.
var _flash := 0.0
var _number: Label


func _init() -> void:
	name = "PriceTag"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_number = HudStyle.label(FONT_SIZE, HudStyle.TEXT, HudStyle.SEMIBOLD)
	add_child(_number)


## Call every frame.
func update(price: int, payable: bool) -> void:
	if price == _price and payable == _payable:
		return
	if price > _price and _price > 0:
		_flash = 1.0
	_price = price
	_payable = payable
	visible = price > 0
	_refresh()


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(_flash - delta / FLASH_TIME, 0.0)
		_refresh()


func _refresh() -> void:
	var color := HudStyle.TEXT if _payable else HudStyle.DANGER
	_number.text = str(_price)
	_number.add_theme_color_override("font_color", color.lerp(BricksChip.BRICK, _flash))
	_number.size = _number.get_combined_minimum_size()
	_number.position = _number.size * Vector2(-1.0, -0.5)
	queue_redraw()


func _draw() -> void:
	var centre := Vector2(_number.position.x - BRICK_GAP - BRICK_RADIUS, 0.0)
	BricksChip.draw_brick(self, centre, BRICK_RADIUS, _flash * 0.6)
