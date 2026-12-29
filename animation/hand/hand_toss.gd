class_name HandToss
extends RefCounted

## The bat tossed and caught when it is taken out: its flight, seen from the hand that
## threw it. The hand's own part is HandMoves.toss.

## The bat's flight in a toss, in seconds of the move (HandMoves.toss), how high it goes,
## how far through it is highest, and how hard it drops back.
const FROM := 0.085
const UNTIL := 0.285
const HEIGHT := 0.2
const APEX := 0.55
const FALL_POWER := 2.6
## The bat turns about this point of itself, above the grip.
const PIVOT := Vector3(0.0, 0.35, 0.0)


## The tossed bat's place in the hand's own frame: up and down on its own arc while it
## turns once (seen from the left: down, forward, up) about its middle.
static func at(clip: HandClip, time: float) -> Transform3D:
	var air := clampf((time - FROM) / (UNTIL - FROM), 0.0, 1.0)
	if air <= 0.0 or air >= 1.0:
		return Transform3D.IDENTITY
	var let_go := clip.at(FROM)
	var caught := clip.at(UNTIL)
	var turn := Quaternion(Vector3.RIGHT, TAU * air) * let_go.turn.slerp(caught.turn, air)
	var pivot := let_go.transform() * (PIVOT * HandArm.SIZE)
	pivot = pivot.lerp(caught.transform() * (PIVOT * HandArm.SIZE), air)
	pivot += Vector3.UP * _height(air)
	var grip := pivot - turn * (PIVOT * HandArm.SIZE)
	var hand := clip.at(time)
	var back := hand.turn.inverse()
	return Transform3D(Basis(back * turn), back * (grip - hand.at) / HandArm.SIZE)


static func _height(air: float) -> float:
	if air < APEX:
		var up := 1.0 - air / APEX
		return HEIGHT * (1.0 - up * up)
	return HEIGHT * (1.0 - pow((air - APEX) / (1.0 - APEX), FALL_POWER))
