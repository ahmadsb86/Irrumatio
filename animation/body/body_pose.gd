class_name BodyPose
extends RefCounted

## One pose of the third-person body, as the few things that matter in it: where the
## hips, feet and hands are, and which way everything faces. BodyRig works out the
## joints in between. Plain data.
##
## Everything is in the body's own units (the figure is 1.9 high, feet on 0) and axes:
## X to its left, Y up, Z ahead. Hands are measured from the middle between the
## shoulders and turn with the chest; feet are where the sole touches, in the figure's
## frame. Turns are Euler angles: X leans ahead, Y turns left, Z tips to the right. The
## head's turn is measured from the figure, not the chest, so the eyes stay on their mark
## whatever the shoulders do.

enum Part {
	HIPS,
	HIPS_TURN,
	SPINE_TURN,
	CHEST_TURN,
	HEAD_TURN,
	FOOT_L,
	FOOT_R,
	SOLE_L,
	SOLE_R,
	HAND_L,
	POINTS_L,
	REACHES_L,
	ELBOW_L,
	HAND_R,
	POINTS_R,
	REACHES_R,
	ELBOW_R,
	COUNT,
}

## Each part's place in one flat list, so whole poses can be mixed at once.
var parts := PackedVector3Array()


func _init() -> void:
	parts.resize(Part.COUNT)


func copy() -> BodyPose:
	var other := BodyPose.new()
	other.parts = parts.duplicate()
	return other


## Turns this pose `weight` of the way into `other`.
func mix(other: BodyPose, weight: float) -> void:
	if weight <= 0.0:
		return
	for i in Part.COUNT:
		parts[i] = parts[i].lerp(other.parts[i], weight)


## Sets a hand: where it is, which way the thing in it points, where the arm reaches,
## and which way the elbow sticks out.
func hand(left: bool, at: Vector3, points: Vector3, reaches: Vector3, elbow: Vector3) -> void:
	var first := Part.HAND_L if left else Part.HAND_R
	parts[first] = at
	parts[first + 1] = points.normalized()
	parts[first + 2] = reaches.normalized()
	parts[first + 3] = elbow.normalized()


## The same hand on the other side.
static func mirrored(at: Vector3) -> Vector3:
	return Vector3(-at.x, at.y, at.z)
