class_name BodyMotion
extends Node

## Animates another player's body from what the network tells of it: its position, speed
## and turn, late and uneven, and which move it makes. Everything is worked out anew each
## rendered frame: BodyGait and BodyStance give the body its stance, BodyClip lays a
## swing over it, springs add weight (leaning, squashing, limbs left behind), and
## BodyRig draws it. Whatever changes suddenly is carried over from the last pose, so
## nothing ever jumps. Visual only: moves no collision, decides nothing, never sends RPCs.

enum Move { NONE, LIGHT, HEAVY, DRAW, THROW, PLACE }

const Part := BodyPose.Part
const GROUND_MASK := 8
## The ground is looked for from this far above the feet to this far below (metres).
const PROBE_UP := 0.2
const PROBE_DOWN := 0.35
## Off the ground when it is this far below the feet (metres).
const OFF_GROUND := 0.07
## Gone this soon after a hit (milliseconds), it was that hit that did it.
const STRUCK_MS := 150
## On a ramp a body stands on the highest ground under its whole width, up to this far
## (metres) above the ramp under its middle, so the figure is let down to meet it.
const SINK_MOST := 0.16
const FAR_OFF_GROUND := 0.27
const SINK_RATE := 22.0
const JUMP_SPEED := 4.0
## Faster than this along the ground (metres a second) is a slide.
const SLIDE_SPEED := 7.5
const LONGEST_STEP := 0.05
## How fast the weights of the stances change, and late news is smoothed (a second).
const STANCE_RATE := 18.0
const VELOCITY_RATE := 28.0
const TRAIL_RATE := 7.0
## How fast what is left of the last pose fades: into a swing, a landing, anything else.
const FADE_SWING := 70.0
const FADE_LAND := 45.0
const FADE_SOFT := 22.0
const SWAP_TIME := 0.09
const RUN_GAP := 0.8
## Lean (radians) for each unit a second, and for each it is gaining.
const LEAN := 0.02
const LEAN_GAIN := 0.05
const LEAN_MOST := 0.5
const SQUASH_LAND := 0.055
const SQUASH_MOST := 0.24
const STRETCH_JUMP := 0.13
const LOOK_HEAD := 0.75
const LOOK_BACK := 0.3
const SMEAR_INNER := Vector3(0.0, 0.3, 0.0)
const SMEAR_OUTER := Vector3(0.0, 0.8, 0.0)

## How far up the player looks (radians).
var look := 0.0
var _player: Player
var _rig: BodyRig
var _node: Node3D
var _items: BodyItems
var _smear: BatSmear
var _gait := BodyGait.new()
var _node_rest: Transform3D
var _clock := 0.0
var _velocity := Vector3.ZERO
## The velocity, following slowly: how far ahead the real one is shows what changes.
var _trail := Vector3.ZERO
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
var _second := false
var _since_light := INF
var _wanted := ""
var _swap_left := 0.0
var _stun := 0.0
var _yaw := 0.0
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
var _lean := AnimSpring.new(13.0, 0.6)
var _squash := AnimSpring.new(27.0, 0.42)
var _dip := AnimSpring.new(20.0, 0.6)
var _head := AnimSpring.new(15.0, 0.45)
var _arms := AnimSpring.new(14.0, 0.5)
var _hurt := AnimSpring.new(19.0, 0.38)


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
	_gait.ground = _ground_under
	_carry.resize(Part.COUNT)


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
			_second = not _second if _since_light < RUN_GAP else false
			_since_light = 0.0
			_clip = BodyMoves.stab(_second) if armed else BodyMoves.punch(_second)
		Move.HEAVY:
			_clip = BodyMoves.cut() if armed else BodyMoves.haymaker()
		Move.DRAW:
			_clip = null
		Move.THROW:
			_clip = BodyMoves.throw()
			_items.let_go()
		Move.PLACE:
			_clip = BodyMoves.place()
	_move = move
	_time = 0.0
	_cut(FADE_SOFT if move == Move.DRAW else FADE_SWING, false)


func _process(delta: float) -> void:
	if not _player.body_mesh.is_visible_in_tree():
		if not _hidden:
			_hidden = true
			_smear.clear()
			BodyFall.leave(_node, _knocked_away(), Time.get_ticks_msec() - _struck_ms < STRUCK_MS)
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
	_add_weight(pose, delta)
	_carry_over(pose, delta)
	_rig.draw(pose)
	_last = pose
	_node.transform = _node_rest * _squashed()
	_node.position.y -= _sink / _player.body_mesh.scale.y
	_draw_smear(delta)


## A hit landed. The one that knocks a player out clears its own stun at once, so it
## has to be told here, not read.
func struck() -> void:
	_struck_ms = Time.get_ticks_msec()


