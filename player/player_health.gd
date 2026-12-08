class_name PlayerHealth
extends RefCounted

## A player's health, kept on every peer for display but decided by the server
## alone: only player.gd's server code changes it (through take_damage), then
## broadcasts the new value with set_health. Also remembers, on the server,
## where the last knockback started so a slam into a build can be scored.
##
## Tuning knobs (rough targets: 5 plain hits to kill, about 3 with slams):
## MAX_HEALTH, HIT_DAMAGE, SLAM_MAX_DAMAGE, SLAM_FALLOFF_DISTANCE,
## KNOCKBACK_MAX_MULTIPLIER.

const MAX_HEALTH := 100.0
## Seconds between dying (or scoring, or falling) and appearing at spawn.
const RESPAWN_DELAY := 3.0
const HIT_DAMAGE := 20.0
## A punch, once the bat is thrown: weak, so fists lean on slam damage.
const FIST_DAMAGE := 5.0
## Slam damage when the build was right next to the player as the knockback
## started; it falls off linearly to 0 at SLAM_FALLOFF_DISTANCE metres.
const SLAM_MAX_DAMAGE := 26.0
const SLAM_FALLOFF_DISTANCE := 3.0
## Knockback scales from 1x at full health to this at 0 health.
const KNOCKBACK_MAX_MULTIPLIER := 2.0
## A slam only counts this long after the hit, once per hit.
const SLAM_WINDOW := 1.5
## How far (metres) the server's view of the player may be from the build it
## reports slamming into. Generous, because the server's copy lags behind.
const SLAM_CONTACT_REACH := 2.0
## A floor piece is a thin slab whose top is at its cell's y (see floor.gd).
const FLOOR_THICKNESS := 0.1

var current := MAX_HEALTH
# Server only: the last knockback, for scoring a slam.
var _knockback_origin := Vector3.ZERO
var _knockback_at_ms := -1


## How much harder a player at this health is knocked back.
static func knockback_multiplier(health: float) -> float:
	var lost := 1.0 - clampf(health / MAX_HEALTH, 0.0, 1.0)
	return lerpf(1.0, KNOCKBACK_MAX_MULTIPLIER, lost)


## Damage of a melee hit with the bat, or with fists once it is thrown.
static func hit_damage(has_bat: bool) -> float:
	return HIT_DAMAGE if has_bat else FIST_DAMAGE


## Slam damage for a build this far from where the knockback started.
static func slam_damage(distance: float) -> float:
	return SLAM_MAX_DAMAGE * clampf(1.0 - distance / SLAM_FALLOFF_DISTANCE, 0.0, 1.0)


## Server: a knockback starts here; a slam may follow.
func start_knockback(origin: Vector3) -> void:
	_knockback_origin = origin
	_knockback_at_ms = Time.get_ticks_msec()


## Server: damage for a reported slam into the piece at `cell`, or 0 when the
## report doesn't hold up (no recent hit, slam already scored, no such piece,
## or the player isn't near it). Each hit allows one slam.
func slam_damage_for(cell: Vector3, player_pos: Vector3, world: BuildWorld) -> float:
	if _knockback_at_ms < 0 or Time.get_ticks_msec() - _knockback_at_ms > SLAM_WINDOW * 1000.0:
		return 0.0
	cell = BuildWorld.cell_of(cell)
	if not world.has_piece(cell):
		return 0.0
	var box := piece_box(String(world.registry[cell]).split(":")[0], cell)
	if player_pos.distance_to(player_pos.clamp(box.position, box.end)) > SLAM_CONTACT_REACH:
		return 0.0
	_knockback_at_ms = -1  # one slam per hit
	return slam_damage(_knockback_origin.distance_to(_knockback_origin.clamp(box.position, box.end)))


## The space a piece's body fills: a floor's slab, a ramp's whole cell.
static func piece_box(kind: String, cell: Vector3) -> AABB:
	if kind == PlacementRules.FLOOR:
		return AABB(cell + Vector3(-0.5, -FLOOR_THICKNESS, -0.5), Vector3(1.0, FLOOR_THICKNESS, 1.0))
	return PlacementRules.cell_box(kind, cell)


## Server: lose `amount`. Returns true when this kills the player.
func take_damage(amount: float) -> bool:
	current = maxf(current - amount, 0.0)
	return current <= 0.0


func reset() -> void:
	current = MAX_HEALTH
	_knockback_at_ms = -1
