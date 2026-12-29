class_name ShopTests
extends RefCounted

## The shop's prices and limits, and the buy screen: which clicks it reports,
## that it takes the mouse only while open, and how the player's HUD opens and
## closes it (BuyControl). Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_shop_prices",
	"test_shop_buying_limits",
	"test_shop_refunds",
	"test_buy_screen_clicks",
	"test_buy_screen_states",
	"test_buy_screen_takes_the_mouse_only_while_open",
	"test_buy_screen_fits_the_window",
	"test_shop_key_toggles_the_screen",
	"test_shop_blocks_the_buttons",
	"test_shop_follows_the_countdown",
	"test_shop_stays_shut_for_scripted_players",
	"test_shop_clicks_reach_the_server",
	"test_winner_closes_the_shop",
]
const BAT := HeldItems.BAT
const IMPULSE := HeldItems.IMPULSE
const SMOKE := HeldItems.SMOKE
const SLIDE := ShopRules.SLIDE
## Above every other layer, so clicks reach the screen first.
const TOP_LAYER := 100

var t: TestRunner
var _bought: Array[String] = []
var _refunded: Array[String] = []
## Presses that got past the screen to a control lying under it.
var _leaked := 0


func _init(runner: TestRunner) -> void:
	t = runner


func test_shop_prices() -> bool:
	t.check_eq(ShopRules.price(BAT), ShopRules.BAT_PRICE, "bat price")
	t.check_eq(ShopRules.price(IMPULSE), ShopRules.IMPULSE_PRICE, "impulse price")
	t.check_eq(ShopRules.price(SMOKE), ShopRules.SMOKE_PRICE, "smoke price")
	t.check_eq(ShopRules.price(SLIDE), ShopRules.SLIDE_PRICE, "slide price")
	t.check(ShopRules.SLIDE_PRICE < ShopRules.IMPULSE_PRICE, "a slide costs a little less than an impulse")
	for item: String in [HeldItems.FLOOR, HeldItems.RAMP]:
		t.check_eq(ShopRules.price(item), ShopRules.NOT_SOLD, "the %s isn't sold" % item)
		t.check(not ShopRules.can_buy(1000, false, {}, item), "so it can't be bought")
	t.check(not ShopRules.can_buy(1000, false, {}, "nonsense"), "nor can an unknown item")
	return true


func test_shop_buying_limits() -> bool:
	t.check(ShopRules.can_buy(ShopRules.BAT_PRICE, false, {}, BAT), "exactly enough credits buys")
	t.check(not ShopRules.can_buy(ShopRules.BAT_PRICE - 1, false, {}, BAT), "one short doesn't")
	t.check(not ShopRules.can_buy(1000, true, {}, BAT), "an owned bat can't be bought again")
	t.check(not ShopRules.can_buy(1000, false, {BAT: 1}, BAT), "nor can a queued one")
	t.check(ShopRules.can_buy(1000, true, {BAT: 1}, SMOKE), "the bat doesn't limit grenades")
	t.check(ShopRules.can_buy(1000, false, {SLIDE: ShopRules.MAX_SLIDES - 1}, SLIDE), "slides up to their limit")
	t.check(not ShopRules.can_buy(1000, false, {SLIDE: ShopRules.MAX_SLIDES}, SLIDE), "and no further")
	for item: String in [IMPULSE, SMOKE]:
		var pending: Dictionary[String, int] = {item: ShopRules.MAX_PER_GRENADE - 1}
		t.check(ShopRules.can_buy(1000, false, pending, item), "%s up to the limit" % item)
		pending[item] += 1
		t.check(not ShopRules.can_buy(1000, false, pending, item), "%s no further" % item)
	t.check(ShopRules.can_buy(1000, false, {SMOKE: ShopRules.MAX_PER_GRENADE}, IMPULSE), "each has its own limit")
	return true


