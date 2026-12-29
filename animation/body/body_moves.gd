class_name BodyMoves
extends RefCounted

## The third-person body's moves (BodyClip): swings, punches, throws, building. The news
## of a swing arrives together with its hit, so none of them winds up: each starts drawn
## back, strikes within a few frames, and is read by its big follow-through. Every one
## crosses the whole silhouette, to be told apart from far away. Data only.

const LIGHT_LENGTH := 0.42
const HEAVY_LENGTH := 0.78
const RIGHT_ELBOW := Vector3(-0.75, -0.55, -0.35)
const RIGHT_ELBOW_UP := Vector3(-0.85, 0.05, -0.5)
const LEFT_ELBOW := Vector3(0.8, -0.4, -0.5)


## The stab: a lunge behind a straight arm; every second one from lower, the other way.
static func stab(second: bool) -> BodyClip:
	var clip := BodyClip.new()
	var side := -1.0 if second else 1.0
	var low := 0.16 if second else 0.0
	clip.key(
		0.0,
		Vector3(-0.08, -0.75, 0.0),
		Vector3(0.0, 0.0, -0.06),
		_right(-0.42, -0.12 - low, -0.02, Vector3(-0.1, 0.25, 1), Vector3(0.1, 0.1, 1)),
		_left(0.24, -0.12, 0.42, Vector3(-0.2, 0.2, 1))
	)
	clip.key(
		0.05,
		Vector3(0.2, 0.7, 0.05 * side),
		Vector3(0.0, -0.06, 0.17),
		_right(-0.06, 0.0, 0.6, Vector3(0.1, 0.16, 1), Vector3(0.25, 0.05, 1)),
		_left(0.44, -0.34, -0.2, Vector3(0.2, -0.6, -0.2))
	)
	clip.key(
		0.09,
		Vector3(0.24, 0.86, 0.07 * side),
		Vector3(0.0, -0.075, 0.2),
		_right(0.02, 0.02, 0.61, Vector3(0.16, 0.2, 1), Vector3(0.32, 0.05, 1)),
		_left(0.46, -0.3, -0.3, Vector3(0.3, -0.5, -0.4))
	)
	clip.key(
		0.16,
		Vector3(0.21, 0.78, 0.06 * side),
		Vector3(0.0, -0.065, 0.18),
		_right(0.0, -0.01, 0.6, Vector3(0.12, 0.3, 1), Vector3(0.3, 0.05, 1)),
		_left(0.47, -0.32, -0.26, Vector3(0.3, -0.5, -0.3))
	)
	clip.key(
		0.28,
		Vector3(0.06, 0.15, 0.0),
		Vector3(0.0, -0.02, 0.05),
		_right(-0.3, -0.28, 0.42, Vector3(-0.05, 0.75, 0.6), Vector3(0.1, -0.05, 1)),
		_left(0.44, -0.38, 0.05, Vector3(0.1, -0.6, 0.5))
	)
	clip.key(
		LIGHT_LENGTH,
		Vector3.ZERO,
		Vector3.ZERO,
		_right(-0.4, -0.36, 0.3, Vector3(-0.15, 0.9, 0.3), Vector3(0.05, -0.15, 1)),
		_left(0.42, -0.42, 0.16, Vector3(0.05, -0.7, 0.7))
	)
	return clip.smear(0.015, 0.12)


