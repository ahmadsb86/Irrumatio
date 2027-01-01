class_name MatchRules
extends RefCounted

## The match's numbers and pure rules: capturing, how flags are touched and
## where a dropped one comes to rest, what mints pay and what a build costs. No scene access and no
## networking; the server applies them (PlayerMatchNet), the HUD reads them.

## Captures that win a match.
const CAPTURES_TO_WIN := 5
## Seconds everyone waits (buying) before a match starts; `buy_time` is the one in force.
const BUY_TIME := 10.0
## Seconds the winner is shown before the next match's buying time.
const WIN_TIME := 4.0
## Seconds a dropped flag lies before it goes home by itself.
const FLAG_RETURN_TIME := 15.0
## Each held mint pays every player of its team this many credits, this often. MINT_PAY is
## the number to tune: MINT_PAY_TIME also times the bricks.
const MINT_PAY := 3
const MINT_PAY_TIME := 5.0 / 0.75
## Bricks pay for builds and nothing else, credits only for the shop. Everyone starts
## a match with this many, and each held mint pays this many beside its credits.
const START_BRICKS := 50
const MINT_BRICKS := 1
## ...but only with every second payment a player gets (Haiqa, 2027-01-01: half the builds).
const PAYS_PER_BRICK := 2
## Bricks one floor or ramp costs in each BUILD_PRICE_STEP seconds of a match, and
## what breaking one pays then. The last price stays: more than mints pay in
## minutes, so from there on a new build is paid for by breaking one.
const BUILD_PRICES: Array[int] = [1, 1, 1, 2, 3, 4, 6, 10, 16, 30, 60, 100]
const BUILD_PRICE_STEP := 60.0
## A player this close (metres, flat) to a flag or its home floor touches it...
const TOUCH_RADIUS := 0.6
## ...with its body's centre between these heights over the ground there.
const TOUCH_BELOW := -0.2
const TOUCH_ABOVE := 1.0
const TEAMS := 2
const NO_TEAM := -1

## The buying time in force. 0 for now; put BUY_TIME
## here to turn it back on. Dev runs set their own.
static var buy_time := 0.0
## Seconds everyone waits after a capture: none, only a death has a wait. Dev runs set their own.
static var capture_wait := 0.0


## What a build costs, and breaking one pays, this many seconds into a match.
static func build_price(seconds: float) -> int:
	return BUILD_PRICES[clampi(int(seconds / BUILD_PRICE_STEP), 0, BUILD_PRICES.size() - 1)]


static func other_team(team: int) -> int:
	return TEAMS - 1 - team


## The middle of where a team's flag stands (SeedLayout.flag_cells): the top of its spawn
## floor, which is also where that team brings the other flag.
static func flag_home(team: int) -> Vector3:
	return SeedLayout.team_spawn_cell(team)


## True when a body centred at `body` touches a team's flag at home, on any of its floors.
static func touches_home_flag(body: Vector3, team: int) -> bool:
	for cell in SeedLayout.flag_cells(team):
		if touches(body, cell):
			return true
	return false


## True when a body centred at `body` touches a flag standing on `ground`.
static func touches(body: Vector3, ground: Vector3) -> bool:
	var offset := body - ground
	var flat := Vector2(offset.x, offset.z).length()
	return flat <= TOUCH_RADIUS and offset.y >= TOUCH_BELOW and offset.y <= TOUCH_ABOVE


## Where a flag let go at `from` comes to rest: straight down on the highest
## piece under it (its cell's centre line), or Vector3.INF over the void.
static func resting_place(from: Vector3, registry: Dictionary) -> Vector3:
	var cell := from.round()
	for y in range(ceili(from.y), SeedLayout.LINE_Y - 1, -1):
		var at := Vector3(cell.x, y, cell.z)
		if not registry.has(at):
			continue
		if String(registry[at]).begins_with(PlacementRules.RAMP):
			if at.y - 1.0 <= from.y:  # its key is its high end; from anywhere on it, to its middle
				return at + Vector3.DOWN * 0.5
		elif at.y <= from.y:
			return at
	return Vector3.INF