func test_shop_refunds() -> bool:
	t.check(not ShopRules.can_refund({}, SMOKE), "nothing queued, nothing to give back")
	t.check(not ShopRules.can_refund({SMOKE: 0}, SMOKE), "a count of 0 is nothing")
	t.check(ShopRules.can_refund({SMOKE: 1}, SMOKE), "a queued smoke goes back")
	t.check(not ShopRules.can_refund({SMOKE: 1}, IMPULSE), "but not as an impulse")
	t.check(not ShopRules.can_refund({"nonsense": 1}, "nonsense"), "an unknown item never does")
	return true


func test_buy_screen_clicks() -> bool:
	var screen := await _open_screen()
	screen.update(100, false, {}, 0.0)
	for item: String in [BAT, IMPULSE, SMOKE, SLIDE]:
		_click(_card(screen, item), MOUSE_BUTTON_LEFT)
	t.check_eq(_bought, [BAT, IMPULSE, SMOKE, SLIDE] as Array[String], "a left click on each card buys it")
	_click(_card(screen, SMOKE), MOUSE_BUTTON_RIGHT)
	t.check_eq(_refunded, [] as Array[String], "a right click gives nothing back when none is queued")
	screen.update(5, true, {SMOKE: 1}, 0.0)
	_bought.clear()
	for item: String in [BAT, IMPULSE]:
		_click(_card(screen, item), MOUSE_BUTTON_LEFT)
	t.check_eq(_bought, [] as Array[String], "an owned bat or a too dear impulse isn't bought")
	_click(_card(screen, SMOKE), MOUSE_BUTTON_RIGHT)
	t.check_eq(_refunded, [SMOKE] as Array[String], "a queued smoke goes back")
	screen.get_parent().queue_free()
	return true


func test_buy_screen_states() -> bool:
	var screen := await _open_screen()
	var pending: Dictionary[String, int] = {}
	screen.update(10, false, pending, 0.0)
	t.check_eq(_card(screen, BAT).state, BuyCard.State.TOO_EXPENSIVE, "10 credits don't buy the bat")
	t.check_eq(_card(screen, SMOKE).state, BuyCard.State.AVAILABLE, "they buy a smoke")
	pending[SMOKE] = ShopRules.MAX_PER_GRENADE  # the same dictionary, changed by its owner
	screen.update(10, false, pending, 0.0)
	t.check_eq(_card(screen, SMOKE).state, BuyCard.State.MAXED, "a full queue takes no more")
	t.check_eq(_card(screen, SMOKE).count, ShopRules.MAX_PER_GRENADE, "and shows how many")
	screen.update(0, true, {}, 2.5)
	t.check(_card(screen, BAT).endless and not _card(screen, SLIDE).endless, "only the bat is for good")
	t.check_eq(_card(screen, BAT).state, BuyCard.State.OWNED, "an owned bat shows as owned, not too dear")
	t.check_eq(_card(screen, SMOKE).count, 0, "spawning empties the queue")
	screen.get_parent().queue_free()
	return true


func test_buy_screen_takes_the_mouse_only_while_open() -> bool:
	var screen := await _open_screen()
	screen.update(40, false, {}, 0.0)
	t.check(screen.is_open() and screen.visible, "open")
	t.check_eq(screen.mouse_filter, Control.MOUSE_FILTER_STOP, "the whole window stops the mouse")
	var card := _card(screen, SMOKE)
	for button: MouseButton in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_WHEEL_UP]:
		_click_at(Vector2(3, 3), button)
		_click(card, button)
	t.check_eq(_leaked, 0, "no click or wheel step reaches what lies under it")
	_bought.clear()
	screen.close()
	t.check(not screen.is_open(), "closed at once, while it still fades")
	_click(card, MOUSE_BUTTON_LEFT)
	t.check_eq(_leaked, 1, "clicks go through again")
	t.check_eq(_bought, [] as Array[String], "and buy nothing")
	await t.create_timer(BuyScreen.CLOSE_TIME * 2.0).timeout
	t.check(not screen.visible, "hidden after the fade")
	screen.open()
	screen.close()
	screen.open()
	await t.create_timer(BuyScreen.OPEN_TIME * 2.0).timeout
	t.check(screen.is_open() and screen.visible, "reopening during the fade keeps it open")
	screen.get_parent().queue_free()
	return true


