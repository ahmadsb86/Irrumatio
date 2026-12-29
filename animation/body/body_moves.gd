class_name BodyMoves
extends RefCounted

## The third-person body's swings with the bat, and building (BodyClip); fists and throws
## are BodyBlows. The news of a swing arrives together with its hit, so none of them winds
## up: each is in flight on its first frame, at full reach two frames later, and is read
## by its big follow-through. Every one crosses the whole silhouette, to be told apart
## from far away. Data only.

const LIGHT_LENGTH := 0.42
const HEAVY_LENGTH := 0.78
const RIGHT_ELBOW := Vector3(-0.75, -0.55, -0.35)
const RIGHT_ELBOW_UP := Vector3(-0.85, 0.05, -0.5)
## With the arm across the body the elbow hangs: anywhere else it would flip over.
const RIGHT_ELBOW_ACROSS := Vector3(-0.15, -0.9, 0.3)
const ACROSS := 0.1
const LEFT_ELBOW := Vector3(0.8, -0.4, -0.5)


## A light swing: a lunge behind a straight arm, the bat going on past the left side. The
## second of a run comes back the other way, the third is the first one, bigger.
static func stab(nth: int) -> BodyClip:
	return _backhand() if nth == 1 else _lunge(1.18 if nth == 2 else 1.0)


static func _lunge(big: float) -> BodyClip:
	var clip := BodyClip.new()
	clip.key(
		0.0,
		Vector3(0.04, -0.45, 0.0) * big,
		Vector3(0.0, -0.01, 0.0) * big,
		right(-0.44, -0.04, 0.22, Vector3(-0.25, 0.35, 1), Vector3(0.3, 0.0, 0.8)),
		left(0.26, -0.12, 0.4, Vector3(-0.2, 0.2, 1))
	)
	clip.key(
		0.035,
		Vector3(0.2, 0.62, 0.05) * big,
		Vector3(0.0, -0.06, 0.17) * big,
		right(-0.08, 0.02, 0.61, Vector3(0.1, 0.16, 1), Vector3(0.7, -0.2, 0.5)),
		left(0.46, -0.3, -0.12, Vector3(0.3, -0.5, -0.2))
	)
	clip.key(
		0.085,
		Vector3(0.25, 1.0, 0.08) * big,
		Vector3(0.0, -0.08, 0.21) * big,
		right(0.18, 0.02, 0.72, Vector3(0.6, 0.14, 0.8), Vector3(0.85, -0.1, 0.1)),
		left(0.5, -0.2, -0.36, Vector3(0.5, -0.3, -0.5))
	)
	clip.key(
		0.16,
		Vector3(0.23, 0.94, 0.07) * big,
		Vector3(0.0, -0.07, 0.19) * big,
		right(0.21, -0.02, 0.69, Vector3(0.78, 0.12, 0.62), Vector3(0.7, -0.25, -0.2)),
		left(0.5, -0.22, -0.32, Vector3(0.45, -0.35, -0.45))
	)
	clip.key(
		0.28,
		Vector3(0.09, 0.42, 0.0) * big,
		Vector3(0.0, -0.03, 0.06) * big,
		right(-0.22, -0.3, 0.46, Vector3(0.1, 0.8, 0.55), Vector3(0.1, -0.1, 1)),
		left(0.45, -0.38, 0.02, Vector3(0.1, -0.6, 0.5))
	)
	clip.key(
		LIGHT_LENGTH,
		Vector3(0, 0, 0),
		Vector3(0, 0, 0),
		right(-0.46, -0.42, 0.2, Vector3(-0.5, 0.75, 0.1), Vector3(0.0, -0.3, 1)),
		left(0.42, -0.42, 0.16, Vector3(0.05, -0.7, 0.7))
	)
	return clip.smear(0.0, 0.12)


