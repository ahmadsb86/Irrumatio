class_name SmokeThrow
extends RefCounted

## Rules for the smoke grenade: how many a player carries, how hard it flies,
## and which grid cell its cloud fills (where it lands, or for a dropped one,
## the cell the player stands in). Pure maths, used by the owning
## peer (charge, count shown) and by the server (launch, checks, cloud cell);
## player.gd does the networking. Never sends RPCs.
##
## Charging, direction and launch-point checks are the bat throw's
## (BatThrow), so both throws feel the same.
##
## Tuning knobs: PER_LIFE, MIN_SPEED, MAX_SPEED, CLOUD_TIME.

## Smokes a player carries; all come back on respawn.
const PER_LIFE := 2
## Launch speed (m/s) for a tap and for a full charge (lighter than the bat's).
const MIN_SPEED := 6.0
const MAX_SPEED := 18.0
## How long a cloud stays (seconds), its pop in and its shrink away included.
const CLOUD_TIME := 8.0
## The cloud is a cube this many cells on a side: centred on the landing
## cell across, and stacked from the landing cell's floor up. It is always
## grid-aligned (no direction), whichever way the grenade flew.
const CLOUD_CELLS := 3
## A dropped smoke fills the cell this point is in, this far (metres) below
## the player's origin: a little above its feet (about 0.375 m down), so a
## player standing on a floor counts as in the cell over that floor.
const FEET_BELOW_ORIGIN := 0.3
## Back off this far (metres) along the flight before picking the landing
## cell, so a grenade that stopped on a wall's face counts as in front of it.
const LAND_BACKOFF := 0.05
## A grid cell's volume spans from its floor (y = cell.y) to the next floor up;
## this nudges a grenade lying right on a floor into the cell above that floor.
const FLOOR_EPSILON := 0.01


## Launch velocity for a throw toward `direction` with this charge. The
## server calls it, so a client can't pick its own speed.
static func launch_velocity(direction: Vector3, charge: float) -> Vector3:
	var speed := lerpf(MIN_SPEED, MAX_SPEED, clampf(charge, 0.0, 1.0))
	return direction.normalized() * speed


## The (lowest) cloud cell for a grenade that stopped at `pos`
## while flying along `velocity`. A cell (x, y, z) is the 1x1x1 space over
## the floor piece at (x, y, z): x and z within half a metre, y up to y + 1.
static func landing_cell(pos: Vector3, velocity: Vector3) -> Vector3:
	var back := pos
	if velocity.length() > 0.01:
		back -= velocity.normalized() * LAND_BACKOFF
	return Vector3(roundf(back.x), floorf(back.y + FLOOR_EPSILON), roundf(back.z))


## The cell a smoke dropped by a player at `origin` (its node position) fills:
## the one its feet are in.
static func standing_cell(origin: Vector3) -> Vector3:
	return landing_cell(origin + Vector3.DOWN * FEET_BELOW_ORIGIN, Vector3.ZERO)


## Every cell the cloud from `base` fills: the CLOUD_CELLS cube centred on
## `base` across (x, z) and rising from `base` up (y).
static func cloud_cells(base: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var reach := floori(CLOUD_CELLS * 0.5)
	for y in CLOUD_CELLS:
		for x in range(-reach, reach + 1):
			for z in range(-reach, reach + 1):
				out.append(base + Vector3(x, y, z))
	return out


## The box the cloud from `base` fills, in world space: whole cells, so its
## faces lie on cell walls.
static func cloud_box(base: Vector3) -> AABB:
	var half := CLOUD_CELLS * 0.5
	return AABB(base - Vector3(half, 0.0, half), Vector3.ONE * CLOUD_CELLS)
