class_name HandMoves
extends RefCounted

## Every first-person move as key poses (HandClip), in the view's own frame: metres to
## the right, up and back from the eye; at the hand's depth (about 0.45 m) the screen is
## 0.35 m from middle to top. The hit lands on the click, so a swing has no wind-up: it
## is in full flight on the first frame, passes its mark hard, and spends its time on
## the follow-through and an easy way home.
## Data only, owning peer only.

const LIGHT_LENGTH := AttackRules.LIGHT_COOLDOWN
## A stab eases home a little past its cooldown; the next one cuts in from there.
const STAB_LENGTH := LIGHT_LENGTH + 0.12
const HEAVY_LENGTH := AttackRules.HEAVY_COOLDOWN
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


## The stab, bat levelled at the crosshair as it lands, then past it and a hard pull back.
## Three make a run: from the right, from low on the left, and a deeper one from above.
## Each ends off toward where the next begins, and is only home if none follows.
static func stab(home: HandPose, nth: int) -> HandClip:
	var clip := HandClip.new()
	match nth:
		0:
			clip.key(0.0, _pose(0.335, -0.2, -0.5, Vector3(-0.05, 0.9, -0.4), Vector3(-0.35, 0.2, -0.9)))
			clip.key(0.022, _pose(0.29, -0.175, -0.56, Vector3(0.05, 0.75, -0.65), Vector3(-0.35, 0.1, -0.95)))
			clip.key(LIGHT_CONTACT, _pose(0.17, -0.185, -0.6, Vector3(-0.42, 0.58, -0.72), Vector3(-0.35, 0.15, -0.9)))
			clip.key(0.078, _pose(0.12, -0.19, -0.635, Vector3(-0.62, 0.5, -0.68), Vector3(-0.3, 0.15, -0.9)))
			clip.key(0.125, _pose(0.135, -0.2, -0.6, Vector3(-0.66, 0.58, -0.55), Vector3(-0.3, 0.15, -0.9)))
			clip.key(0.24, _pose(0.21, -0.25, -0.525, Vector3(-0.62, 0.7, -0.4), Vector3(-0.35, 0.2, -0.9)))
			clip.key(0.37, _shifted(home, Vector3(-0.035, -0.02, -0.01), -0.05))
		1:
			clip.key(0.0, _pose(0.24, -0.27, -0.51, Vector3(-0.7, 0.55, -0.45), Vector3(-0.45, 0.1, -0.85)))
			clip.key(0.022, _pose(0.13, -0.245, -0.575, Vector3(-0.8, 0.4, -0.6), Vector3(-0.4, 0.1, -0.9)))
			clip.key(LIGHT_CONTACT, _pose(0.145, -0.18, -0.61, Vector3(-0.4, 0.55, -0.75), Vector3(-0.35, 0.2, -0.9)))
			clip.key(0.078, _pose(0.225, -0.13, -0.63, Vector3(0.14, 0.7, -0.7), Vector3(-0.3, 0.25, -0.9)))
			clip.key(0.125, _pose(0.265, -0.135, -0.59, Vector3(0.22, 0.8, -0.56), Vector3(-0.3, 0.3, -0.9)))
			clip.key(0.24, _pose(0.33, -0.17, -0.52, Vector3(0.04, 0.95, -0.3), Vector3(-0.3, 0.3, -0.9)))
			clip.key(0.37, _shifted(home, Vector3(0.015, 0.03, 0.01), 0.1))
		_:
			clip.key(0.0, _pose(0.31, -0.11, -0.49, Vector3(-0.15, 0.95, -0.1), Vector3(-0.3, 0.3, -0.9)))
			clip.key(0.022, _pose(0.25, -0.1, -0.57, Vector3(-0.18, 0.88, -0.45), Vector3(-0.35, 0.1, -0.95)))
			clip.key(LIGHT_CONTACT, _pose(0.15, -0.17, -0.64, Vector3(-0.38, 0.5, -0.8), Vector3(-0.35, -0.05, -0.9)))
			clip.key(0.082, _pose(0.105, -0.225, -0.68, Vector3(-0.48, 0.28, -0.85), Vector3(-0.35, -0.1, -0.9)))
			clip.key(0.14, _pose(0.12, -0.235, -0.63, Vector3(-0.52, 0.42, -0.75), Vector3(-0.35, 0.0, -0.9)))
			clip.key(0.26, _pose(0.23, -0.275, -0.52, Vector3(-0.5, 0.75, -0.45), Vector3(-0.35, 0.2, -0.9)))
			clip.key(0.38, _shifted(home, Vector3(0.0, -0.02, 0.005), 0.04))
	clip.key(STAB_LENGTH, home)
	# The second turns back on itself as it starts: its smear waits for the way up.
	return clip.smear(0.03, 0.095) if nth == 1 else clip.smear(0.0, 0.11)