# The way a knockout sends the body: off from the nearest opponent.
func _knocked_away() -> Vector3:
	var away := _player.sync_velocity
	var nearest := INF
	for other: Node in _player.get_parent().get_children():
		var rival := other as Player
		if not rival or rival == _player or MeleeHitArea.is_teammate(rival, _player):
			continue
		var gap := _player.global_position - rival.global_position
		if gap.length() < nearest:
			nearest = gap.length()
			away = gap.normalized() * BodyFall.AWAY_MOST
	return away


# Back after a respawn, or here for the first time: nothing from before counts.
func _appear(place: Transform3D) -> void:
	_hidden = false
	_velocity = Vector3.ZERO
	_trail = Vector3.ZERO
	_move = Move.NONE
	_airborne = false
	_yaw = _player.rotation.y
	_stun = _player.stun_left
	_items.show(_wanted)
	_gait.plant(place)
	for spring: AnimSpring in [_facing, _lean, _squash, _dip, _head, _arms, _hurt]:
		spring.stop()
	_squash.kick(Vector3(0.12, 0.0, 0.0))
	_jumped = false
	_carry.fill(Vector3.ZERO)


func _tick_news(delta: float, place: Transform3D) -> void:
	var into := place.basis.inverse()
	_velocity = _velocity.lerp(into * _player.sync_velocity, 1.0 - exp(-VELOCITY_RATE * delta))
	_trail = _trail.lerp(_velocity, 1.0 - exp(-TRAIL_RATE * delta))
	var feet := place.origin
	var climbing := _player.sync_velocity.y
	var jumping := _player.playback_path.begins_with("jump")
	var rising := jumping and climbing > 0.5
	var gap := feet.y - _ground_under(feet)
	var airborne := rising or gap > FAR_OFF_GROUND or (jumping and gap > OFF_GROUND)
	var sink := 0.0 if airborne else clampf(gap, 0.0, SINK_MOST)
	_sink = lerpf(_sink, sink, 1.0 - exp(-SINK_RATE * delta))
	if airborne:
		_fall = maxf(-climbing, 0.0)
	if airborne != _airborne:
		_airborne = airborne
		if airborne:
			_gait.leave(place)
			_lead = 1 - _lead
			if rising:
				_squash.kick(Vector3(STRETCH_JUMP, 0.0, 0.0))
				_arms.kick(Vector3(0.0, -0.1, 0.0))
			_cut(FADE_SOFT, true)
		else:
			_gait.plant(place, _lead)
			_squash.kick(Vector3(-minf(_fall * SQUASH_LAND, SQUASH_MOST), 0.0, 0.0))
			_dip.kick(Vector3(0.0, -minf(_fall * 0.035, 0.16), 0.0))
			_cut(FADE_LAND, true)
	if _player.stun_left > _stun:
		_take_hit(place)
	_stun = _player.stun_left


func _tick_move(delta: float) -> void:
	_since_light += delta
	_time += delta
	if _clip and _move != Move.NONE and _time >= _clip.length:
		if _move == Move.THROW:
			_swap_left = SWAP_TIME
		_move = Move.NONE
		_clip = null
	if _swap_left > 0.0:
		_swap_left -= delta
		if _swap_left <= 0.0:
			_items.show("")
			_items.show(_wanted)


func _compose(delta: float, place: Transform3D) -> BodyPose:
	var armed := not _items.item.is_empty()
	var flat := Vector3(_velocity.x, 0.0, _velocity.z)
	var speed := flat.length()
	var sliding := not _airborne and speed * place.basis.get_scale().x > SLIDE_SPEED
	var step := 1.0 - exp(-STANCE_RATE * delta)
	_air = lerpf(_air, 1.0 if _airborne else 0.0, step)
	_slide = lerpf(_slide, 1.0 if sliding else 0.0, step * 1.3)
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
			pose.parts[Part.FOOT_L + side] = other.parts[Part.FOOT_L + side]
		pose.mix(other, _air)
	else:
		_gait.tick(delta, place, _velocity, facing)
		_gait.draw(pose, place, _velocity, facing)
	if _slide > 0.01:
		BodyStance.slide(other, _velocity, armed, _items.item)
		pose.mix(other, _slide)
	if _move == Move.DRAW:
		var far := 1.0 - exp(-_time * 5.0)
		BodyMoves.draw_back(maxf(far, 0.001)).lay_over(pose, far - 0.001)
	elif _clip:
		_clip.lay_over(pose, _time)
	if _swap_left > 0.0:
		# Down behind the hip, where one thing is swapped for the next.
		pose.parts[Part.HAND_R] = Vector3(-0.38, -0.62, -0.12)
		pose.parts[Part.REACHES_R] = Vector3(0.0, -0.95, -0.3)
	return pose


