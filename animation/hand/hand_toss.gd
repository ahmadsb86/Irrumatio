class_name HandToss
extends RefCounted

## What a thing does in the hand as it is taken out: the bat is tossed and caught, the
## build tool spun, a grenade bounced on the palm, the rest turned to face you. Given in
## the hand's own frame. The hand's part is HandMoves.toss and rise.

## The bat's flight in a toss, in seconds of the move (HandMoves.toss), how high it goes,
## how far through it is highest, and how hard it drops back.
const FROM := 0.085
const UNTIL := 0.33
const HEIGHT := 0.2
const APEX := 0.55
const FALL_POWER := 2.2
## It turns slower as it leaves and lands, by this much, so the grip meets the palm.
const EASE := 0.09
## The bat turns about this point of itself, above the grip.
const PIVOT := Vector3(0.0, 0.35, 0.0)
## Everything else is done turning this far through the hand's rise. A grenade leaves the
## palm at BOUNCE_FROM and goes BOUNCE high (its own metres).
const FLOURISH := 0.85
const BOUNCE_FROM := 0.3
const BOUNCE := 0.22


## The tossed bat's place in the hand's own frame: up and down on its own arc while it
## turns once (seen from the left: down, forward, up) about its middle.
static func at(clip: HandClip, time: float) -> Transform3D:
	var air := clampf((time - FROM) / (UNTIL - FROM), 0.0, 1.0)
	if air <= 0.0 or air >= 1.0:
		return Transform3D.IDENTITY
	var let_go := clip.at(FROM)
	var caught := clip.at(UNTIL)
	var turn := Quaternion(Vector3.RIGHT, TAU * (air - EASE * sin(TAU * air))) * let_go.turn.slerp(caught.turn, air)
	var pivot := let_go.transform() * (PIVOT * HandArm.SIZE)
	pivot = pivot.lerp(caught.transform() * (PIVOT * HandArm.SIZE), air)
	pivot += Vector3.UP * _height(air)
	var grip := pivot - turn * (PIVOT * HandArm.SIZE)
	var hand := clip.at(time)
	var back := hand.turn.inverse()
	return Transform3D(Basis(back * turn), back * (grip - hand.at) / HandArm.SIZE)


## Anything but the bat, `share` 0..1 through the hand's rise.
static func flourish(item: String, share: float) -> Transform3D:
	var left := pow(1.0 - clampf(share / FLOURISH, 0.0, 1.0), 2.0)
	if left <= 0.0:
		return Transform3D.IDENTITY
	if item == HeldItems.BUILD:
		return Transform3D(Basis(Vector3.UP, -TAU * left), Vector3.ZERO)
	if item in [HeldItems.SMOKE, HeldItems.IMPULSE]:
		var air := clampf((share - BOUNCE_FROM) / (FLOURISH - BOUNCE_FROM), 0.0, 1.0)
		return Transform3D(Basis(Vector3.RIGHT, -TAU * air), Vector3.UP * BOUNCE * 4.0 * air * (1.0 - air))
	return Transform3D(Basis(Vector3.UP, PI * left), Vector3.ZERO)


static func _height(air: float) -> float:
	if air < APEX:
		var up := 1.0 - air / APEX
		return HEIGHT * (1.0 - up * up)
	return HEIGHT * (1.0 - pow((air - APEX) / (1.0 - APEX), FALL_POWER))
