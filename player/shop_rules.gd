class_name ShopRules
extends RefCounted

## Prices and limits of the between-lives shop, and the maths both the server
## (which decides) and the buy screen (which only shows it) use. Pure functions
## on a plain loadout: credits and `pending`
## (item id -> how many were bought but not yet spawned with). No networking.

## All provisional: tune here, nowhere else.
## Nothing to start with: mints are the only income.
const START_CREDITS := 0
## One slide: a little less than an impulse.
const SLIDE_PRICE := 8
const IMPULSE_PRICE := 10
const SMOKE_PRICE := 3
const CROSS_PRICE := 25
const ORTHO_PRICE := 25
const ZONE_PRICE := 15
const MAX_PER_GRENADE := 2
## Of each kind, counting the ones placed and in stock: teleports are kept for the match.
const MAX_PER_TELEPORT := 2
## Slides are used up, and lost at the next spawn, like grenades.
const MAX_SLIDES := 3
## The slide is a move, not something to hold: it has no HeldItems id.
const SLIDE := "slide"

## What price() answers for something the shop doesn't sell.
const NOT_SOLD := -1


## Credits one `item` costs, or NOT_SOLD.
static func price(item: String) -> int:
	match item:
		SLIDE:
			return SLIDE_PRICE
		HeldItems.IMPULSE:
			return IMPULSE_PRICE
		HeldItems.SMOKE:
			return SMOKE_PRICE
		TeleportPiece.CROSS:
			return CROSS_PRICE
		TeleportPiece.ORTHO:
			return ORTHO_PRICE
		TeleportPiece.ZONE:
			return ZONE_PRICE
	return NOT_SOLD


## How many of `item` are bought and waiting for the next spawn.
static func pending_count(pending: Dictionary, item: String) -> int:
	var count: int = pending.get(item, 0)
	return count


## True when no more of `item` can be bought, however many credits are left.
## `kept` is teleport kind -> how many the player has already.
static func is_maxed(pending: Dictionary, item: String, kept: Dictionary = {}) -> bool:
	if item == SLIDE:
		return pending_count(pending, item) >= MAX_SLIDES
	if item in TeleportPiece.KINDS:
		return pending_count(pending, item) + pending_count(kept, item) >= MAX_PER_TELEPORT
	return pending_count(pending, item) >= MAX_PER_GRENADE


static func can_buy(credits: int, pending: Dictionary, item: String, kept: Dictionary = {}) -> bool:
	var cost := price(item)
	return cost != NOT_SOLD and credits >= cost and not is_maxed(pending, item, kept)


## Only what hasn't been spawned with yet can go back.
static func can_refund(pending: Dictionary, item: String) -> bool:
	return price(item) != NOT_SOLD and pending_count(pending, item) > 0
