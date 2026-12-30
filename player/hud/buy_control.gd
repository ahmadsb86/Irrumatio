class_name BuyControl
extends RefCounted

## Opens and closes the local player's buy screen, and hands the mouse over:
## visible while it is open, captured again after. It opens by itself when a
## countdown to spawn starts, closes at the spawn, and PlayerInput.SHOP_KEY toggles it
## at any time. Clicks go to Player.buy / refund, which ask the server; this
## sends no RPCs itself. Owning peer only, and never for a scripted player
## (bots, replays), which has no use for a screen that blocks its buttons.

var player: Player
var screen := BuyScreen.new()
## Last frame's: waiting to spawn with the match on, and the match being over.
var _was_buying := false
var _was_won := false
## Closed, but this window hasn't had the focus since to take the mouse back.
var _recapture := false
## player.teleports_owned(), and what it was counted from.
var _owned: Dictionary[String, int] = {}
var _counted_live: Array[TeleportLink] = []
var _counted_stock: Array[TeleportPiece] = []


## `layer` is the HUD; the screen goes on top of what is already in it, enlarged like it.
func _init(p_player: Player, layer: CanvasLayer) -> void:
	player = p_player
	var page := HudScale.new()
	layer.add_child(page)
	page.add_child(screen)
	screen.buy_pressed.connect(player.buy)
	screen.refund_pressed.connect(player.refund)
	player.movement.respawned.connect(close)


func is_open() -> bool:
	return screen.is_open()


func open() -> void:
	if is_open() or player.movement.keys.scripted:
		return
	screen.open()
	_recapture = false
	player.player_input.cancel_charge()  # the button's release would go to the screen
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close() -> void:
	if not is_open():
		return
	screen.close()
	_recapture = true
	_take_mouse()


func toggle() -> void:
	if is_open():
		close()
	else:
		open()


## Call once per rendered frame; `won` is whether the match is over.
func update(won: bool) -> void:
	var respawn_left := player.movement.respawn_left
	# Counted as one wait with `won`: the next match's buying time follows the
	# winner's display without the countdown ever reaching 0.
	var buying := respawn_left > 0.0 and not won
	if buying and not _was_buying:
		open()
	elif (won and not _was_won) or player.movement.keys.scripted:
		close()
	_was_buying = buying
	_was_won = won
	_take_mouse()
	screen.update(player.credits, player.owns_bat, player.pending, respawn_left, _teleports_owned())


# Counted again only when a teleporter was bought, placed or lost.
func _teleports_owned() -> Dictionary[String, int]:
	var live := TeleportWorld.of(player.get_tree()).live
	if _owned.is_empty() or not is_same(live, _counted_live) or player.teleport_stock != _counted_stock:
		_counted_live = live
		_counted_stock = player.teleport_stock.duplicate()
		_owned = player.teleports_owned()
	return _owned


# A spawn closes the screen in every window at once: one in the background must
# not pull the mouse out of the window being used (two copies on one PC).
func _take_mouse() -> void:
	if PauseMenu.is_open_in(player.get_tree()):
		return
	if _recapture and player.get_window().has_focus():
		_recapture = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
