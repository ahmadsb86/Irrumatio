class_name AiMatchStats
extends RefCounted

## What happened in one training match, from the AI's own side: points,
## knockouts and deaths, falls, damage, progress toward the goal, pieces built
## and broken, and the small habits the trainer rewards or punishes (looking at
## the opponent, standing near a cliff, speed). Read from state every peer
## already has, so it needs no RPCs; training/train.py turns it into fitness.
## Runs on the AI's own peer only.

## A jump back to full health this soon after a drop is a knockout (or our death).
const KO_WINDOW := 1.0
## A death this soon after falling off was the fall, not a knockout.
const FALL_GRACE := 2.0
## A swung-at piece that vanishes this soon after counts as broken by us.
const BREAK_WINDOW := 1.0
## Game seconds between the habit samples (cliff, look, builds).
const SAMPLE_INTERVAL := 1.0 / 15.0

var points := 0
var conceded := 0
var damage := 0.0
var knockouts := 0
var deaths := 0
var falls := 0
var builds := 0
var breaks := 0
## 0 at the AI's spawn floor, 1 at the floor it must reach (best this match).
var progress := 0.0
var seconds := 0.0
var _live_seconds := 0.0
var _distance := 0.0
var _samples := 0
var _near_edge_samples := 0
var _looking_samples := 0
var _sample_timer := 0.0
var _opp_health := PlayerHealth.MAX_HEALTH
var _opp_since_drop := KO_WINDOW
var _my_health := PlayerHealth.MAX_HEALTH
var _my_since_drop := KO_WINDOW
var _since_fall := FALL_GRACE
var _was_fallen := false
var _my_pieces: Dictionary = {}  # cells this AI has built that still stand
var _swing_cell: Variant = null
var _swing_age := 0.0


func tick(me: Player, opponent: Player, senses: AiSenses, actions: AiActions, delta: float) -> void:
	seconds += delta
	points = me.points
	conceded = opponent.points
	var frozen := me.movement.respawn_left > 0.0
	if not frozen:
		var x := senses.to_side(me.global_position).x / float(SeedLayout.LINE_LENGTH - 1)
		progress = maxf(progress, clampf(x, 0.0, 1.0))
		_live_seconds += delta
		_distance += Vector2(me.velocity.x, me.velocity.z).length() * delta
	_track_falls(me, delta)
	_track_opponent_health(opponent, delta)
	_track_own_health(me, delta)
	_track_breaks(me, actions, delta)
	_sample_timer -= delta
	if _sample_timer <= 0.0 and not frozen:
		_sample_timer += SAMPLE_INTERVAL
		_sample(me, opponent)


func _track_falls(me: Player, delta: float) -> void:
	_since_fall += delta
	var fallen := me.movement.has_fallen()
	if fallen and not _was_fallen:
		falls += 1
		_since_fall = 0.0
	_was_fallen = fallen


# Only two players, so the opponent's health drops are ours (hits and slams).
func _track_opponent_health(opponent: Player, delta: float) -> void:
	_opp_since_drop += delta
	var health := opponent.health.current
	if health < _opp_health:
		damage += _opp_health - health
		_opp_since_drop = 0.0
	elif health > _opp_health and _opp_since_drop < KO_WINDOW:
		knockouts += 1
		damage += _opp_health  # the killing blow's damage never shows in health
	_opp_health = health


func _track_own_health(me: Player, delta: float) -> void:
	_my_since_drop += delta
	var health := me.health.current
	if health < _my_health:
		_my_since_drop = 0.0
	elif health > _my_health and _my_since_drop < KO_WINDOW and _since_fall >= FALL_GRACE:
		deaths += 1
	_my_health = health


func _track_breaks(me: Player, actions: AiActions, delta: float) -> void:
	if actions.last_swing_cell != null:
		_swing_cell = actions.last_swing_cell
		_swing_age = 0.0
		actions.last_swing_cell = null
	if _swing_cell == null:
		return
	_swing_age += delta
	if not BuildWorld.of(me.get_tree()).has_piece(_swing_cell):
		breaks += 1
		_swing_cell = null
	elif _swing_age > BREAK_WINDOW:
		_swing_cell = null


func _sample(me: Player, opponent: Player) -> void:
	_samples += 1
	if AiShaping.near_edge(me):
		_near_edge_samples += 1
	if AiShaping.looking_at(me, opponent):
		_looking_samples += 1
	var my_id := str(me.name).to_int()
	var owners := BuildWorld.of(me.get_tree()).owners
	var standing: Dictionary = {}
	for cell: Vector3 in owners:
		if owners[cell] == my_id:
			standing[cell] = true
			if not _my_pieces.has(cell):
				builds += 1
	_my_pieces = standing


func to_dict() -> Dictionary:
	var samples := maxf(_samples, 1.0)
	return {
		"points": points,
		"conceded": conceded,
		"damage": damage,
		"knockouts": knockouts,
		"deaths": deaths,
		"falls": falls,
		"builds": builds,
		"breaks": breaks,
		"progress": progress,
		"look_share": _looking_samples / samples,
		"edge_share": _near_edge_samples / samples,
		"speed_ratio": _distance / maxf(_live_seconds, 0.001) / PlayerMovement.SPEED,
		"seconds": seconds,
	}


func save(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("AiMatchStats: can't write %s" % path)
		return
	f.store_string(JSON.stringify(to_dict()))
	f.close()
