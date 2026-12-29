class_name BodyMotion
extends Node

## Animates another player's body from what the network tells of it: its position, speed
## and turn, late and uneven, and which move it makes. Everything is worked out anew each
## rendered frame: BodyGait and BodyStance give the body its stance, BodyClip lays a
## swing over it, BodyWeight adds weight (leaning, squashing, limbs left behind), and
## BodyRig draws it. Whatever changes suddenly is carried over from the last pose, so
## nothing ever jumps. Visual only: moves no collision, decides nothing, never sends RPCs.

## A foot came down at this spot.
signal stepped(at: Vector3)

enum Move { NONE, LIGHT, HEAVY, DRAW, THROW, PLACE }

const PART := BodyPose.Part
const GROUND_MASK := 8
## The ground is looked for from this far above the feet to this far below (metres).
const PROBE_UP := 0.2
const PROBE_DOWN := 0.5
## Off the ground when it is this far below the feet (metres).
const OFF_GROUND := 0.07
## Gone this soon after a hit (milliseconds), it was that hit that did it.
const STRUCK_MS := 150
## On a ramp a body stands on the highest ground under its whole width, up to this far
## (metres) above the ramp under its middle, so the figure is let down to meet it.
const SINK_MOST := 0.36
const SINK_RATE := 22.0
const JUMP_SPEED := 4.0
## Faster than this along the ground (metres a second) is a slide.
const SLIDE_SPEED := 7.5
const LONGEST_STEP := 0.05
## How fast the weights of the stances change, and late news is smoothed (a second).
const STANCE_RATE := 18.0
const VELOCITY_RATE := 28.0
## How fast what is left of the last pose fades: into a swing, a landing, anything else.
const FADE_SWING := 70.0
## The throw is over the shoulder the very frame the bat leaves.
const FADE_THROW := 170.0
const FADE_LAND := 22.0
## Feet find the ground faster than the rest settles.
const FADE_FEET := 1.6
const FADE_SOFT := 22.0
## One thing is put away and the next taken out.
const SWAP_TIME := 0.24
const STANCE_RATE_UP := 14.0
## Running uphill the body rises this share out of the gap under it, onto the pushing leg.
const CLIMB_RISE := 0.2
const CLIMBING := 0.4
const DRAW_RATE := 4.5
const TREMBLE := 0.012
const RUN_GAP := 0.8
const SMEAR_INNER := Vector3(0.0, 0.3, 0.0)
const SMEAR_OUTER := Vector3(0.0, 0.8, 0.0)

var _player: Player
var _rig: BodyRig
var _node: Node3D
var _items: BodyItems
var _smear: BatSmear
var weight: BodyWeight
var _gait := BodyGait.new()
var _node_rest: Transform3D
var _clock := 0.0
var _velocity := Vector3.ZERO
var _airborne := false
var _sink := 0.0
var _fall := 0.0
var _lead := 0
var _air := 0.0
var _slide := 0.0
var _running := 0.0
var _move := Move.NONE
var _clip: BodyClip
var _time := 0.0
var _nth := 0
var _since_light := INF
var _wanted := ""
var _swap_left := 0.0
var _stun := 0.0
var _hidden := true
var _struck_ms := -STRUCK_MS
## The last pose drawn, and what of it is still fading out of the new ones.
var _last := BodyPose.new()
var _carry := PackedVector3Array()
var _carry_time := 0.0
var _carry_fade := 0.0
var _jumped := false
var _jumped_feet := false
var _facing := AnimSpring.new(16.0, 0.9)


func _init(player: Player) -> void:
	name = "BodyMotion"
	_player = player
	var skeleton := player.body_mesh.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	_node = skeleton.get_parent() as Node3D
	_node_rest = _node.transform
	_rig = BodyRig.new(skeleton)
	_items = BodyItems.new(skeleton)
	_smear = BatSmear.new(BodyItems.WORLD_LAYER)
	_smear.top_level = true
	add_child(_smear)
	weight = BodyWeight.new(player)
	_gait.ground = _ground_under
	_carry.resize(PART.COUNT)


## Shows `item` (HeldItems; "" for bare fists) in the hand from now on.
func hold(item: String) -> void:
	if item == _wanted:
		return
	_wanted = item
	if _hidden:
		_items.show(item)
	elif _move != Move.THROW:
		_swap_left = SWAP_TIME