static func _backhand() -> BodyClip:
	var clip := BodyClip.new()
	clip.key(
		0.0,
		Vector3(0.14, 0.7, 0.06),
		Vector3(0.0, -0.04, 0.08),
		right(0.16, -0.08, 0.5, Vector3(0.75, 0.3, 0.6), Vector3(0.6, -0.2, 0.3)),
		left(0.46, -0.28, -0.1, Vector3(0.3, -0.5, -0.2))
	)
	clip.key(
		0.035,
		Vector3(0.16, 0.1, 0.0),
		Vector3(0.0, -0.06, 0.17),
		right(-0.14, 0.04, 0.6, Vector3(0.05, 0.25, 1), Vector3(0.3, -0.5, 0.5)),
		left(0.44, -0.26, 0.12, Vector3(0.2, -0.4, 0.4))
	)
	clip.key(
		0.085,
		Vector3(0.1, -1.25, -0.12),
		Vector3(-0.07, -0.06, 0.18),
		right(-0.68, 0.1, 0.42, Vector3(-0.9, 0.25, 0.4), Vector3(-0.3, -0.3, 0.8)),
		left(0.3, -0.12, 0.42, Vector3(-0.2, 0.1, 1))
	)
	clip.key(
		0.16,
		Vector3(0.08, -1.36, -0.12),
		Vector3(-0.07, -0.06, 0.16),
		right(-0.78, 0.07, 0.2, Vector3(-0.95, 0.3, 0.1), Vector3(-0.65, 0.05, 0.75)),
		left(0.28, -0.14, 0.42, Vector3(-0.2, 0.1, 1))
	)
	clip.key(
		0.28,
		Vector3(0.04, -0.4, 0.0),
		Vector3(0.0, -0.02, 0.05),
		right(-0.52, -0.24, 0.26, Vector3(-0.7, 0.75, 0.0), Vector3(-0.1, -0.1, 1)),
		left(0.38, -0.32, 0.26, Vector3(0.0, -0.4, 0.9))
	)
	clip.key(
		LIGHT_LENGTH,
		Vector3(0, 0, 0),
		Vector3(0, 0, 0),
		right(-0.46, -0.42, 0.2, Vector3(-0.5, 0.75, 0.1), Vector3(0.0, -0.3, 1)),
		left(0.42, -0.42, 0.16, Vector3(0.05, -0.7, 0.7))
	)
	return clip.smear(0.018, 0.13)