## The heavy: the whole body unwinds from high right to low left.
static func cut() -> BodyClip:
	var clip := BodyClip.new()
	clip.key(
		0.0,
		Vector3(-0.3, -1.15, 0.25),
		Vector3(0.0, 0.05, -0.1),
		_right(-0.46, 0.36, -0.06, Vector3(-0.35, 0.75, -0.6), Vector3(-0.3, 0.9, 0.1), true),
		_left(0.12, 0.05, 0.46, Vector3(-0.4, 0.3, 1))
	)
	clip.key(
		0.04,
		Vector3(-0.1, -0.55, 0.12),
		Vector3(0.0, 0.03, 0.0),
		_right(-0.44, 0.3, 0.26, Vector3(-0.75, 0.75, 0.1), Vector3(-0.1, 0.6, 0.8), true),
		_left(0.3, -0.1, 0.36, Vector3(0.1, 0.2, 1))
	)
	clip.key(
		0.08,
		Vector3(0.26, 0.45, -0.08),
		Vector3(0.0, -0.08, 0.13),
		_right(-0.06, 0.0, 0.58, Vector3(-0.35, 0.25, 1), Vector3(0.45, 0.0, 0.9)),
		_left(0.5, -0.24, 0.02, Vector3(0.5, -0.4, 0.3))
	)
	clip.key(
		0.13,
		Vector3(0.36, 0.95, -0.2),
		Vector3(0.02, -0.14, 0.14),
		_right(0.36, -0.26, 0.36, Vector3(0.95, -0.15, 0.3), Vector3(0.85, -0.35, 0.4)),
		_left(0.5, -0.2, -0.3, Vector3(0.5, -0.3, -0.6))
	)
	clip.key(
		0.2,
		Vector3(0.4, 1.12, -0.24),
		Vector3(0.03, -0.16, 0.12),
		_right(0.42, -0.36, 0.24, Vector3(0.85, -0.35, -0.3), Vector3(0.9, -0.45, 0.2)),
		_left(0.47, -0.16, -0.38, Vector3(0.4, -0.3, -0.7))
	)
	clip.key(
		0.34,
		Vector3(0.34, 1.02, -0.2),
		Vector3(0.02, -0.14, 0.1),
		_right(0.4, -0.38, 0.25, Vector3(0.88, -0.3, -0.2), Vector3(0.9, -0.45, 0.2)),
		_left(0.48, -0.2, -0.34, Vector3(0.4, -0.35, -0.6))
	)
	clip.key(
		0.54,
		Vector3(0.1, 0.4, -0.04),
		Vector3(0.0, -0.05, 0.03),
		_right(-0.05, -0.4, 0.44, Vector3(0.45, 0.65, 0.5), Vector3(0.45, -0.2, 0.9)),
		_left(0.46, -0.36, 0.0, Vector3(0.1, -0.6, 0.4))
	)
	clip.key(
		HEAVY_LENGTH,
		Vector3.ZERO,
		Vector3.ZERO,
		_right(-0.4, -0.36, 0.3, Vector3(-0.15, 0.9, 0.3), Vector3(0.05, -0.15, 1)),
		_left(0.42, -0.42, 0.16, Vector3(0.05, -0.7, 0.7))
	)
	clip.give_back = 0.24
	return clip.smear(0.03, 0.24)


## Bare fists: a straight right, then a left hook.
static func punch(second: bool) -> BodyClip:
	var clip := BodyClip.new()
	var away := -1.0 if second else 1.0
	var guard := Vector3(-0.2, -0.1, 0.36)
	# Written for the right fist; the left one throws it mirrored, rounder.
	var wide := 0.2 if second else 0.0
	var keys: Array[Array] = [
		[0.0, Vector3(-0.06, -0.8, 0.0), Vector3(0, 0, -0.05), Vector3(-0.38 - wide, -0.1, 0.02), Vector3(0.1, 0.1, 1)],
		[
			0.05,
			Vector3(0.16, 0.75, 0.0),
			Vector3(0, -0.05, 0.16),
			Vector3(-0.04, 0.03, 0.62),
			Vector3(0.2 + wide * 3.0, 0, 1)
		],
		[
			0.09,
			Vector3(0.2, 0.92, 0.0),
			Vector3(0, -0.06, 0.18),
			Vector3(0.05 + wide, 0.04, 0.61),
			Vector3(0.3 + wide * 4.0, 0, 1)
		],
		[
			0.16,
			Vector3(0.17, 0.82, 0.0),
			Vector3(0, -0.05, 0.16),
			Vector3(0.03 + wide, 0.0, 0.58),
			Vector3(0.3 + wide * 3.0, 0, 1)
		],
		[LIGHT_LENGTH, Vector3.ZERO, Vector3.ZERO, Vector3(-0.26, -0.18, 0.4), Vector3(0.3, 0.5, 0.8)],
	]
	for one in keys:
		var twist := one[1] as Vector3
		var at := one[3] as Vector3
		var reaches := one[4] as Vector3
		var fist: Array[Vector3] = [at, Vector3(0.75, 0.65, 0.0), reaches, RIGHT_ELBOW]
		var other: Array[Vector3] = [guard, Vector3(0.6, 0.8, 0.0), Vector3(0.3, 0.6, 0.7), RIGHT_ELBOW]
		if second:
			clip.key(one[0] as float, Vector3(twist.x, twist.y * away, 0.0), one[2] as Vector3, other, _mirror(fist))
		else:
			clip.key(one[0] as float, twist, one[2] as Vector3, fist, _mirror(other))
	return clip