func test_buy_screen_fits_the_window() -> bool:
	var screen := await _open_screen()
	for window: Vector2 in [Vector2(1152, 648), Vector2(1920, 1080), Vector2(2560, 1440), Vector2(800, 1000)]:
		screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
		screen.size = window
		var area := Rect2(Vector2.ZERO, window)
		t.check(_board_area(screen) < window.x * window.y * 0.55, "the board takes about half a %s window" % window)
		var board := (_card(screen, BAT).get_parent() as Control).get_rect()
		t.check(area.encloses(board), "the board is inside a %s window" % window)
		for card: Node in _card(screen, BAT).get_parent().get_children():
			if card is BuyCard:
				var inside := Rect2(Vector2.ZERO, board.size).encloses((card as BuyCard).get_rect())
				t.check(inside, "every card is on the board at %s" % window)
	screen.get_parent().queue_free()
	return true


func test_shop_key_toggles_the_screen() -> bool:
	var shop := t.player.player_hud.shop
	t.check(not shop.is_open(), "closed in play")
	_key(PlayerInput.SHOP_KEY)
	t.check(shop.is_open() and t.player.player_input.blocked(), "C opens it")
	_key(PlayerInput.SHOP_KEY)
	t.check(not shop.is_open() and not t.player.player_input.blocked(), "C closes it")
	_key(PlayerInput.SHOP_KEY)
	_key(KEY_ESCAPE)
	t.check(not shop.is_open(), "Escape closes it")
	_key(KEY_ESCAPE)
	t.check(not shop.is_open(), "and never opens it")
	t.player.movement.respawn_left = 5.0
	await _frames(2)
	_key(PlayerInput.SHOP_KEY)
	t.check(not shop.is_open(), "C works during the countdown")
	await _frames(2)
	t.check(not shop.is_open(), "and it stays closed")
	t.check(t.player.player_hud.match_hud._countdown_number.visible, "the big countdown takes over")
	_key(PlayerInput.SHOP_KEY)
	await _frames(2)
	t.check(not t.player.player_hud.match_hud._countdown_number.visible, "and makes way for the screen again")
	return true


func test_shop_blocks_the_buttons() -> bool:
	var input := t.player.player_input
	t.player.held_items.set_has_bat(true)
	t.player.held_items.set_smoke_left(1)
	t.player.held_items.equip(HeldItems.SMOKE)
	input.handle(_action("attack", true))
	t.check(input.is_charging(), "a smoke throw charges")
	_key(PlayerInput.SHOP_KEY)
	t.check(not input.is_charging(), "opening the shop drops the charge")
	var yaw := t.player.rotation.y
	_key(KEY_1)
	t.check_eq(t.player.held_items.equipped, HeldItems.SMOKE, "no item switching")
	input.handle(_action("attack", true))
	t.check(not input.is_charging(), "no throwing")
	t.player.held_items.equip(HeldItems.BAT)
	input.handle(_action("attack", true))
	t.check_eq(input.last_attack_ms, -1, "no swinging")
	t.check_eq(t.player.rotation.y, yaw, "no looking round")
	_key(PlayerInput.SHOP_KEY)
	input.handle(_action("attack", true))
	t.check(input.last_attack_ms >= 0, "all back once it is closed")
	return true


func test_shop_follows_the_countdown() -> bool:
	var shop := t.player.player_hud.shop
	t.player.movement.respawn_left = 5.0
	await _frames(2)
	t.check(shop.is_open(), "the countdown opens it")
	t.player.movement.respawn(t.player.global_position, 0.0)
	t.check(not shop.is_open(), "the spawn closes it")
	await _frames(2)
	t.check(not shop.is_open(), "and it stays closed")
	return true


