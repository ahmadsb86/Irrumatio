class_name ImpulseThrow
extends RefCounted

## Rules for the impulse grenade: how many a player carries and how hard its
## blast pushes. It flies exactly like the smoke grenade (SmokeThrow's launch
## speeds, BatThrow's charge and checks). Its blast deals no damage and doesn't
## stun; it pushes every player whose body is within RADIUS straight away
## from it, the thrower and teammates included. Pure maths, used by the owning
## peer (count shown, the HUD's blue arc) and by the server (the pushes);
## player.gd does the networking. Never sends RPCs.
##
## Tuning knobs: PER_LIFE, RADIUS, STRENGTH, LIFT.

## Impulse grenades a player carries; all come back on respawn.
const PER_LIFE := 2
## A player whose origin (the centre of its collision capsule) is within this
## many metres of the blast is pushed.
const RADIUS := 1.0
## Push speed (m/s): well over a full bat hit. It was twice one, but the speed
## now lasts the whole flight (AirMomentum), so less carries much further.
const STRENGTH := MeleeHitArea.KNOCKBACK_STRENGTH * 1.6
## Upward share added to the push direction, so it lifts as well.
const LIFT := 0.6


## The push for a player at `origin` from a blast at `blast`, or ZERO when out
## of reach. Always full strength inside RADIUS, away from the blast (and up).
static func push_for(blast: Vector3, origin: Vector3) -> Vector3:
	var offset := origin - blast
	if offset.length() > RADIUS:
		return Vector3.ZERO
	var away := Vector3(offset.x, 0.0, offset.z)
	if away.length() < 0.05:
		away = Vector3.ZERO  # right on top of it: straight up
	else:
		away = away.normalized()
	return (away + Vector3.UP * LIFT).normalized() * STRENGTH


## Launch velocity: the same throw strength as the smoke.
static func launch_velocity(direction: Vector3, charge: float) -> Vector3:
	return SmokeThrow.launch_velocity(direction, charge)