## The heavy punch: overhand, falling into it.
static func haymaker() -> BodyClip:
	var clip := BodyClip.new()
	var guard := _left(0.22, -0.1, 0.36, Vector3(-0.3, 0.6, 0.7))
	var back := _left(0.5, -0.24, -0.26, Vector3(0.4, -0.4, -0.4))
	clip.key(
		0.0,
		Vector3(-0.35, -1.0, 0.2),
		Vector3(0, 0.05, -0.1),
		_right(-0.44, 0.34, -0.14, Vector3(0.6, 0.6, -0.4), Vector3(0, 0.9, 0.3), true),
		guard
	)
	clip.key(
		0.04,
		Vector3(-0.1, -0.35, 0.1),
		Vector3(0, 0.04, 0.04),
		_right(-0.36, 0.4, 0.26, Vector3(0.7, 0.6, 0.2), Vector3(0, 0.3, 1), true),
		guard
	)
	clip.key(
		0.08,
		Vector3(0.4, 0.55, -0.1),
		Vector3(0, -0.1, 0.18),
		_right(-0.04, 0.02, 0.6, Vector3(0.85, 0.3, 0.4), Vector3(0.3, -0.35, 0.95)),
		back
	)
	clip.key(
		0.14,
		Vector3(0.62, 1.05, -0.2),
		Vector3(0.0, -0.18, 0.2),
		_right(0.22, -0.4, 0.42, Vector3(0.8, 0.0, 0.5), Vector3(0.6, -0.7, 0.45)),
		back
	)
	clip.key(
		0.34,
		Vector3(0.55, 0.95, -0.18),
		Vector3(0.0, -0.16, 0.16),
		_right(0.2, -0.42, 0.4, Vector3(0.8, 0.1, 0.5), Vector3(0.6, -0.7, 0.45)),
		back
	)
	clip.key(
		HEAVY_LENGTH,
		Vector3.ZERO,
		Vector3.ZERO,
		_right(-0.26, -0.18, 0.4, Vector3(0.6, 0.8, 0.0), Vector3(0.3, 0.5, 0.8)),
		_left(0.24, -0.2, 0.36, Vector3(-0.3, 0.5, 0.8))
	)
	clip.give_back = 0.28
	return clip


## Holding a throw back: `far` 0..1 of the way. The other hand aims.
static func draw_back(far: float) -> BodyClip:
	var clip := BodyClip.new()
	clip.key(
		0.0,
		Vector3.ZERO,
		Vector3.ZERO,
		_right(-0.4, -0.2, 0.26, Vector3(-0.1, 0.95, 0.1), Vector3(-0.05, 0.4, 0.9)),
		_left(0.4, -0.3, 0.26, Vector3(0.05, -0.2, 1))
	)
	clip.key(
		0.5,
		Vector3(-0.12, -0.55, 0.1),
		Vector3(0.0, -0.03, -0.05),
		_right(-0.5, 0.2, 0.02, Vector3(-0.1, 0.8, -0.5), Vector3(-0.2, 0.9, 0.2), true),
		_left(0.24, -0.02, 0.5, Vector3(-0.1, 0.1, 1))
	)
	clip.key(
		1.0,
		Vector3(-0.3, -0.95, 0.2),
		Vector3(0.0, -0.05, -0.11),
		_right(-0.48, 0.34, -0.2, Vector3(0.0, 0.25, -1), Vector3(-0.2, 0.9, -0.3), true),
		_left(0.2, -0.04, 0.54, Vector3(-0.1, 0.1, 1))
	)
	clip.give_back = 0.0001
	clip.length = far
	return clip


