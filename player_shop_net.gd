class_name PlayerShopNet
extends PlayerTeleportNet

## The shop's networking: credits and bricks, buying and refunding, and handing out what
## was bought at the next spawn. Player (player.gd) extends this, so these RPCs
## live on the same player node, and every peer runs it. Split out of player.gd
## only to keep files small; see CLAUDE.md rule 1.
##
## The owner asks (request_buy / request_refund); the server checks the sender
## and ShopRules, changes its own copy and tells only the owner (set_wallet):
## opponents never learn what you hold. At a respawn the server turns what is
## pending into the new life's items (_server_equip) and sends the owner the
## result (set_loadout). Everyone has the bat, every life. Teleports, once
## bought, are kept; unused grenades and slides are lost.
##
## Credits only buy from the shop and bricks only pay for builds (breaking one
## pays bricks); neither turns into the other.

## Dev and test runs only: every life starts with full grenades.
static var free_items := false
## As the slides in a loadout: none more than the player has; one less for each more.
const MORE_SLIDES := -1

## Server and owning peer.
var credits := ShopRules.START_CREDITS
var bricks := MatchRules.START_BRICKS
## Server: payments from mints this match; only every PAYS_PER_BRICK-th brings bricks.
var _mint_pays := 0
## Always true since everyone has the bat (Haiqa, 2026-12-31); set_wallet still carries it.
var owns_bat := true
## Item id -> how many were bought but not yet spawned with.
var pending: Dictionary = {}


## Owning peer: ask for one `item` for the next life.
func buy(item: String) -> void:
	request_buy.rpc_id(1, item)


## Owning peer: give one `item` back that hasn't been spawned with.
func refund(item: String) -> void:
	request_refund.rpc_id(1, item)


@rpc("any_peer", "call_local", "reliable")
func request_buy(item: String) -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	if not ShopRules.can_buy(credits, pending, item, teleports_owned()):
		return
	credits -= ShopRules.price(item)
	pending[item] = ShopRules.pending_count(pending, item) + 1
	_share_wallet()


@rpc("any_peer", "call_local", "reliable")
func request_refund(item: String) -> void:
	if not multiplayer.is_server() or not _sender_owns_me() or not ShopRules.can_refund(pending, item):
		return
	credits += ShopRules.price(item)
	pending[item] = ShopRules.pending_count(pending, item) - 1
	_share_wallet()


## How many slides this life has (Player hands them to its movement).
func _set_slides_left(_count: int) -> void:
	pass


## So many on top of those it has: only the owner counts the used ones.
func _add_slides(_count: int) -> void:
	pass


## Server only: a mint paid out, for the shop and for building.
func _server_mint_paid() -> void:
	credits += MatchRules.MINT_PAY
	_mint_pays += 1
	if _mint_pays % MatchRules.PAYS_PER_BRICK == 0:
		bricks += MatchRules.MINT_BRICKS
	_share_wallet()


## Server only: a build was paid for (less than 0) or broken.
func _server_add_bricks(amount: int) -> void:
	bricks += amount
	_share_wallet()


## The bricks a floor or ramp costs now, and breaking one pays. Free in dev and test runs.
func build_price() -> int:
	return 0 if free_items else MatchState.of(get_tree()).build_price()


## The wallet goes out before the piece does, so its builder never counts on bricks already spent.
func _server_pay_for_build() -> bool:
	var price := build_price()
	if bricks < price:
		return false
	if price > 0:
		_server_add_bricks(-price)
	return true


## Whoever breaks a piece gets today's price, whoever built it.
func _server_piece_broken() -> void:
	if build_price() > 0:
		_server_add_bricks(build_price())


## Server only: a new match, everyone back to the starting credits and bricks.
func _server_reset_wallet() -> void:
	credits = ShopRules.START_CREDITS
	bricks = MatchRules.START_BRICKS
	_mint_pays = 0
	pending = {}
	_share_wallet()
	_server_clear_teleport_stock()


## Server only: the respawn countdown ended; what was bought is now in hand.
func _server_equip() -> void:
	var smokes := SmokeThrow.PER_LIFE if free_items else ShopRules.pending_count(pending, HeldItems.SMOKE)
	var impulses := ImpulseThrow.PER_LIFE if free_items else ShopRules.pending_count(pending, HeldItems.IMPULSE)
	_server_hand_out(smokes, impulses, ShopRules.pending_count(pending, ShopRules.SLIDE))


## Server only: back from walking off (Haiqa, 2027-01-01). The bat is back and what was bought
## comes on top of what is left.
func _server_equip_more() -> void:
	if has_bat and pending.is_empty():
		return
	var smokes := smoke_left + ShopRules.pending_count(pending, HeldItems.SMOKE)
	var impulses := impulse_left + ShopRules.pending_count(pending, HeldItems.IMPULSE)
	_server_hand_out(smokes, impulses, MORE_SLIDES - ShopRules.pending_count(pending, ShopRules.SLIDE))


func _server_hand_out(smokes: int, impulses: int, slides: int) -> void:
	_server_stock_teleports(pending)
	pending = {}
	_share_wallet()
	_apply_loadout(owns_bat, smokes, impulses, maxi(slides, MORE_SLIDES))  # the owner adds its slides, once
	set_loadout.rpc_id(synchronizer.get_multiplayer_authority(), owns_bat, smokes, impulses, slides)


func _share_wallet() -> void:
	set_wallet.rpc_id(synchronizer.get_multiplayer_authority(), credits, bricks, owns_bat, pending)


@rpc("authority", "call_local", "reliable")
func set_wallet(new_credits: int, new_bricks: int, new_owns_bat: bool, new_pending: Dictionary) -> void:
	credits = new_credits
	bricks = new_bricks
	owns_bat = new_owns_bat
	pending = new_pending


@rpc("authority", "call_local", "reliable")
func set_loadout(bat: bool, smokes: int, impulses: int, slides: int) -> void:
	_apply_loadout(bat, smokes, impulses, slides)


func _apply_loadout(bat: bool, smokes: int, impulses: int, slides := 0) -> void:
	has_bat = bat
	if slides > MORE_SLIDES:
		_set_slides_left(slides)
	else:
		_add_slides(MORE_SLIDES - slides)
	var items := _held_items_or_null()
	if items:
		items.set_has_bat(bat)
	_set_smoke_left(smokes)
	_set_impulse_left(impulses)
