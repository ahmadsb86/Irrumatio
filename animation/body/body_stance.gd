class_name BodyStance
extends RefCounted

## What the third-person body does between its moves: standing, running, in the air,
## sliding, dazed. Each fills in a BodyPose; BodyMotion mixes them. Feet on the ground
## are BodyGait's. Pure maths.

const PART := BodyPose.Part
const RIGHT_ELBOW := Vector3(-0.7, -0.6, -0.45)
const LEFT_ELBOW := Vector3(0.75, -0.5, -0.5)
## Speed (units a second) of a full run.
const RUN_SPEED := 9.3
## The hips sink this much so the knees have some bend: standing, and running.
const SINK := 0.05
const RUN_SINK := 0.075
const BOUNCE := 0.08
const BREATH_RATE := 1.9
## The furthest the hips turn toward where the feet go.
const FACING_MOST := 1.0
## Past this the body runs backward instead of turning further.
const BACKWARD := 1.85


## Standing with `item` in hand (HeldItems), `armed` when it isn't bare fists.
static func stand(pose: BodyPose, armed: bool, item: String, clock: float) -> void:
	var breath := sin(clock * BREATH_RATE)
	var shift := sin(clock * BREATH_RATE * 0.37)
	var p := pose.parts
	p[PART.HIPS] = Vector3(shift * 0.018, -SINK - breath * 0.006, 0.0)
	p[PART.HIPS_TURN] = Vector3(0.02, -0.22, shift * -0.02)
	p[PART.SPINE_TURN] = Vector3(0.03 - breath * 0.012, 0.05, shift * 0.02)
	p[PART.CHEST_TURN] = Vector3(0.03 - breath * 0.02, 0.05, 0.0)
	p[PART.HEAD_TURN] = Vector3(breath * 0.008, 0.0, shift * 0.02)
	pose.parts = p
	_hold(pose, armed, item)
	pose.parts[PART.HAND_R].y += breath * 0.012
	pose.parts[PART.HAND_L].y += sin(clock * BREATH_RATE - 0.5) * 0.012


## Running with the gait at `phase`, its feet down for `down` of the cycle.
static func run(pose: BodyPose, gait: BodyGait, velocity: Vector3, facing: float, armed: bool, item: String) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	var hard := clampf(speed / RUN_SPEED, 0.0, 1.3)
	var way := Vector3(velocity.x, 0.0, velocity.z) / maxf(speed, 0.001)
	# 1 when the left foot is furthest ahead, -1 when the right one is.
	var stride := cos((gait.phase - 0.02) * TAU)
	var ahead := way.dot(Basis(Vector3.UP, facing) * Vector3.BACK)
	# Lowest in the middle of each foot's time on the ground, highest between.
	var bounce := -cos((gait.phase - gait.down * 0.5) * 2.0 * TAU)
	var late_bounce := -cos((gait.phase - gait.down * 0.5 - 0.07) * 2.0 * TAU)
	var side := sin((gait.phase - gait.down * 0.5 + 0.25) * TAU)
	pose.parts[PART.HIPS] = Vector3(side * 0.02, -RUN_SINK + bounce * BOUNCE * hard, 0.0)
	pose.parts[PART.HIPS_TURN] = Vector3(0.06 * ahead, facing - 0.24 * stride * ahead * hard, side * -0.07 * hard)
	var back := -facing * 0.75
	pose.parts[PART.SPINE_TURN] = Vector3(0.05, back * 0.5 + 0.22 * stride * hard, side * 0.05 * hard)
	pose.parts[PART.CHEST_TURN] = Vector3(0.04 + late_bounce * 0.025, back * 0.5 + 0.26 * stride * hard, side * 0.04)
	pose.parts[PART.HEAD_TURN] = Vector3(late_bounce * -0.035 * hard, 0.0, side * 0.03 * hard)
	_hold(pose, armed, item)
	_trail_bat(pose, armed, item)
	var held := pose.copy()
	_swing_arm(pose, true, -stride * ahead * hard)
	_swing_arm(pose, false, stride * ahead * hard)
	if armed:
		# What is held keeps its place, and only nods along.
		for i in 4:
			pose.parts[PART.HAND_R + i] = pose.parts[PART.HAND_R + i].lerp(held.parts[PART.HAND_R + i], 0.72)
	for hand: PART in [PART.HAND_L, PART.HAND_R]:
		pose.parts[hand].y += late_bounce * -0.03 * hard


