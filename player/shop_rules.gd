class_name ShopRules
extends RefCounted

## Prices and limits of the between-lives shop, and the maths both the server
## (which decides) and the buy screen (which only shows it) use. Pure functions
## on a plain loadout: credits, whether the bat is owned, and `pending`
## (item id -> how many were bought but not yet spawned with). No networking.

## All provisional: tune here, nowhere else.
const START_CREDITS := 40
const BAT_PRICE := 20
const IMPULSE_PRICE := 10
const SMOKE_PRICE := 5
const MAX_PER_GRENADE := 2
## The bat is kept once bought, so there is never a second one to buy.
const MAX_BATS := 1

## What price() answers for something the shop doesn't sell.
const NOT_SOLD := -1


## Credits one `item` costs, or NOT_SOLD.
static func price(item: String) -> int:
	match item:
		HeldItems.BAT:
			return BAT_PRICE
		HeldItems.IMPULSE:
			return IMPULSE_PRICE
		HeldItems.SMOKE:
			return SMOKE_PRICE
	return NOT_SOLD


## How many of `item` are bought and waiting for the next spawn.
static func pending_count(pending: Dictionary, item: String) -> int:
	var count: int = pending.get(item, 0)
	return count


## True when no more of `item` can be bought, however many credits are left.
static func is_maxed(owns_bat: bool, pending: Dictionary, item: String) -> bool:
	if item == HeldItems.BAT:
		return owns_bat or pending_count(pending, item) >= MAX_BATS
	return pending_count(pending, item) >= MAX_PER_GRENADE


static func can_buy(credits: int, owns_bat: bool, pending: Dictionary, item: String) -> bool:
	var cost := price(item)
	return cost != NOT_SOLD and credits >= cost and not is_maxed(owns_bat, pending, item)


## Only what hasn't been spawned with yet can go back.
static func can_refund(pending: Dictionary, item: String) -> bool:
	return price(item) != NOT_SOLD and pending_count(pending, item) > 0
