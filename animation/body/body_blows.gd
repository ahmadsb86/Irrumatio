class_name BodyBlows
extends RefCounted

## The third-person body's bare-handed moves: punches, and drawing back and throwing
## what it holds. Made like the swings in BodyMoves. Data only.


## Bare fists: a straight right, then a straight left, the other fist back at the ribs.
static func punch(second: bool) -> BodyClip:
	var clip := BodyClip.new()
	var guard := _fist(-0.24, -0.1, 0.38, Vector3(0.3, 0.6, 0.7))
	var ribs := _fist(-0.36, -0.28, 0.04, Vector3(0.1, 0.1, 1))
	_blow(clip, second, 0.0, Vector3(0.05, -0.35, 0), 0.02, _fist(-0.34, -0.02, 0.28, Vector3(0.1, 0.1, 1)), guard)
	_blow(clip, second, 0.035, Vector3(0.18, 0.85, 0), 0.17, _fist(-0.08, 0.08, 0.66, Vector3(0.15, 0.1, 1)), ribs)
	_blow(clip, second, 0.08, Vector3(0.24, 1.08, 0), 0.22, _fist(0.0, 0.08, 0.68, Vector3(0.22, 0.06, 1)), ribs)
	_blow(clip, second, 0.15, Vector3(0.2, 0.98, 0), 0.19, _fist(0.0, 0.05, 0.64, Vector3(0.22, 0.04, 1)), ribs)
	_blow(clip, second, 0.27, Vector3(0.05, 0.25, 0), 0.05, _fist(-0.26, -0.16, 0.44, Vector3(0.2, 0.4, 0.9)), guard)
	_blow(clip, second, BodyMoves.LIGHT_LENGTH, Vector3.ZERO, 0.0, guard, guard)
	return clip


# Written for the right fist (`strikes`) with the left at `rests`, mirrored for the left.
static func _blow(
	clip: BodyClip,
	left: bool,
	time: float,
	twist: Vector3,
	lunge: float,
	strikes: Array[Vector3],
	rests: Array[Vector3]
) -> void:
	var shift := Vector3(0.0, -lunge * 0.35, lunge)
	if left:
		clip.key(time, Vector3(twist.x, -twist.y, 0.0), shift, rests, BodyMoves.mirror(strikes))
	else:
		clip.key(time, twist, shift, strikes, BodyMoves.mirror(rests))


static func _fist(x: float, y: float, z: float, reaches: Vector3) -> Array[Vector3]:
	return [Vector3(x, y, z), Vector3(0.75, 0.65, 0.0), reaches, BodyMoves.RIGHT_ELBOW]


## The heavy punch: round from shoulder height, the whole body going into it.
static func haymaker() -> BodyClip:
	var clip := BodyClip.new()
	var back := BodyMoves.left(0.5, -0.24, -0.26, Vector3(0.4, -0.4, -0.4))
	clip.key(
		0.0,
		Vector3(0.0, -0.5, 0.12),
		Vector3(0, 0.0, 0.04),
		BodyMoves.right(-0.6, 0.16, 0.24, Vector3(0.5, 0.8, 0.0), Vector3(0.1, 0.1, 1), true),
		BodyMoves.left(0.24, -0.1, 0.38, Vector3(-0.3, 0.6, 0.7))
	)
	clip.key(
		0.035,
		Vector3(0.28, 0.6, -0.08),
		Vector3(0, -0.09, 0.2),
		BodyMoves.right(-0.14, 0.08, 0.66, Vector3(0.7, 0.7, 0.0), Vector3(0.3, -0.02, 0.95), true),
		back
	)
	clip.key(
		0.085,
		Vector3(0.4, 1.15, -0.18),
		Vector3(0.0, -0.16, 0.24),
		BodyMoves.right(0.18, 0.0, 0.58, Vector3(0.3, 0.9, 0.0), Vector3(0.7, -0.12, 0.7), true),
		back
	)
	clip.key(
		0.16,
		Vector3(0.42, 1.28, -0.2),
		Vector3(0.02, -0.18, 0.22),
		BodyMoves.right(0.32, -0.08, 0.46, Vector3(0.2, 0.95, 0.0), Vector3(0.88, -0.18, 0.44)),
		back
	)
	clip.key(
		0.3,
		Vector3(0.4, 1.32, -0.2),
		Vector3(0.02, -0.17, 0.19),
		BodyMoves.right(0.34, -0.12, 0.42, Vector3(0.2, 0.95, 0.0), Vector3(0.9, -0.2, 0.4)),
		back
	)
	clip.key(
		0.48,
		Vector3(0.12, 0.4, -0.05),
		Vector3(0.0, -0.06, 0.05),
		BodyMoves.right(-0.05, -0.24, 0.48, Vector3(0.5, 0.8, 0.0), Vector3(0.4, 0.1, 0.9)),
		BodyMoves.left(0.42, -0.26, 0.1, Vector3(0.1, 0.0, 0.9))
	)
	clip.key(
		BodyMoves.HEAVY_LENGTH,
		Vector3(0, 0, 0),
		Vector3(0, 0, 0),
		BodyMoves.right(-0.31, -0.16, 0.36, Vector3(0.7, 0.5, -0.4), Vector3(0.12, 0.75, 0.65)),
		BodyMoves.left(0.27, -0.19, 0.42, Vector3(-0.12, 0.7, 0.7))
	)
	clip.give_back = 0.28
	return clip


