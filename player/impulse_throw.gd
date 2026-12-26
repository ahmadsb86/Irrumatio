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
## Tuning knobs: PER_LIFE, RADIUS, STRENGTH, LIFT, UNDERFOOT.

## Most impulse grenades a player can carry in one life.
const PER_LIFE := 2
## A player whose origin (the centre of its collision capsule) is within this
## many metres of the blast is pushed.
const RADIUS := 1.0
## Push speed (m/s). It carries the whole flight (AirMomentum, which also caps
## the total), so it is far gentler than a bat hit's short shove.
const STRENGTH := 6.0
## Upward share added to the push direction: about a level's worth of lift.
const LIFT := 0.9
## One's own blast this close to the feet (metres, sideways) boosts a run
## instead of pushing away from it.
const UNDERFOOT := 0.4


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


static func is_underfoot(blast: Vector3, origin: Vector3) -> bool:
	return Vector2(origin.x - blast.x, origin.z - blast.z).length() <= UNDERFOOT


## Launch velocity: the same throw strength as the smoke.
static func launch_velocity(direction: Vector3, charge: float) -> Vector3:
	return SmokeThrow.launch_velocity(direction, charge)
