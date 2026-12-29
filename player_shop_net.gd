class_name PlayerShopNet
extends PlayerTeleportNet

## The shop's networking: credits, buying and refunding, and handing out what
## was bought at the next spawn. Player (player.gd) extends this, so these RPCs
## live on the same player node, and every peer runs it. Split out of player.gd
## only to keep files small; see CLAUDE.md rule 1.
##
## The owner asks (request_buy / request_refund); the server checks the sender
## and ShopRules, changes its own copy and tells only the owner (set_wallet):
## opponents never learn what you hold. At a respawn the server turns what is
## pending into the new life's items (_server_equip) and sends the owner the
## result (set_loadout). The bat, slide and teleports, once bought, are kept every life;
## unused grenades are lost.

## Dev and test runs only: every life starts with the bat and full grenades.
static var free_items := false

## Server and owning peer.
var credits := ShopRules.START_CREDITS
var owns_bat := false
var owns_slide := false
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
	if not ShopRules.can_buy(credits, owns_bat, pending, item, kept_items()):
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


## Item id -> how many this player has for the rest of the match, the bat aside.
func kept_items() -> Dictionary[String, int]:
	var out := teleports_owned()
	out[ShopRules.SLIDE] = int(owns_slide)
	return out


## The slide can be used from this life on (Player hands it to its movement).
func _set_slide(_on: bool) -> void:
	pass


## Server only: a mint paid out.
func _server_pay(amount: int) -> void:
	credits += amount
	_share_wallet()


## Server only: a new match, everyone back to the starting credits.
func _server_reset_wallet() -> void:
	credits = ShopRules.START_CREDITS
	owns_bat = false
	owns_slide = false
	pending = {}
	_share_wallet()
	_server_clear_teleport_stock()


## Server only: the respawn countdown ended; what was bought is now in hand.
func _server_equip() -> void:
	owns_bat = owns_bat or ShopRules.pending_count(pending, HeldItems.BAT) > 0
	owns_slide = owns_slide or ShopRules.pending_count(pending, ShopRules.SLIDE) > 0
	var bat := owns_bat or free_items
	var smokes := SmokeThrow.PER_LIFE if free_items else ShopRules.pending_count(pending, HeldItems.SMOKE)
	var impulses := ImpulseThrow.PER_LIFE if free_items else ShopRules.pending_count(pending, HeldItems.IMPULSE)
	_server_stock_teleports(pending)
	pending = {}
	_share_wallet()
	_apply_loadout(bat, smokes, impulses, owns_slide)
	set_loadout.rpc_id(synchronizer.get_multiplayer_authority(), bat, smokes, impulses, owns_slide)


func _share_wallet() -> void:
	set_wallet.rpc_id(synchronizer.get_multiplayer_authority(), credits, owns_bat, owns_slide, pending)


@rpc("authority", "call_local", "reliable")
func set_wallet(new_credits: int, new_owns_bat: bool, new_owns_slide: bool, new_pending: Dictionary) -> void:
	credits = new_credits
	owns_bat = new_owns_bat
	owns_slide = new_owns_slide
	pending = new_pending


@rpc("authority", "call_local", "reliable")
func set_loadout(bat: bool, smokes: int, impulses: int, slide: bool) -> void:
	_apply_loadout(bat, smokes, impulses, slide)


func _apply_loadout(bat: bool, smokes: int, impulses: int, slide := false) -> void:
	has_bat = bat
	_set_slide(slide)
	var items := _held_items_or_null()
	if items:
		items.set_has_bat(bat)
	_set_smoke_left(smokes)
	_set_impulse_left(impulses)