## Plays a move. It never waits for the one before.
func play(move: Move) -> void:
	if _swap_left > 0.0:
		_swap_left = 0.0
		_items.show(_wanted)
	var armed := _items.item == HeldItems.BAT
	match move:
		Move.LIGHT:
			_nth = _nth + 1 if _since_light < RUN_GAP else 0
			_since_light = 0.0
			_clip = BodyMoves.stab(_nth % 3) if armed else BodyBlows.punch(_nth % 2 == 1)
		Move.HEAVY:
			_clip = BodyMoves.cut() if armed else BodyBlows.haymaker()
		Move.NONE, Move.DRAW:
			_clip = null
		Move.THROW:
			_clip = BodyBlows.throw()
			_items.let_go()
		Move.PLACE:
			_clip = BodyMoves.place()
	_move = move
	_time = 0.0
	var fade := FADE_SOFT if move in [Move.NONE, Move.DRAW] else FADE_SWING
	_cut(FADE_THROW if move == Move.THROW else fade, false)


func _process(delta: float) -> void:
	if not _player.body_mesh.is_visible_in_tree():
		if not _hidden:
			_hidden = true
			_smear.clear()
			BodyFall.leave(_node, weight.knocked_away(), Time.get_ticks_msec() - _struck_ms < STRUCK_MS)
		return
	if delta <= 0.0:
		return
	delta = minf(delta, LONGEST_STEP)
	_clock += delta
	var place := _player.global_transform * _player.body_mesh.transform * _node_rest
	if _hidden:
		_appear(place)
	_tick_news(delta, place)
	_tick_move(delta)
	place.origin.y -= _sink
	var pose := _compose(delta, place)
	weight.add(pose, _velocity, _air, _slide, delta)
	_carry_over(pose, delta)
	_rig.draw(pose)
	_last = pose
	_node.transform = _node_rest * weight.squash()
	_node.position.y -= _sink / _player.body_mesh.scale.y
	_draw_smear(delta)


## A hit landed. The one that knocks a player out clears its own stun at once, so it
## has to be told here, not read.
func struck() -> void:
	_struck_ms = Time.get_ticks_msec()


# After a throw: straight into the next thing, or into bare fists.
func _take_out() -> void:
	if _wanted.is_empty():
		_items.show(_wanted)
		_cut(FADE_SOFT, false)
	else:
		_swap_left = SWAP_TIME * 0.5
		_items.show("")
		_items.show(_wanted)


# Back after a respawn, or here for the first time: nothing from before counts.
func _appear(place: Transform3D) -> void:
	_hidden = false
	_velocity = Vector3.ZERO
	_move = Move.NONE
	_airborne = false
	_stun = _player.stun_left
	_items.show(_wanted)
	_gait.plant(place)
	_facing.stop()
	weight.start()
	_jumped = false
	_carry.fill(Vector3.ZERO)


func _tick_news(delta: float, place: Transform3D) -> void:
	var into := place.basis.inverse()
	_velocity = _velocity.lerp(into * _player.sync_velocity, 1.0 - exp(-VELOCITY_RATE * delta))
	var feet := place.origin
	var climbing := _player.sync_velocity.y
	var jumping := _player.playback_path.begins_with("jump")
	var rising := jumping and climbing > 0.5
	var gap := feet.y - _ground_under(feet)
	var airborne := rising or (jumping and gap > OFF_GROUND)
	var sink := 0.0 if airborne else clampf(gap, 0.0, SINK_MOST)
	if climbing > CLIMBING:
		sink *= 1.0 - CLIMB_RISE
	_sink = lerpf(_sink, sink, 1.0 - exp(-SINK_RATE * delta))
	if airborne:
		_fall = maxf(-climbing, 0.0)
	if airborne != _airborne:
		_airborne = airborne
		if airborne:
			_gait.leave(place)
			_lead = 1 - _lead
			if rising:
				weight.jump()
			_cut(FADE_SOFT, true)
		else:
			_gait.plant(place, _lead)
			weight.land(_fall)
			_cut(FADE_LAND, true)
	if _player.stun_left > _stun:
		weight.take_hit(place)
	_stun = _player.stun_left


func _tick_move(delta: float) -> void:
	_since_light += delta
	_time += delta
	if _clip and _move != Move.NONE and _time >= _clip.length:
		if _move == Move.THROW:
			_take_out()
		_move = Move.NONE
		_clip = null
	if _swap_left > 0.0:
		var was := _swap_left
		_swap_left -= delta
		if was > SWAP_TIME * 0.5 and _swap_left <= SWAP_TIME * 0.5:
			_items.show("")
			_items.show(_wanted)
			_cut(FADE_SOFT, false)