## The throw: the draw let go, over the shoulder and down across the body.
static func throw() -> BodyClip:
	var clip := BodyClip.new()
	clip.key(
		0.0,
		Vector3(-0.2, -0.55, 0.12),
		Vector3(0, 0.03, 0.0),
		_right(-0.42, 0.42, 0.1, Vector3(-0.1, 0.8, -0.4), Vector3(-0.1, 0.8, 0.5), true),
		_left(0.26, 0.0, 0.46, Vector3(-0.1, 0.1, 1))
	)
	clip.key(
		0.05,
		Vector3(0.28, 0.45, -0.05),
		Vector3(0, -0.05, 0.16),
		_right(-0.14, 0.2, 0.58, Vector3(0.0, 0.6, 0.8), Vector3(0.1, 0.1, 1), true),
		_left(0.48, -0.26, 0.04, Vector3(0.3, -0.5, 0.1))
	)
	clip.key(
		0.12,
		Vector3(0.6, 1.0, -0.18),
		Vector3(0, -0.13, 0.19),
		_right(0.2, -0.3, 0.48, Vector3(0.4, -0.1, 0.9), Vector3(0.5, -0.75, 0.5)),
		_left(0.48, -0.22, -0.3, Vector3(0.3, -0.4, -0.5))
	)
	clip.key(
		0.26,
		Vector3(0.52, 0.95, -0.16),
		Vector3(0, -0.12, 0.16),
		_right(0.22, -0.42, 0.36, Vector3(0.5, -0.1, 0.8), Vector3(0.5, -0.8, 0.4)),
		_left(0.48, -0.24, -0.28, Vector3(0.3, -0.45, -0.4))
	)
	clip.key(
		0.6,
		Vector3.ZERO,
		Vector3.ZERO,
		_right(-0.36, -0.36, 0.3, Vector3(0.1, 0.9, 0.3), Vector3(0.05, -0.15, 1)),
		_left(0.42, -0.42, 0.16, Vector3(0.05, -0.7, 0.7))
	)
	clip.give_back = 0.26
	return clip


## Putting a piece down, or letting something fall: a short press ahead.
static func place() -> BodyClip:
	var clip := BodyClip.new()
	var left := _left(0.44, -0.38, 0.04, Vector3(0.1, -0.6, 0.5))
	clip.key(
		0.0,
		Vector3(0, -0.2, 0),
		Vector3.ZERO,
		_right(-0.34, -0.06, 0.34, Vector3(0, 0.95, -0.2), Vector3(0, 0.4, 0.9)),
		left
	)
	clip.key(
		0.06,
		Vector3(0.2, 0.4, 0),
		Vector3(0, -0.05, 0.08),
		_right(-0.16, -0.14, 0.58, Vector3(0, 0.5, 0.85), Vector3(0.1, -0.2, 1)),
		left
	)
	clip.key(
		0.13,
		Vector3(0.18, 0.36, 0),
		Vector3(0, -0.045, 0.07),
		_right(-0.17, -0.16, 0.56, Vector3(0, 0.55, 0.85), Vector3(0.1, -0.2, 1)),
		left
	)
	clip.key(0.34, Vector3.ZERO, Vector3.ZERO, _right(-0.36, -0.3, 0.38, Vector3(0, 1, 0.1), Vector3(0, 0, 1)), left)
	return clip


static func _right(
	x: float, y: float, z: float, points: Vector3, reaches: Vector3, high_elbow := false
) -> Array[Vector3]:
	return [Vector3(x, y, z), points, reaches, RIGHT_ELBOW_UP if high_elbow else RIGHT_ELBOW]


# The left hand is empty, so only where it is and reaches matters.
static func _left(x: float, y: float, z: float, reaches: Vector3) -> Array[Vector3]:
	return [Vector3(x, y, z), Vector3(-0.3, 0.8, 0.5), reaches, LEFT_ELBOW]


static func _mirror(hand: Array[Vector3]) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for part in hand:
		out.append(BodyPose.mirrored(part))
	return out
