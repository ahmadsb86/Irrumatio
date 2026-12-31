class_name ReplayClock
extends RefCounted

## The clock the rules with a time in milliseconds read (buffered swings, a build
## waiting for the server, the server's heavy rate). In play it is the real clock.
## In a replay it counts physics ticks, so a replay gives the same answer every
## time and at any speed. Local only; no networking.

## The replay's tick, set by ReplayDriver; negative while nothing is replayed.
static var tick := -1


static func now_ms() -> int:
	if tick < 0:
		return Time.get_ticks_msec()
	@warning_ignore("integer_division")
	return tick * 1000 / Engine.physics_ticks_per_second
