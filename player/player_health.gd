class_name PlayerHealth
extends RefCounted

## A player's health, kept on every peer for display but decided by the server
## alone: only player.gd's server code changes it (through take_damage), then
## broadcasts the new value with set_health. Slams are scored at the hit itself
## (SlamRule).
##
## Tuning knobs (rough targets: 5 plain hits to kill, about 3 with slams):
## MAX_HEALTH, HIT_DAMAGE, SlamRule.SLAM_DAMAGE, KNOCKBACK_MAX_MULTIPLIER.

const MAX_HEALTH := 100.0
## Seconds between dying (or scoring, or falling) and appearing at spawn.
const RESPAWN_DELAY := 3.0
const HIT_DAMAGE := 20.0
## A punch, once the bat is thrown: weak, so fists lean on slam damage.
const FIST_DAMAGE := 5.0
## Knockback scales from 1x at full health to this at 0 health.
const KNOCKBACK_MAX_MULTIPLIER := 2.0

var current := MAX_HEALTH


## How much harder a player at this health is knocked back.
static func knockback_multiplier(health: float) -> float:
	var lost := 1.0 - clampf(health / MAX_HEALTH, 0.0, 1.0)
	return lerpf(1.0, KNOCKBACK_MAX_MULTIPLIER, lost)


## Damage of a melee hit with the bat, or with fists once it is thrown.
static func hit_damage(has_bat: bool) -> float:
	return HIT_DAMAGE if has_bat else FIST_DAMAGE


## Retired: slams used to be reported by the hit player's client after the
## fact. The server now scores them when the hit lands (SlamRule), so a report
## is worth nothing. Kept only because player.gd's report_slam RPC still calls
## it; removing that RPC is a networking change waiting for approval.
func slam_damage_for(_cell: Vector3, _player_pos: Vector3, _world: BuildWorld) -> float:
	return 0.0


## Server: lose `amount`. Returns true when this kills the player.
func take_damage(amount: float) -> bool:
	current = maxf(current - amount, 0.0)
	return current <= 0.0


func reset() -> void:
	current = MAX_HEALTH
