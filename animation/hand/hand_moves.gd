class_name HandMoves
extends RefCounted

## Every first-person move as key poses (HandClip), in the view's own frame: metres to
## the right, up and back from the eye; at the hand's depth (about 0.45 m) the screen is
## 0.35 m from middle to top. The hit lands on the click, so a swing has no wind-up: it
## is in full flight on the first frame, stops dead just past its mark, and snaps home.
## The hand stays near its rest: wrist and forearm swing, the arm never stretches out.
## One move for each kind of swing.
## Data only, owning peer only.

## Swings are home well before their cooldowns end, so the hand waits, not the player.
const STAB_LENGTH := 0.3
const HEAVY_LENGTH := 0.46
## Seconds into a swing at which it meets what it hits.
const LIGHT_CONTACT := 0.05
const HEAVY_CONTACT := 0.075
## What the whole arm swings about when it comes and goes.
const SHOULDER := Vector3(0.3, -0.45, -0.2)


## How the hand rests with this in it.
static func rest(item: String, has_bat: bool) -> HandPose:
	if item == HeldItems.BAT:
		if has_bat:
			return HandPose.make(Vector3(0.335, -0.235, -0.46), Vector3(-0.34, 0.86, -0.3), Vector3(-0.35, 0.25, -0.9))
		return HandPose.make(Vector3(0.27, -0.2, -0.46), Vector3(-0.75, 0.55, 0.1), Vector3(-0.3, 0.3, -0.9))
	if item == HeldItems.BUILD:
		return HandPose.make(Vector3(0.32, -0.215, -0.45), Vector3(-0.3, 0.9, 0.15), Vector3(-0.35, 0.2, -0.9))
	return HandPose.make(Vector3(0.33, -0.23, -0.46), Vector3(-0.277, 0.75, 0.6), Vector3(-0.266, 0.54, -0.8))


## The light swing: a table tennis forehand, cut short. The elbow stays put and the
## wrist flicks the bat from the right across the crosshair, stops dead, and comes home.
static func stab(home: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, _pose(0.33, -0.205, -0.475, Vector3(0.1, 0.88, -0.45), Vector3(-0.3, 0.2, -0.9)))
	clip.key(0.025, _pose(0.295, -0.185, -0.5, Vector3(0.12, 0.75, -0.65), Vector3(-0.35, 0.15, -0.9)))
	clip.key(LIGHT_CONTACT, _pose(0.235, -0.18, -0.515, Vector3(-0.42, 0.62, -0.66), Vector3(-0.45, 0.1, -0.88)))
	clip.key(0.075, _pose(0.205, -0.185, -0.51, Vector3(-0.78, 0.5, -0.42), Vector3(-0.45, 0.1, -0.88)))
	clip.key(0.12, _pose(0.203, -0.187, -0.508, Vector3(-0.8, 0.5, -0.4), Vector3(-0.45, 0.1, -0.88)))
	clip.key(0.22, _shifted(home, Vector3(-0.012, -0.006, -0.004), -0.03))
	clip.key(STAB_LENGTH, home)
	return clip.smear(0.015, 0.085)


## The heavy swing: a table tennis backhand smash. The bat is across the body two frames
## after the click, whips out to the right through the crosshair, and stops dead there.
static func cut(home: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, _pose(0.21, -0.215, -0.475, Vector3(-0.75, 0.6, -0.25), Vector3(-0.55, 0.1, -0.8)))
	clip.key(0.03, _pose(0.135, -0.2, -0.495, Vector3(-0.88, 0.42, -0.35), Vector3(-0.6, 0.1, -0.75)))
	clip.key(HEAVY_CONTACT, _pose(0.175, -0.165, -0.525, Vector3(-0.22, 0.72, -0.68), Vector3(-0.5, 0.15, -0.85)))
	clip.key(0.105, _pose(0.265, -0.135, -0.52, Vector3(0.55, 0.68, -0.48), Vector3(-0.2, 0.2, -0.95)))
	clip.key(0.135, _pose(0.31, -0.125, -0.505, Vector3(0.84, 0.5, -0.22), Vector3(-0.05, 0.25, -0.95)))
	clip.key(0.23, _pose(0.313, -0.128, -0.5, Vector3(0.83, 0.52, -0.2), Vector3(-0.05, 0.25, -0.95)))
	clip.key(0.37, _shifted(home, Vector3(0.006, 0.01, 0.0), 0.03))
	clip.key(HEAVY_LENGTH, home)
	return clip.smear(0.035, 0.145)