## In the air. `rise` is 1 going up fast, 0 at the top, -1 falling fast; `lead` is the
## side (0 left, 1 right) whose knee is up.
static func air(pose: BodyPose, rise: float, velocity: Vector3, lead: int, armed: bool, item: String) -> void:
	var up := smoothstep(0.0, 1.0, maxf(rise, 0.0))
	var fall := smoothstep(0.0, 1.0, maxf(-rise, 0.0))
	var top := 1.0 - up - fall
	var speed := Vector2(velocity.x, velocity.z).length()
	var way := Vector3(velocity.x, 0.0, velocity.z) / maxf(speed, 0.001) * clampf(speed / RUN_SPEED, 0.15, 1.0)
	var tail := 1 - lead
	pose.parts[PART.HIPS] = Vector3(0.0, -0.02 * up + 0.02 * top - 0.05 * fall, 0.0)
	pose.parts[PART.HIPS_TURN] = Vector3(-0.05 * up + 0.12 * top, 0.12 * (1.0 if lead == 1 else -1.0), 0.0)
	pose.parts[PART.SPINE_TURN] = Vector3(-0.14 * up + 0.24 * top - 0.02 * fall, 0.0, 0.0)
	pose.parts[PART.CHEST_TURN] = Vector3(-0.14 * up + 0.16 * top + 0.0 * fall, 0.0, 0.0)
	pose.parts[PART.HEAD_TURN] = Vector3(-0.12 * up + 0.24 * fall, 0.0, 0.0)
	_foot(
		pose,
		lead,
		way * (0.26 * up + 0.24 * top + 0.32 * fall),
		0.34 * up + 0.42 * top + 0.1 * fall,
		0.1 * top - 0.3 * fall
	)
	_foot(
		pose,
		tail,
		way * -(0.42 * up + 0.2 * top - 0.12 * fall),
		0.06 * up + 0.38 * top + 0.12 * fall,
		0.95 * up + 0.6 * top + 0.25 * fall
	)
	_hold(pose, armed, item)
	_trail_bat(pose, armed, item)
	var held := pose.copy()
	# Arms: thrown up going up, floating out, still high coming down.
	for left: bool in [true, false]:
		var out := 1.0 if left else -1.0
		var at := Vector3(0.42, 0.12, 0.3) * up + Vector3(0.56, 0.0, 0.1) * top + Vector3(0.6, 0.22, 0.04) * fall
		var reaches := Vector3(0.3, 0.75, 0.55) * up + Vector3(0.9, 0.1, 0.4) * top + Vector3(0.75, 0.6, 0.2) * fall
		var points := Vector3(0.0, 0.4, 0.9)
		if armed and not left:
			# The bat well out of the face.
			at += Vector3(0.12, -0.2, 0.0)
			points = Vector3(-0.75, 0.5, -0.25)
		at.x *= out
		reaches.x *= out
		pose.hand(left, at, points, reaches, LEFT_ELBOW if left else RIGHT_ELBOW)
	if armed:
		for i in 4:
			pose.parts[PART.HAND_R + i] = pose.parts[PART.HAND_R + i].lerp(held.parts[PART.HAND_R + i], 0.3)


## Sliding along `velocity`, leaning back on one hand with a leg out in front.
static func slide(pose: BodyPose, velocity: Vector3, armed: bool, item: String) -> void:
	var way := Vector3(velocity.x, 0.0, velocity.z).normalized()
	var yaw := atan2(way.x, way.z)
	var turned := Basis(Vector3.UP, yaw)
	pose.parts[PART.HIPS] = Vector3(0.0, -0.33, 0.0) - way * 0.16
	pose.parts[PART.HIPS_TURN] = Vector3(-0.5, clampf(yaw, -FACING_MOST, FACING_MOST), 0.12)
	pose.parts[PART.SPINE_TURN] = Vector3(0.05, -pose.parts[PART.HIPS_TURN].y * 0.4, 0.05)
	pose.parts[PART.CHEST_TURN] = Vector3(0.2, -pose.parts[PART.HIPS_TURN].y * 0.4 + 0.25, 0.05)
	pose.parts[PART.HEAD_TURN] = Vector3(-0.05, 0.0, -0.08)
	pose.parts[PART.FOOT_R] = turned * Vector3(-0.1, 0.05, 0.4)
	pose.parts[PART.SOLE_R] = Vector3(-0.75, yaw, 0.0)
	pose.parts[PART.FOOT_L] = turned * Vector3(0.19, 0.0, -0.02)
	pose.parts[PART.SOLE_L] = Vector3(0.15, yaw + 0.3, 0.0)
	_hold(pose, armed, item)
	pose.hand(true, Vector3(0.46, -0.5, -0.26), Vector3(0.2, 0.3, 0.9), Vector3(0.4, -0.9, -0.3), LEFT_ELBOW)
	pose.hand(false, Vector3(-0.58, -0.22, -0.04), Vector3(-0.6, 0.5, -0.6), Vector3(-0.6, -0.2, 0.7), RIGHT_ELBOW)