## The heavy: the whole body unwinds from high right to low left, and the bat ends wide
## of the left hip, where it shows from every side.
static func cut() -> BodyClip:
	var clip := BodyClip.new()
	clip.key(
		0.0,
		Vector3(0.0, -0.55, 0.16),
		Vector3(0.0, 0.02, 0.02),
		right(-0.46, 0.32, 0.24, Vector3(-0.55, 0.8, 0.35), Vector3(-0.1, 0.5, 0.85), true),
		left(0.2, 0.0, 0.42, Vector3(-0.2, 0.3, 1))
	)
	clip.key(
		0.035,
		Vector3(0.26, 0.4, -0.06),
		Vector3(0.0, -0.08, 0.15),
		right(-0.1, 0.06, 0.6, Vector3(-0.2, 0.3, 1), Vector3(0.3, 0.0, 0.95)),
		left(0.48, -0.22, 0.04, Vector3(0.5, -0.4, 0.3))
	)
	clip.key(
		0.085,
		Vector3(0.38, 1.0, -0.2),
		Vector3(0.02, -0.1, 0.17),
		right(0.28, -0.2, 0.56, Vector3(0.5, -0.1, 0.9), Vector3(0.9, -0.25, 0.2)),
		left(0.52, -0.16, -0.32, Vector3(0.5, -0.3, -0.6))
	)
	clip.key(
		0.15,
		Vector3(0.44, 1.2, -0.26),
		Vector3(0.03, -0.115, 0.15),
		right(0.38, -0.32, 0.44, Vector3(0.5, -0.35, 0.8), Vector3(0.9, -0.35, 0.1)),
		left(0.48, -0.1, -0.42, Vector3(0.4, -0.2, -0.75))
	)
	clip.key(
		0.27,
		Vector3(0.4, 1.12, -0.23),
		Vector3(0.02, -0.1, 0.12),
		right(0.36, -0.35, 0.44, Vector3(0.45, -0.3, 0.85), Vector3(0.9, -0.35, 0.1)),
		left(0.49, -0.15, -0.37, Vector3(0.4, -0.3, -0.65))
	)
	clip.key(
		0.43,
		Vector3(0.24, 0.72, -0.12),
		Vector3(0.01, -0.07, 0.06),
		right(0.18, -0.4, 0.42, Vector3(0.4, 0.4, 0.8), Vector3(0.8, -0.3, 0.3)),
		left(0.48, -0.28, -0.16, Vector3(0.2, -0.5, -0.1))
	)
	clip.key(
		0.56,
		Vector3(0.02, 0.05, 0.0),
		Vector3(0.0, -0.03, 0.0),
		right(-0.34, -0.4, 0.36, Vector3(-0.1, 0.9, 0.4), Vector3(0.1, -0.2, 1)),
		left(0.44, -0.4, 0.1, Vector3(0.05, -0.65, 0.6))
	)
	clip.key(
		0.66,
		Vector3(-0.02, -0.1, 0.0),
		Vector3(0.0, 0.0, -0.01),
		right(-0.5, -0.4, 0.17, Vector3(-0.58, 0.75, -0.05), Vector3(0.0, -0.3, 1)),
		left(0.41, -0.41, 0.19, Vector3(0.05, -0.7, 0.7))
	)
	clip.key(
		HEAVY_LENGTH,
		Vector3(0, 0, 0),
		Vector3(0, 0, 0),
		right(-0.46, -0.42, 0.2, Vector3(-0.5, 0.75, 0.1), Vector3(0.0, -0.3, 1)),
		left(0.42, -0.42, 0.16, Vector3(0.05, -0.7, 0.7))
	)
	clip.give_back = 0.24
	return clip.smear(0.0, 0.2)


## Putting a piece down, or letting something fall: a short press ahead.
static func place() -> BodyClip:
	var clip := BodyClip.new()
	var left := left(0.44, -0.38, 0.04, Vector3(0.1, -0.6, 0.5))
	clip.key(
		0.0,
		Vector3(0, -0.2, 0),
		Vector3.ZERO,
		right(-0.34, -0.06, 0.34, Vector3(0, 0.95, -0.2), Vector3(0, 0.4, 0.9)),
		left
	)
	clip.key(
		0.06,
		Vector3(0.2, 0.4, 0),
		Vector3(0, -0.05, 0.08),
		right(-0.16, -0.14, 0.58, Vector3(0, 0.5, 0.85), Vector3(0.1, -0.2, 1)),
		left
	)
	clip.key(
		0.13,
		Vector3(0.18, 0.36, 0),
		Vector3(0, -0.045, 0.07),
		right(-0.17, -0.16, 0.56, Vector3(0, 0.55, 0.85), Vector3(0.1, -0.2, 1)),
		left
	)
	clip.key(0.34, Vector3.ZERO, Vector3.ZERO, right(-0.36, -0.3, 0.38, Vector3(0, 1, 0.1), Vector3(0, 0, 1)), left)
	return clip


## A right hand for BodyClip.key: where it is, where the bat points, and where the hand
## itself does. The last two must stay well apart, or the wrist flips between two keys.
static func right(
	x: float, y: float, z: float, points: Vector3, reaches: Vector3, high_elbow := false
) -> Array[Vector3]:
	var elbow := RIGHT_ELBOW_UP if high_elbow else RIGHT_ELBOW
	return [Vector3(x, y, z), points, reaches, RIGHT_ELBOW_ACROSS if x > ACROSS else elbow]


# The left hand is empty, so only where it is and reaches matters.
static func left(x: float, y: float, z: float, reaches: Vector3) -> Array[Vector3]:
	return [Vector3(x, y, z), Vector3(-0.3, 0.8, 0.5), reaches, LEFT_ELBOW]


static func mirror(hand: Array[Vector3]) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for part in hand:
		out.append(BodyPose.mirrored(part))
	return out