# What mass does to a body: it leans into speed, and loose ends lag behind.
func _add_weight(pose: BodyPose, delta: float) -> void:
	var gain := _velocity - _trail
	var push := Vector3(_velocity.x, 0.0, _velocity.z) * LEAN * (1.0 - _air) * (1.0 - _slide)
	push += Vector3(gain.x, 0.0, gain.z) * LEAN_GAIN * (1.0 - _slide)
	push = push.limit_length(LEAN_MOST)
	var turn := angle_difference(_yaw, _player.rotation.y) / delta
	_yaw = _player.rotation.y
	_lean.tick(Vector3(push.z, 0.0, -push.x), delta)
	_squash.tick(Vector3.ZERO, delta)
	_dip.tick(Vector3.ZERO, delta)
	var hurt := _hurt.tick(Vector3.ZERO, delta)
	var lag := (gain * -0.018).limit_length(0.14)
	_arms.tick(lag, delta)
	_head.tick(Vector3(-gain.z * 0.025 + gain.y * 0.014, clampf(-turn * 0.03, -0.35, 0.35), gain.x * 0.025), delta)
	var p := pose.parts
	# Leaning turns the whole body about its feet.
	var tilt := _lean.value
	p[Part.HIPS] += Vector3(-tilt.z, 0.0, tilt.x) * 0.35 + _dip.value
	p[Part.HIPS_TURN] += tilt * 0.5 + hurt * 0.25
	p[Part.SPINE_TURN] += tilt * 0.3 + hurt * 0.4 + Vector3(-look * LOOK_BACK * 0.5, _head.value.y * 0.3, 0.0)
	p[Part.CHEST_TURN] += tilt * 0.2 + hurt * 0.45 + Vector3(-look * LOOK_BACK * 0.5, _head.value.y * 0.3, 0.0)
	p[Part.HEAD_TURN] += _head.value + hurt * 1.2 + Vector3(-look * LOOK_HEAD, 0.0, 0.0)
	var loose := Vector3(_arms.value.x, _arms.value.y, _arms.value.z)
	p[Part.HAND_L] += loose + Vector3(absf(hurt.x) * 0.25, hurt.x * -0.3, hurt.x * 0.2)
	p[Part.HAND_R] += loose * 0.7 + Vector3(-absf(hurt.x) * 0.25, hurt.x * -0.3, hurt.x * 0.2)
	if _player.is_stunned():
		var daze := minf(_player.stun_left * 4.0, 1.0) * (1.0 if _player.stun_heavy else 0.4)
		p[Part.HEAD_TURN] += Vector3(0.2 + sin(_clock * 13.0) * 0.16, 0.0, cos(_clock * 13.0) * 0.2) * daze
		p[Part.CHEST_TURN] += Vector3(0.18, 0.0, cos(_clock * 13.0 - 0.8) * 0.08) * daze
		p[Part.HAND_L] += Vector3(0.04, -0.16, 0.0) * daze
		p[Part.HAND_R] += Vector3(-0.04, -0.12, 0.0) * daze
	pose.parts = p


# Thrown back from whoever is nearest: the push itself arrives a little later.
func _take_hit(place: Transform3D) -> void:
	var from := Vector3.BACK
	var nearest := 3.0
	for node: Node in get_tree().get_nodes_in_group("players"):
		var other := node as Player
		if other and other != _player and other.global_position.distance_to(_player.global_position) < nearest:
			nearest = other.global_position.distance_to(_player.global_position)
			from = place.basis.inverse() * (other.global_position - _player.global_position)
	from.y = 0.0
	from = from.normalized()
	var hard := 0.62 if _player.stun_heavy else 0.36
	_hurt.kick(Vector3(-from.z, from.x * 0.5 + (0.6 if _player.stun_heavy else 0.2), from.x) * hard)
	_squash.kick(Vector3(-0.1 * hard / 0.36, 0.0, 0.0))
	_dip.kick(Vector3(-from.x, -0.5, -from.z) * 0.12)


# From here on the pose is made of other things: keep what was seen last, and let it fade.
func _cut(fade: float, feet_too: bool) -> void:
	_jumped = true
	_jumped_feet = _jumped_feet or feet_too
	_carry_fade = fade


func _carry_over(pose: BodyPose, delta: float) -> void:
	if _jumped:
		for i in Part.COUNT:
			var is_foot: bool = i >= Part.FOOT_L and i <= Part.SOLE_R
			if is_foot and not _jumped_feet:
				_carry[i] = Vector3.ZERO
			else:
				_carry[i] = _last.parts[i] - pose.parts[i]
		_jumped = false
		_jumped_feet = false
		_carry_time = 0.0
	_carry_time += delta
	var x := _carry_time * _carry_fade
	var left := (1.0 + x) * exp(-x)
	if left < 0.002:
		return
	for i in Part.COUNT:
		pose.parts[i] += _carry[i] * left


func _squashed() -> Transform3D:
	var tall := clampf(1.0 + _squash.value.x, 0.6, 1.4)
	var wide := 1.0 / sqrt(tall)
	return Transform3D(Basis.from_scale(Vector3(wide, tall, wide)), Vector3.ZERO)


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