## Which way the hips turn when running along `velocity`: toward it, or, running
## backward, away from it.
static func facing_for(velocity: Vector3) -> float:
	if Vector2(velocity.x, velocity.z).length() < BodyGait.STAND_SPEED:
		return 0.0
	var yaw := atan2(velocity.x, velocity.z)
	if absf(yaw) > BACKWARD:
		yaw = angle_difference(PI, yaw)
	return clampf(yaw, -FACING_MOST, FACING_MOST)


static func _foot(pose: BodyPose, side: int, along: Vector3, height: float, roll: float) -> void:
	var out := 0.13 if side == 0 else -0.13
	pose.parts[PART.FOOT_L + side] = Vector3(out, height, 0.0) + along
	pose.parts[PART.SOLE_L + side] = Vector3(roll, 0.0, 0.0)


# The arms at rest around what is held.
static func _hold(pose: BodyPose, armed: bool, item: String) -> void:
	if not armed:
		pose.hand(false, Vector3(-0.31, -0.16, 0.36), Vector3(0.7, 0.5, -0.4), Vector3(0.12, 0.75, 0.65), RIGHT_ELBOW)
		pose.hand(true, Vector3(0.27, -0.19, 0.42), Vector3(-0.7, 0.5, -0.4), Vector3(-0.12, 0.7, 0.7), LEFT_ELBOW)
		return
	pose.hand(true, Vector3(0.42, -0.42, 0.12), Vector3(-0.3, 0.3, 0.9), Vector3(0.05, -0.75, 0.6), LEFT_ELBOW)
	if item == HeldItems.BAT:
		pose.hand(false, Vector3(-0.46, -0.42, 0.2), Vector3(-0.5, 0.75, 0.1), Vector3(0.0, -0.3, 1.0), RIGHT_ELBOW)
	else:
		pose.hand(false, Vector3(-0.36, -0.28, 0.36), Vector3(0.0, 1.0, 0.1), Vector3(0.05, 0.0, 1.0), RIGHT_ELBOW)


# On the move the bat trails behind the hip, out of the face and ready to come round.
static func _trail_bat(pose: BodyPose, armed: bool, item: String) -> void:
	if armed and item == HeldItems.BAT:
		pose.hand(false, Vector3(-0.47, -0.4, 0.06), Vector3(-0.5, 0.5, -0.7), Vector3(-0.15, -0.6, 0.75), RIGHT_ELBOW)


# A bare arm in the run: `forward` 1 is all the way ahead, -1 behind. The hand travels
# on an arc, bent up in front of the chest and trailing past the hip behind.
static func _swing_arm(pose: BodyPose, left: bool, forward: float) -> void:
	var ahead := clampf(forward, -1.0, 1.0) * 0.5 + 0.5
	var at := Vector3(0.42, -0.42, -0.24).lerp(Vector3(0.2, -0.13, 0.4), ahead)
	at += Vector3(0.05, -0.12, 0.0) * sin(PI * ahead)
	var reaches := Vector3(0.1, -0.85, -0.1).lerp(Vector3(-0.35, 0.65, 0.7), ahead)
	reaches += Vector3(0.0, 0.0, 0.6) * sin(PI * ahead)
	var points := Vector3(-0.2, 0.3, 1.0).lerp(Vector3(-0.3, 0.8, -0.4), ahead)
	var elbow := Vector3(0.6, -0.25, -0.8)
	if not left:
		at = BodyPose.mirrored(at)
		reaches = BodyPose.mirrored(reaches)
		points = BodyPose.mirrored(points)
		elbow = BodyPose.mirrored(elbow)
	pose.hand(left, at, points, reaches, elbow)


## The hand down behind the hip, 0..1 of the way.
static func put_away(pose: BodyPose, there: float) -> void:
	pose.parts[PART.HAND_R] = pose.parts[PART.HAND_R].lerp(Vector3(-0.42, -0.6, -0.14), there)
	pose.parts[PART.REACHES_R] = pose.parts[PART.REACHES_R].lerp(Vector3(0.0, -0.9, -0.35), there)
