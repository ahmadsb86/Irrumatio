class_name BodyGait
extends RefCounted

## The legs. A foot on the ground stays on its very spot in the world until it leaves,
## whichever way the body goes; in the air it swings to where it will be needed next.
## Running, that makes a cycle paced by the speed; standing, a foot steps only when the
## body has moved or turned away from it. So nothing ever slides, and starts, stops and
## turns look after themselves. Works in the figure's units (see BodyPose).

const PART := BodyPose.Part
## Below this speed (units a second) the body stands.
const STAND_SPEED := 0.9
## Whole cycles (two steps) a second: standing start, for each unit a second, and at most.
const PACE := 1.7
const PACE_GAIN := 0.12
const PACE_MOST := 3.5
## How far ahead of the hips a foot lands, and it leaves as far behind.
const REACH := 0.23
## Running, the feet land and leave this much further ahead than that.
const LEAD := 0.07
## The knee comes this much higher as the foot swings through.
const KNEE := 0.07
## The most of a cycle one foot spends down (a walk).
const DOWN_MOST := 0.58
const HALF_WIDTH := 0.15
const RUN_WIDTH := 0.09
## Flying between steps the legs spread this much further than where they land.
const SPREAD := 0.15
const KICK := 0.27
const KICK_WALK := 0.09
## Going sideways the feet stay lower, under the turned hips, by this share.
const CROSS_LOW := 0.4
## Swinging the arms the legs kick up less, by this share, and uphill by this one.
const CALM := 0.45
const CLIMB_LOW := 0.7
const TOE_OFF := 1.15
const HEEL_FIRST := -0.35
## A standing foot steps when its spot is this far off, or turned this much.
const STEP_FAR := 0.13
const STEP_TURN := 0.6
const STEP_TIME := 0.14
const STEP_HEIGHT := 0.09
## Standing feet: a little apart, one ahead, toes out.
const STANCE: Array[Vector3] = [Vector3(0.19, 0.0, 0.09), Vector3(-0.2, 0.0, -0.09)]
const STANCE_YAW: Array[float] = [0.2, -0.45]
## A spot this far away belongs to the past (a teleport, a late packet).
const LOST := 0.6
## A foot that comes down this far from where it was drawn last had its step cut short.
const STEP_CUT := 0.14

## 0..1, where in the cycle the left foot's landing is 0 and the right one's 0.5.
var phase := 0.0
## How much of a cycle each foot is down.
var down := 0.5
var moving := false
## Set for one tick when a foot comes down.
var landed := -1
## Set for one tick when a foot goes on from elsewhere than where it was drawn: breaking
## into a run, stopping in mid step, a step cut short. The pose has to be carried over.
var broke := false
## 0..1, how much of the body is taken up by a swing.
var busy := 0.0
## 0..1, running uphill: the ground comes up to meet the foot, so it needs no lift.
var climb := 0.0
## Tells how high the ground is under a spot in the world: (Vector3) -> float.
var ground: Callable
var _planted: Array[bool] = [true, true]
var _spots: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _yaws: Array[float] = [0.0, 0.0]
## Where a swinging foot left the ground (figure's frame) and how far through it is.
var _lifts: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _lift_yaws: Array[float] = [0.0, 0.0]
var _swing: Array[float] = [0.0, 0.0]
var _drawn: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]


## Puts both feet down under the body, as after a jump or a respawn. `lead`: the foot
## that lands first when it runs on.
func plant(frame: Transform3D, lead := 0) -> void:
	phase = 0.0 if lead == 0 else 0.5
	for side in 2:
		_put_down(side, frame, STANCE[side], STANCE_YAW[side])


## `frame` is the figure's place in the world, `velocity` its speed in its own frame,
## `facing` the way its hips are turned.
func tick(delta: float, frame: Transform3D, velocity: Vector3, facing: float) -> void:
	landed = -1
	broke = false
	var flat := Vector3(velocity.x, 0.0, velocity.z)
	var speed := flat.length()
	var was_moving := moving
	moving = speed > STAND_SPEED
	if not moving:
		broke = was_moving and not (_planted[0] and _planted[1])
		_stand(delta, frame, was_moving)
		return
	var way := flat / speed
	for side in 2:
		if _planted[side] and (frame.affine_inverse() * _spots[side]).length() > LOST:
			_put_down(side, frame, STANCE[side], STANCE_YAW[side])
	if not was_moving:
		_set_off(frame, way)
		broke = true
	var pace := minf(PACE + PACE_GAIN * speed, PACE_MOST)
	down = minf(2.0 * REACH * pace / speed, DOWN_MOST)
	phase = fposmod(phase + pace * delta, 1.0)
	var reach := down * speed / pace * 0.5
	for side in 2:
		var own := fposmod(phase + side * 0.5, 1.0)
		if own < down:
			if not _planted[side]:
				_put_down(
					side, frame, _landing(side, way, facing, _lead(speed) + reach * (1.0 - 2.0 * own / down)), facing
				)
				landed = side
				if (frame.affine_inverse() * _spots[side]).distance_to(_drawn[side]) > STEP_CUT:
					broke = true
			_swing[side] = 0.0
		else:
			if _planted[side]:
				_lift(side, frame)
			_swing[side] = (own - down) / (1.0 - down)