## A bare-fisted jab: a short straight punch from the guard, elbow still bent at its end.
static func punch(home: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, _pose(0.255, -0.18, -0.475, Vector3(-0.8, 0.55, 0.1), Vector3(-0.35, 0.3, -0.88)))
	clip.key(LIGHT_CONTACT, _pose(0.185, -0.135, -0.535, Vector3(-0.85, 0.5, 0.12), Vector3(-0.42, 0.45, -0.78)))
	clip.key(0.1, _pose(0.183, -0.134, -0.537, Vector3(-0.85, 0.5, 0.12), Vector3(-0.42, 0.45, -0.78)))
	clip.key(0.19, _shifted(home, Vector3(0.004, -0.004, 0.006), 0.02))
	clip.key(0.26, home)
	return clip


## The heavy punch: a short hook, the forearm turning in from the right in one piece.
static func haymaker(home: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, _pose(0.32, -0.15, -0.45, Vector3(-0.5, 0.8, 0.2), Vector3(-0.25, 0.3, -0.9)))
	clip.key(0.03, _pose(0.29, -0.12, -0.5, Vector3(-0.5, 0.82, 0.15), Vector3(-0.45, 0.3, -0.84)))
	clip.key(HEAVY_CONTACT, _pose(0.15, -0.12, -0.555, Vector3(-0.45, 0.88, 0.1), Vector3(-0.75, 0.3, -0.6)))
	clip.key(0.11, _pose(0.09, -0.135, -0.54, Vector3(-0.4, 0.9, 0.1), Vector3(-0.85, 0.25, -0.5)))
	clip.key(0.2, _pose(0.092, -0.138, -0.537, Vector3(-0.4, 0.9, 0.1), Vector3(-0.85, 0.25, -0.5)))
	clip.key(0.36, _shifted(home, Vector3(-0.006, -0.008, 0.0), 0.0))
	clip.key(HEAVY_LENGTH, home)
	return clip


## Drawn back over the shoulder, `far` 0..1 of the way (a throw being charged).
static func drawn(home: HandPose, far: float) -> HandPose:
	var clip := HandClip.new()
	clip.key(0.0, home)
	clip.key(0.45, _pose(0.37, -0.14, -0.43, Vector3(-0.12, 0.97, 0.12), Vector3(-0.2, 0.4, -0.88)))
	clip.key(1.0, _pose(0.345, -0.015, -0.42, Vector3(0.02, 0.88, 0.42), Vector3(-0.2, 0.55, -0.8)))
	return clip.at(far)


## The throw: the arm whips over and lets go at once, then falls away across the body.
static func throw(home: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, _pose(0.29, 0.03, -0.52, Vector3(-0.1, 0.95, 0.1), Vector3(-0.25, 0.4, -0.88)))
	clip.key(0.033, _pose(0.16, -0.02, -0.58, Vector3(-0.4, 0.75, -0.3), Vector3(-0.42, 0.42, -0.8)))
	clip.key(0.085, _pose(0.03, -0.14, -0.57, Vector3(-0.6, 0.7, -0.1), Vector3(-0.66, 0.36, -0.66)))
	clip.key(0.15, _pose(-0.04, -0.29, -0.51, Vector3(-0.6, 0.7, -0.05), Vector3(-0.78, 0.2, -0.6)))
	clip.key(0.24, _pose(-0.03, -0.41, -0.46, Vector3(-0.65, 0.65, -0.1), Vector3(-0.7, 0.0, -0.7)))
	# Round below the picture, and straight up into the guard.
	clip.key(0.33, _shifted(home, Vector3(0.03, -0.26, 0.02), 0.3))
	clip.key(0.47, _shifted(home, Vector3(0.0, 0.014, -0.006), -0.05))
	clip.key(0.64, home)
	return clip