## Holding a throw back: `far` 0..1 of the way. The other hand aims.
static func draw_back(far: float) -> BodyClip:
	var clip := BodyClip.new()
	clip.key(
		0.0,
		Vector3(0, 0, 0),
		Vector3(0, 0, 0),
		BodyMoves.right(-0.44, -0.2, 0.24, Vector3(-0.3, 0.9, 0.1), Vector3(-0.05, 0.4, 0.9)),
		BodyMoves.left(0.4, -0.3, 0.26, Vector3(0.05, -0.2, 1))
	)
	clip.key(
		0.5,
		Vector3(-0.12, -0.55, 0.1),
		Vector3(0.0, -0.03, -0.05),
		BodyMoves.right(-0.62, 0.16, 0.02, Vector3(-0.3, 0.8, -0.4), Vector3(-0.4, 0.85, 0.2), true),
		BodyMoves.left(0.24, -0.02, 0.5, Vector3(-0.1, 0.1, 1))
	)
	clip.key(
		1.0,
		Vector3(-0.3, -0.95, 0.2),
		Vector3(0.0, -0.06, -0.13),
		BodyMoves.right(-0.64, 0.3, -0.2, Vector3(-0.25, 0.4, -0.9), Vector3(-0.45, 0.85, -0.2), true),
		BodyMoves.left(0.2, 0.02, 0.56, Vector3(-0.1, 0.1, 1))
	)
	clip.give_back = 0.0001
	clip.length = far
	return clip


## The throw: the arm is already over and ahead as it lets go, then down across the body.
static func throw() -> BodyClip:
	var clip := BodyClip.new()
	clip.key(
		0.0,
		Vector3(0.05, -0.1, 0.04),
		Vector3(0, 0.0, 0.08),
		BodyMoves.right(-0.4, 0.34, 0.42, Vector3(-0.1, 0.8, 0.5), Vector3(-0.05, 0.5, 0.85), true),
		BodyMoves.left(0.4, -0.12, 0.3, Vector3(0.1, -0.2, 0.8))
	)
	clip.key(
		0.035,
		Vector3(0.34, 0.6, -0.08),
		Vector3(0, -0.07, 0.19),
		BodyMoves.right(-0.18, 0.14, 0.66, Vector3(0.0, 0.5, 0.9), Vector3(0.1, 0.0, 1), true),
		BodyMoves.left(0.5, -0.24, -0.06, Vector3(0.3, -0.5, 0.0))
	)
	clip.key(
		0.1,
		Vector3(0.6, 1.05, -0.18),
		Vector3(0, -0.14, 0.22),
		BodyMoves.right(0.14, -0.22, 0.56, Vector3(0.3, 0.3, 0.9), Vector3(0.5, -0.45, 0.75)),
		BodyMoves.left(0.5, -0.2, -0.32, Vector3(0.3, -0.4, -0.5))
	)
	clip.key(
		0.22,
		Vector3(0.56, 1.05, -0.17),
		Vector3(0, -0.13, 0.18),
		BodyMoves.right(0.22, -0.34, 0.44, Vector3(0.4, 0.3, 0.8), Vector3(0.6, -0.5, 0.6)),
		BodyMoves.left(0.49, -0.22, -0.3, Vector3(0.3, -0.45, -0.4))
	)
	clip.key(
		0.38,
		Vector3(0.2, 0.4, -0.05),
		Vector3(0, -0.06, 0.06),
		BodyMoves.right(-0.12, -0.34, 0.46, Vector3(0.5, 0.6, 0.2), Vector3(0.3, 0.0, 0.95)),
		BodyMoves.left(0.42, -0.3, 0.12, Vector3(0.1, 0.0, 0.9))
	)
	clip.key(
		0.56,
		Vector3(0, 0, 0),
		Vector3(0, 0, 0),
		BodyMoves.right(-0.31, -0.16, 0.36, Vector3(0.7, 0.5, -0.4), Vector3(0.12, 0.75, 0.65)),
		BodyMoves.left(0.27, -0.19, 0.42, Vector3(-0.12, 0.7, 0.7))
	)
	clip.give_back = 0.2
	return clip