## Writes the feet into `pose`.
func draw(pose: BodyPose, frame: Transform3D, velocity: Vector3, facing: float) -> void:
	var flat := Vector3(velocity.x, 0.0, velocity.z)
	var speed := flat.length()
	var way := flat / speed if speed > 0.001 else Vector3.BACK
	# Running off to the side or back, the toes don't lead: roll them less.
	var ahead := maxf(way.dot(Basis(Vector3.UP, facing) * Vector3.BACK), 0.0)
	var into := frame.affine_inverse()
	var body_yaw := _yaw_of(frame.basis)
	for side in 2:
		var at := into * _spots[side]
		var sole := Vector3(0.0, angle_difference(body_yaw, _yaws[side]), 0.0)
		if _planted[side]:
			if moving:
				var own := fposmod(phase + side * 0.5, 1.0) / down
				sole.x = lerpf(HEEL_FIRST, 0.0, minf(own * 4.0, 1.0)) * ahead + smoothstep(0.5, 1.0, own) * 0.7 * ahead
		else:
			var share := _swing[side]
			var goal := STANCE[side]
			var goal_yaw := STANCE_YAW[side]
			if moving:
				goal = _landing(side, way, facing, _lead(speed) + down * _speed_reach(speed))
				goal_yaw = facing
			at = _lifts[side].lerp(goal, smoothstep(0.0, 1.0, share))
			sole.y = lerp_angle(_lift_yaws[side], goal_yaw, share)
			if moving:
				# Up fast behind, then low and reaching.
				var kick := (
					lerpf(KICK_WALK, KICK, clampf(speed / 9.0, 0.0, 1.0))
					* (1.0 - CALM * busy)
					* (1.0 - CLIMB_LOW * climb)
				)
				kick *= 1.0 - CROSS_LOW * absf(way.x)
				at -= way * SPREAD * sin(TAU * share) * clampf(speed / 9.0, 0.0, 1.0)
				at.y = kick * sin(PI * pow(share, 0.62)) + _lifts[side].y * (1.0 - share)
				at.y += KNEE * ahead * (1.0 - climb) * sin(PI * share)
				var roll := TOE_OFF * sin(PI * minf(share * 1.25 + 0.28, 1.0)) if share < 0.576 else 0.0
				roll += HEEL_FIRST * smoothstep(0.55, 0.95, share)
				sole.x = roll * lerpf(0.25, 1.0, ahead)
			else:
				at.y = _lifts[side].y * (1.0 - share) + STEP_HEIGHT * sin(PI * share)
				sole.x = 0.35 * sin(PI * share)
			var under := into * _on_ground(frame * Vector3(at.x, 0.0, at.z))
			at.y += under.y * share
		_drawn[side] = at
		pose.parts[PART.FOOT_L + side] = at
		pose.parts[PART.SOLE_L + side] = sole


## Where in the world this foot last came down.
func spot(side: int) -> Vector3:
	return _spots[side]


## Both feet are off the ground from now on.
func leave(frame: Transform3D) -> void:
	for side in 2:
		if _planted[side]:
			_lift(side, frame)


func _lead(speed: float) -> float:
	return LEAD * clampf(speed / 9.0, 0.0, 1.0)


func _speed_reach(speed: float) -> float:
	return speed / minf(PACE + PACE_GAIN * speed, PACE_MOST) * 0.5


func _landing(side: int, way: Vector3, facing: float, reach: float) -> Vector3:
	var out := 1.0 if side == 0 else -1.0
	# Each foot stays on its own side of the hips, which turn toward where it goes: the
	# legs never cross. They close in under a runner going ahead.
	var width := lerpf(HALF_WIDTH, RUN_WIDTH, absf(way.z))
	return way * reach + Basis(Vector3.UP, facing) * Vector3(out * width, 0.0, 0.0)


# From standing, the foot that is further behind goes first.
func _set_off(frame: Transform3D, way: Vector3) -> void:
	var into := frame.affine_inverse()
	var left := (into * _spots[0]).dot(way)
	var right := (into * _spots[1]).dot(way)
	phase = 0.98 if left > right else 0.48
	down = DOWN_MOST
	if left > right:
		_lift(1, frame)
	else:
		_lift(0, frame)


func _stand(delta: float, frame: Transform3D, stopping: bool) -> void:
	var into := frame.affine_inverse()
	var body_yaw := _yaw_of(frame.basis)
	for side in 2:
		if not _planted[side]:
			_swing[side] += delta / STEP_TIME
			if _swing[side] >= 1.0:
				_put_down(side, frame, STANCE[side], STANCE_YAW[side])
				landed = side
			continue
		if stopping or not _planted[1 - side]:
			continue
		var off := (into * _spots[side]) - STANCE[side]
		off.y = 0.0
		var turned := absf(angle_difference(body_yaw + STANCE_YAW[side], _yaws[side]))
		if off.length() > STEP_FAR or turned > STEP_TURN:
			_lift(side, frame)


func _lift(side: int, frame: Transform3D) -> void:
	_lifts[side] = frame.affine_inverse() * _spots[side]
	if _lifts[side].length() > LOST:
		_lifts[side] = _lifts[side].limit_length(LOST)
	_lift_yaws[side] = angle_difference(_yaw_of(frame.basis), _yaws[side])
	_planted[side] = false
	_swing[side] = 0.0


func _put_down(side: int, frame: Transform3D, at: Vector3, yaw: float) -> void:
	_spots[side] = _on_ground(frame * at)
	_yaws[side] = _yaw_of(frame.basis) + yaw
	_planted[side] = true
	_swing[side] = 0.0


static func _yaw_of(basis: Basis) -> float:
	return atan2(basis.z.x, basis.z.z)


func _on_ground(spot: Vector3) -> Vector3:
	return Vector3(spot.x, ground.call(spot) as float, spot.z) if ground.is_valid() else spot