## Lets something fall at your feet: the hand dips and opens.
static func drop(home: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, home)
	clip.key(0.07, _pose(0.22, -0.2, -0.52, Vector3(-0.5, 0.6, -0.5), Vector3(-0.4, 0.0, -0.9)))
	clip.key(0.14, _pose(0.17, -0.27, -0.52, Vector3(-0.7, 0.3, -0.65), Vector3(-0.4, -0.6, -0.65)))
	clip.key(0.22, _pose(0.18, -0.29, -0.5, Vector3(-0.7, 0.35, -0.6), Vector3(-0.4, -0.5, -0.7)))
	clip.key(0.42, home)
	return clip


## Puts a piece down: a short firm press toward the crosshair.
static func place(home: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, home)
	clip.key(0.05, _pose(0.235, -0.15, -0.55, Vector3(-0.45, 0.8, -0.4), Vector3(-0.4, 0.1, -0.9)))
	clip.key(0.1, _pose(0.21, -0.185, -0.575, Vector3(-0.55, 0.55, -0.75), Vector3(-0.4, -0.15, -0.9)))
	clip.key(0.15, _pose(0.225, -0.19, -0.56, Vector3(-0.52, 0.6, -0.65), Vector3(-0.4, -0.1, -0.9)))
	clip.key(0.27, _shifted(home, Vector3(0.006, -0.008, 0.01), 0.04))
	clip.key(0.35, home)
	return clip


## Out of sight below, where one thing is swapped for another.
static func below(home: HandPose) -> HandPose:
	return home.swung(Quaternion(Vector3.RIGHT, -0.6), SHOULDER, Vector3(0.04, -0.19, 0.05))


## Up into view with something new, rolled in and swung upright, past its rest and back.
static func rise(home: HandPose, length: float) -> HandClip:
	var clip := HandClip.new()
	var rolled := Quaternion(Vector3(0.7, 0.0, 0.7).normalized(), -0.5)
	clip.key(0.0, home.swung(rolled, SHOULDER, Vector3(0.03, -0.12, 0.04)))
	clip.key(length * 0.36, home.swung(Quaternion(Vector3.RIGHT, 0.1), SHOULDER, Vector3(-0.014, 0.004, 0.0)))
	clip.key(length * 0.66, home.swung(Quaternion(Vector3.RIGHT, -0.03), SHOULDER, Vector3(0.002, -0.006, 0.0)))
	clip.key(length, home)
	return clip


## Up with the bat: the hand dips, flicks it off, sinks, reaches up to meet it and gives
## under its weight (HandToss has the bat's own flight).
static func toss(home: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, _shifted(home, Vector3(0.02, -0.15, 0.04), 0.2))
	clip.key(0.045, _shifted(home, Vector3(0.0, -0.045, 0.0), 0.06))
	clip.key(HandToss.FROM, _shifted(home, Vector3(-0.004, 0.028, -0.006), -0.18))
	clip.key(0.17, _shifted(home, Vector3(0.006, -0.03, 0.0), 0.06))
	clip.key(0.27, _shifted(home, Vector3(0.012, 0.004, 0.0), 0.05))
	clip.key(HandToss.UNTIL, _shifted(home, Vector3(0.008, 0.012, 0.0), 0.03))
	clip.key(HandToss.UNTIL + 0.05, _shifted(home, Vector3(0.004, -0.045, 0.006), 0.17))
	clip.key(HandToss.UNTIL + 0.13, _shifted(home, Vector3(0.0, 0.006, 0.0), -0.04))
	clip.key(HandToss.UNTIL + 0.22, home)
	return clip


static func _pose(x: float, y: float, z: float, points: Vector3, reaches: Vector3) -> HandPose:
	return HandPose.make(Vector3(x, y, z), points, reaches)


# A pose moved, and tipped back (radians) about the view's left-right axis.
static func _shifted(pose: HandPose, shift: Vector3, tip: float) -> HandPose:
	return pose.swung(Quaternion(Vector3.RIGHT, tip), pose.at, shift)