func _compose(delta: float, place: Transform3D) -> BodyPose:
	var armed := not _items.item.is_empty()
	var flat := Vector3(_velocity.x, 0.0, _velocity.z)
	var speed := flat.length()
	var sliding := not _airborne and speed * place.basis.get_scale().x > SLIDE_SPEED
	var step := 1.0 - exp(-STANCE_RATE * delta)
	_air = lerpf(_air, 1.0 if _airborne else 0.0, step)
	_slide = lerpf(_slide, 1.0 if sliding else 0.0, step if sliding else 1.0 - exp(-STANCE_RATE_UP * delta))
	_running = lerpf(_running, clampf(speed / 5.0, 0.0, 1.0), step)
	_facing.tick(Vector3(BodyStance.facing_for(_velocity), 0.0, 0.0), delta)
	var facing := _facing.value.x
	var pose := BodyPose.new()
	BodyStance.stand(pose, armed, _items.item, _clock)
	var other := BodyPose.new()
	BodyStance.run(other, _gait, _velocity, facing, armed, _items.item)
	pose.mix(other, _running)
	if _airborne:
		var rise := clampf(_player.sync_velocity.y / JUMP_SPEED, -1.0, 1.0)
		BodyStance.air(other, rise, _velocity, _lead, armed, _items.item)
		for side in 4:
			pose.parts[PART.FOOT_L + side] = other.parts[PART.FOOT_L + side]
		pose.mix(other, _air)
	else:
		_gait.tick(delta, place, _velocity, facing)
		if _gait.landed >= 0:
			stepped.emit(_gait.spot(_gait.landed))
		_gait.draw(pose, place, _velocity, facing)
	if _slide > 0.01:
		BodyStance.slide(other, _velocity, armed, _items.item)
		pose.mix(other, _slide)
	if _move == Move.DRAW:
		var far := 1.0 - exp(-_time * DRAW_RATE)
		BodyBlows.draw_back(maxf(far, 0.001)).lay_over(pose, far - 0.001)
		pose.parts[PART.HAND_R] += Vector3(sin(_clock * 47.0), cos(_clock * 41.0), 0.0) * TREMBLE * far * far
	elif _clip:
		_clip.lay_over(pose, _time)
	if _swap_left > 0.0:
		# Down behind the hip, where one thing is swapped for the next, and up again.
		var there := smoothstep(0.0, 1.0, 1.0 - absf(_swap_left / SWAP_TIME * 2.0 - 1.0))
		pose.parts[PART.HAND_R] = pose.parts[PART.HAND_R].lerp(Vector3(-0.42, -0.6, -0.14), there)
		pose.parts[PART.REACHES_R] = pose.parts[PART.REACHES_R].lerp(Vector3(0.0, -0.9, -0.35), there)
	return pose


# From here on the pose is made of other things: keep what was seen last, and let it fade.
func _cut(fade: float, feet_too: bool) -> void:
	_jumped = true
	_jumped_feet = _jumped_feet or feet_too
	_carry_fade = fade


func _carry_over(pose: BodyPose, delta: float) -> void:
	if _jumped:
		for i in PART.COUNT:
			var is_foot: bool = i >= PART.FOOT_L and i <= PART.SOLE_R
			if is_foot and not _jumped_feet:
				_carry[i] = Vector3.ZERO
			else:
				_carry[i] = _last.parts[i] - pose.parts[i]
		_jumped = false
		_jumped_feet = false
		_carry_time = 0.0
	_carry_time += delta
	var left := _left_after(_carry_time * _carry_fade)
	if left < 0.002:
		return
	var feet_left := _left_after(_carry_time * _carry_fade * FADE_FEET)
	for i in PART.COUNT:
		var is_foot: bool = i >= PART.FOOT_L and i <= PART.SOLE_R
		pose.parts[i] += _carry[i] * (feet_left if is_foot else left)


static func _left_after(x: float) -> float:
	return (1.0 + x) * exp(-x)


func _draw_smear(delta: float) -> void:
	_smear.tick(delta)
	if _clip and _items.item == HeldItems.BAT and _time > _clip.smear_from and _time < _clip.smear_to:
		var skeleton := _rig.skeleton
		var bone := skeleton.find_bone(_items.slot.bone_name)
		var held := skeleton.global_transform * skeleton.get_bone_global_pose(bone)
		_smear.mark(0.0, held * SMEAR_INNER, held * SMEAR_OUTER)
	_smear.draw()


# How high the ground under `spot` is; where there is none in reach, `spot` itself
# less the reach, so nothing stands on air.
func _ground_under(spot: Vector3) -> float:
	var ray := PhysicsRayQueryParameters3D.create(
		spot + Vector3.UP * PROBE_UP, spot + Vector3.DOWN * PROBE_DOWN, GROUND_MASK
	)
	var hit := _player.get_world_3d().direct_space_state.intersect_ray(ray)
	return (hit["position"] as Vector3).y if not hit.is_empty() else spot.y - PROBE_DOWN
