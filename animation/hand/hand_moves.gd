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
const HEAVY_LENGTH := 0.62
## Seconds into a swing at which it meets what it hits.
const LIGHT_CONTACT := 0.05
const HEAVY_CONTACT := 0.075
## A heavy swing: drawn back until HEAVY_BACK, through its arc by HEAVY_END, then held there
## until HEAVY_HOLD, which is what makes it weigh something.
const HEAVY_BACK := 0.035
const HEAVY_END := 0.115
const HEAVY_HOLD := 0.4
## Seconds in which it stops dead: without it the curve carries the arm past its end.
const HEAVY_STOP := 0.012
## How far a heavy swing's grip gives way so that the hand goes on in the arm's own line.
const GRIP_GIVES := 0.7
## How many poses a wipe is made of, and how late its flick comes (1: spread evenly).
const WIPE_POSES := 8
const FLICK_LATE := 1.35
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


## The light swing: the arm stays where it is and rises a little; the wrist tips the bat
## forward, away from the eye, and back.
static func stab(home: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, _tipped(home, Vector3(0.0, 0.004, 0.0), 0.2))
	clip.key(0.025, _tipped(home, Vector3(-0.002, 0.012, -0.004), 0.62))
	clip.key(LIGHT_CONTACT, _tipped(home, Vector3(-0.004, 0.018, -0.008), 1.05))
	clip.key(0.075, _tipped(home, Vector3(-0.004, 0.02, -0.01), 1.2))
	clip.key(0.12, _tipped(home, Vector3(-0.004, 0.019, -0.01), 1.2))
	clip.key(0.22, _tipped(home, Vector3(0.0, 0.004, 0.0), 0.12))
	clip.key(STAB_LENGTH, home)
	return clip.smear(0.0, 0.085)


## The heavy swing: an overarm wipe, like mopping a floor with a towel. The hand is on top
## with the bat hanging under it, drawn back low on the left and close to the eye. The bat's
## tip goes round in one arc, trails behind the hand, and flicks past it at the very end.
## One of two to choose from (TODO: keep the one Haiqa picks).
static func cut(home: HandPose) -> HandClip:
	if OS.get_environment("HEAVY") == "2":
		# Over the top: the arm comes down across from higher up.
		return _wipe(
			home,
			[Vector3(-0.06, -0.04, -0.36), Vector3(0.34, -0.17, -0.55), Vector3(0.02, 0.05, -0.05)],
			[-110.0, 12.0],
			[-45.0, -8.0]
		)
	return _wipe(
		home,
		[Vector3(-0.02, -0.15, -0.34), Vector3(0.38, -0.165, -0.55), Vector3(0.0, 0.02, -0.06)],
		[-115.0, 12.0],
		[-14.0, -8.0]
	)


## A bare-fisted jab: a short straight punch from the guard, elbow still bent at its end.
static func punch(home: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, _pose(0.255, -0.18, -0.475, Vector3(-0.8, 0.55, 0.1), Vector3(-0.35, 0.3, -0.88)))
	clip.key(LIGHT_CONTACT, _pose(0.185, -0.135, -0.535, Vector3(-0.85, 0.5, 0.12), Vector3(-0.42, 0.45, -0.78)))
	clip.key(0.1, _pose(0.183, -0.134, -0.537, Vector3(-0.85, 0.5, 0.12), Vector3(-0.42, 0.45, -0.78)))
	clip.key(0.19, _shifted(home, Vector3(0.004, -0.004, 0.006), 0.02))
	clip.key(0.26, home)
	return clip


## The heavy punch: ahead and a little up, from low near the middle.
static func haymaker(home: HandPose) -> HandClip:
	return _smash(
		home,
		_stiff(0.24, -0.28, -0.36, Vector3(-0.5, 0.8, 0.2)),
		_stiff(0.14, -0.13, -0.5, Vector3(-0.85, 0.5, 0.1)),
		_stiff(0.115, -0.065, -0.52, Vector3(-0.88, 0.45, 0.1))
	)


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


# A swing with the arm as one straight piece: back at once, through, and held at its end.
static func _smash(home: HandPose, back: HandPose, meets: HandPose, end: HandPose) -> HandClip:
	var clip := HandClip.new()
	clip.key(0.0, back)
	clip.key(HEAVY_BACK, back)
	clip.key(HEAVY_CONTACT, meets)
	clip.key(HEAVY_END, end)
	clip.key(HEAVY_END + HEAVY_STOP, end)
	clip.key(HEAVY_HOLD - HEAVY_STOP, end)
	clip.key(HEAVY_HOLD, end)
	clip.key(HEAVY_LENGTH - 0.05, _shifted(home, Vector3(0.004, 0.008, 0.0), 0.02))
	clip.key(HEAVY_LENGTH, home)
	return clip.smear(HEAVY_BACK, HEAVY_END + 0.01)


# A swing whose bat goes round in one arc. `path`: the hand's start, its end, and how far it
# bows out between them. `yaw`, `pitch`: where the bat points at the start and the end, in
# degrees from straight ahead, to the right and up.
static func _wipe(home: HandPose, path: Array[Vector3], yaw: Array[float], pitch: Array[float]) -> HandClip:
	var clip := HandClip.new()
	for i in WIPE_POSES:
		var share := float(i) / (WIPE_POSES - 1)
		var at := path[0].lerp(path[1], share) + path[2] * 4.0 * share * (1.0 - share)
		var round_by := deg_to_rad(lerpf(yaw[0], yaw[1], pow(share, FLICK_LATE)))
		var up := deg_to_rad(lerpf(pitch[0], pitch[1], share))
		var points := Vector3(sin(round_by) * cos(up), sin(up), -cos(round_by) * cos(up))
		var pose := HandPose.make(at, points, Vector3.UP)
		pose.stiff = 1.0
		pose.over = 1.0
		if i == 0:
			clip.key(0.0, pose)
		clip.key(lerpf(HEAVY_BACK, HEAVY_END, share), pose)
		if i == WIPE_POSES - 1:
			clip.key(HEAVY_END + HEAVY_STOP, pose)
			clip.key(HEAVY_HOLD - HEAVY_STOP, pose)
			clip.key(HEAVY_HOLD, pose)
	clip.key(HEAVY_LENGTH - 0.05, _shifted(home, Vector3(0.004, 0.008, 0.0), 0.02))
	clip.key(HEAVY_LENGTH, home)
	return clip.smear(HEAVY_BACK, HEAVY_END + 0.01)


# The hand at rest, moved, with the bat in it tipped forward by `by` radians.
static func _tipped(home: HandPose, shift: Vector3, by: float) -> HandPose:
	var pose := home.swung(Quaternion.IDENTITY, home.at, shift)
	pose.flick = home.turn.inverse() * Quaternion(Vector3.RIGHT, -by) * home.turn
	return pose


# A pose whose wrist is in line with a straight arm; the grip gives a little for that.
static func _stiff(x: float, y: float, z: float, points: Vector3) -> HandPose:
	var at := Vector3(x, y, z)
	var along := (at - HandArm.stiff_shoulder(at)).normalized()
	var held := points.normalized()
	var pose := HandPose.make(at, held - along * held.dot(along) * GRIP_GIVES, along)
	pose.stiff = 1.0
	return pose


# A pose moved, and tipped back (radians) about the view's left-right axis.
static func _shifted(pose: HandPose, shift: Vector3, tip: float) -> HandPose:
	return pose.swung(Quaternion(Vector3.RIGHT, tip), pose.at, shift)