## The heavy: a flat-out cut from high right to low left across the whole view.
static func cut(home: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, _pose(0.36, -0.06, -0.44, Vector3(0.35, 0.9, 0.1), Vector3(-0.2, 0.35, -0.9)))
	clip.key(0.03, _pose(0.3, -0.02, -0.52, Vector3(0.6, 0.8, -0.15), Vector3(-0.35, 0.3, -0.9)))
	clip.key(HEAVY_CONTACT, _pose(0.09, -0.12, -0.59, Vector3(-0.25, 0.88, -0.42), Vector3(-0.6, 0.0, -0.8)))
	clip.key(0.12, _pose(-0.12, -0.2, -0.55, Vector3(-0.88, 0.36, -0.25), Vector3(-0.3, 0.0, -0.95)))
	clip.key(0.17, _pose(-0.2, -0.25, -0.5, Vector3(-0.92, -0.38, 0.08), Vector3(-0.1, 0.35, -0.93)))
	clip.key(0.26, _pose(-0.215, -0.265, -0.485, Vector3(-0.97, -0.14, 0.1), Vector3(-0.1, 0.35, -0.93)))
	clip.key(0.38, _pose(-0.09, -0.3, -0.47, Vector3(-0.96, 0.14, -0.1), Vector3(-0.15, 0.25, -0.95)))
	clip.key(0.5, _pose(0.15, -0.3, -0.465, Vector3(-0.75, 0.62, -0.3), Vector3(-0.3, 0.1, -0.9)))
	clip.key(0.61, _shifted(home, Vector3(0.012, -0.008, 0.012), 0.06))
	clip.key(HEAVY_LENGTH - 0.03, home)
	return clip.smear(0.03, 0.21)


## A bare-fisted jab, then (every second one) a hook from the side.
static func punch(home: HandPose, second: bool) -> HandClip:
	var clip := HandClip.new()
	if second:
		clip.key(0.0, _pose(0.34, -0.15, -0.48, Vector3(-0.35, 0.9, 0.0), Vector3(-0.35, 0.1, -0.9)))
		clip.key(0.022, _pose(0.28, -0.1, -0.56, Vector3(-0.2, 0.95, 0.0), Vector3(-0.6, 0.1, -0.8)))
		clip.key(LIGHT_CONTACT, _pose(0.08, -0.085, -0.62, Vector3(-0.1, 1.0, 0.05), Vector3(-0.9, 0.05, -0.45)))
		clip.key(0.1, _pose(-0.03, -0.12, -0.58, Vector3(-0.1, 1.0, 0.1), Vector3(-0.95, -0.05, -0.25)))
		clip.key(0.155, _pose(-0.02, -0.15, -0.55, Vector3(-0.2, 0.95, 0.1), Vector3(-0.9, 0.0, -0.4)))
	else:
		clip.key(0.0, _pose(0.27, -0.17, -0.48, Vector3(-0.8, 0.55, 0.1), Vector3(-0.4, 0.3, -0.85)))
		clip.key(0.022, _pose(0.21, -0.13, -0.55, Vector3(-0.88, 0.45, 0.1), Vector3(-0.5, 0.55, -0.67)))
		clip.key(LIGHT_CONTACT, _pose(0.085, -0.09, -0.6, Vector3(-0.85, 0.5, 0.15), Vector3(-0.52, 0.72, -0.45)))
		clip.key(0.095, _pose(0.068, -0.08, -0.61, Vector3(-0.85, 0.5, 0.15), Vector3(-0.52, 0.74, -0.43)))
		clip.key(0.145, _pose(0.08, -0.09, -0.595, Vector3(-0.85, 0.5, 0.15), Vector3(-0.5, 0.7, -0.5)))
	clip.key(0.24, _pose(0.2, -0.165, -0.54, Vector3(-0.85, 0.45, 0.1), Vector3(-0.28, 0.2, -0.9)))
	clip.key(0.33, _shifted(home, Vector3(0.01, -0.01, 0.014), 0.04))
	clip.key(LIGHT_LENGTH, home)
	return clip


## The heavy punch: an overhand haymaker.
static func haymaker(home: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, _pose(0.36, 0.0, -0.42, Vector3(-0.5, 0.6, 0.6), Vector3(-0.3, 0.55, -0.75)))
	clip.key(0.03, _pose(0.31, 0.06, -0.53, Vector3(-0.7, 0.65, 0.2), Vector3(-0.42, 0.6, -0.68)))
	clip.key(HEAVY_CONTACT, _pose(0.08, -0.05, -0.7, Vector3(-0.85, 0.5, 0.15), Vector3(-0.48, 0.74, -0.48)))
	clip.key(0.12, _pose(-0.09, -0.2, -0.62, Vector3(-0.7, 0.65, 0.25), Vector3(-0.68, 0.52, -0.52)))
	clip.key(0.18, _pose(-0.15, -0.27, -0.54, Vector3(-0.5, 0.8, 0.3), Vector3(-0.85, 0.1, -0.5)))
	clip.key(0.27, _pose(-0.15, -0.285, -0.52, Vector3(-0.5, 0.8, 0.3), Vector3(-0.82, 0.15, -0.55)))
	clip.key(0.48, _pose(0.1, -0.3, -0.48, Vector3(-0.7, 0.65, 0.2), Vector3(-0.55, 0.25, -0.8)))
	clip.key(0.61, _shifted(home, Vector3(0.01, -0.01, 0.014), 0.05))
	clip.key(HEAVY_LENGTH - 0.03, home)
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
	clip.key(0.033, _pose(0.14, 0.0, -0.66, Vector3(-0.4, 0.75, -0.3), Vector3(-0.42, 0.42, -0.8)))
	clip.key(0.085, _pose(-0.03, -0.15, -0.64, Vector3(-0.6, 0.7, -0.1), Vector3(-0.66, 0.36, -0.66)))
	clip.key(0.15, _pose(-0.13, -0.3, -0.53, Vector3(-0.6, 0.7, -0.05), Vector3(-0.78, 0.2, -0.6)))
	clip.key(0.24, _pose(-0.1, -0.42, -0.46, Vector3(-0.65, 0.65, -0.1), Vector3(-0.7, 0.0, -0.7)))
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