func test_shop_stays_shut_for_scripted_players() -> bool:
	var shop := t.player.player_hud.shop
	t.player.movement.respawn_left = 5.0
	await _frames(2)
	t.player.movement.keys.scripted = true  # a bot takes over once its player exists
	await _frames(2)
	t.check(not shop.is_open(), "a bot taking over closes it")
	_key(PlayerInput.SHOP_KEY)
	t.check(not shop.is_open() and not t.player.player_input.blocked(), "and nothing opens it for a bot")
	return true


func test_shop_clicks_reach_the_server() -> bool:
	var shop := t.player.player_hud.shop
	t.player.credits = ShopRules.START_CREDITS
	t.player.owns_bat = false
	t.player.pending = {}
	_key(PlayerInput.SHOP_KEY)
	await t.create_timer(BuyScreen.OPEN_TIME * 2.0).timeout
	_card(shop.screen, BAT).pressed.emit(BAT)
	await _frames(2)
	t.check_eq(t.player.credits, ShopRules.START_CREDITS - ShopRules.BAT_PRICE, "the server took the price")
	t.check_eq(_card(shop.screen, BAT).count, 1, "and the card shows the bat queued")
	_card(shop.screen, BAT).refund_pressed.emit(BAT)
	await _frames(2)
	t.check_eq(t.player.credits, ShopRules.START_CREDITS, "a refund gives it all back")
	t.check_eq(_card(shop.screen, BAT).count, 0, "and the card is plain again")
	return true


func test_winner_closes_the_shop() -> bool:
	var hud := t.player.player_hud
	t.player.movement.respawn_left = 5.0
	await _frames(2)
	t.player.points = MatchRules.CAPTURES_TO_WIN
	await _frames(2)
	t.check(not hud.shop.is_open(), "winning closes the shop, countdown or not")
	t.check(hud.win_banner.is_shown(), "and shows the banner")
	t.check_eq(hud.win_banner.text(), WinBanner.WIN_TEXT, "for a win")
	t.check(not hud.match_hud._countdown_number.visible, "without a number over it")
	t.player.points = 0
	await _frames(2)
	t.check(not hud.win_banner.is_shown(), "the next match clears it")
	t.check(hud.shop.is_open(), "and opens the shop, though the countdown never stopped")
	hud.win_banner.update(1, 0)
	t.check_eq(hud.win_banner.text(), WinBanner.LOSE_TEXT, "the other team's win is a defeat")
	return true


func _board_area(screen: BuyScreen) -> float:
	var board := (_card(screen, BAT).get_parent() as Control).size
	return board.x * board.y


func _frames(count: int) -> void:
	for i in count:
		await t.process_frame


# A key press and release as the player's _input gets it.
func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		t.player.player_input.handle(event)


func _action(action_name: String, down: bool) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action_name
	event.pressed = down
	return event


func _open_screen() -> BuyScreen:
	_bought.clear()
	_refunded.clear()
	_leaked = 0
	var layer := CanvasLayer.new()
	layer.layer = TOP_LAYER
	t.root.add_child(layer)
	var under := Control.new()
	under.set_anchors_preset(Control.PRESET_FULL_RECT)
	under.gui_input.connect(_on_under_input)
	layer.add_child(under)
	var screen := BuyScreen.new()
	screen.buy_pressed.connect(func(item: String) -> void: _bought.append(item))
	screen.refund_pressed.connect(func(item: String) -> void: _refunded.append(item))
	layer.add_child(screen)
	screen.open()
	await t.create_timer(BuyScreen.OPEN_TIME * 2.0).timeout  # cards stand still once it has slid in
	return screen


func _card(screen: BuyScreen, item: String) -> BuyCard:
	for card: Node in screen.find_children("*", "BuyCard", true, false):
		if (card as BuyCard).item == item:
			return card as BuyCard
	return null


func _click(card: BuyCard, button: MouseButton) -> void:
	_click_at(card.get_global_rect().get_center(), button)


# Presses and releases through the window, as a real click arrives.
func _click_at(at: Vector2, button: MouseButton) -> void:
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.pressed = down
		event.position = at
		event.global_position = at
		t.root.push_input(event, true)


func _on_under_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.is_pressed():
		_leaked += 1
