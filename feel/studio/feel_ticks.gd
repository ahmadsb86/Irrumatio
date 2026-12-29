class_name FeelTicks
extends Node

## Dev only (feel_reel.gd): watches the game after every physics tick. Notes what really
## happened (landings, health lost, flags) for FeelLog's rows, keeps the body's last two
## positions, and writes ticks.csv when given a folder.

## Further than this (metres) in one tick is a teleport, not a move.
const JUMP_CUT := 0.3
const ENEMY := 1

var _stage: FeelStage
var _me: Player
var _file: FileAccess
var _tick := 0
var _before := Vector3.ZERO
var _now := Vector3.ZERO
var _seen := PackedStringArray()
## What each thing was a tick ago.
var _on_floor := true
var _sliding := false
var _fall_speed := 0.0
var _health: Dictionary[String, float] = {}
var _points := 0
var _has_flag := false


func _init(stage: FeelStage, out: String) -> void:
	_stage = stage
	_me = stage.me
	process_physics_priority = 100
	_before = _me.global_position
	_now = _before
	if not out.is_empty():
		_file = FileAccess.open(out + "/ticks.csv", FileAccess.WRITE)
		_file.store_line("tick,time,x,y,z,vx,vy,vz,on_floor")


func _physics_process(delta: float) -> void:
	var at := _me.global_position
	_before = at if at.distance_to(_now) > JUMP_CUT else _now
	_now = at
	_look()
	if _file:
		var v := _me.velocity
		var row := [_tick, _tick * delta, at.x, at.y, at.z, v.x, v.y, v.z, int(_on_floor)]
		_file.store_line("%d,%.6f,%.6f,%.6f,%.6f,%.5f,%.5f,%.5f,%d" % row)
	_tick += 1


## What happened since the last call.
func take_seen() -> PackedStringArray:
	var out := _seen
	_seen = PackedStringArray()
	return out


## How far a view placed evenly between the last two ticks is from the body, in the world.
func lag() -> Vector3:
	return (_before - _now) * (1.0 - Engine.get_physics_interpolation_fraction())


func close() -> void:
	if _file:
		_file.close()


func _look() -> void:
	var on_floor := _me.movement.on_floor()
	if on_floor and not _on_floor:
		_seen.append("landed %.1f m/s" % _fall_speed)
	_on_floor = on_floor
	_fall_speed = -_me.velocity.y
	if _me.movement.slide.active and not _sliding:
		_seen.append("slid")
	_sliding = _me.movement.slide.active
	var captured := _me.points > _points
	_look_at_health(_me, "me", captured)
	if _stage.foe:
		_look_at_health(_stage.foe, "foe", captured)
	if captured:
		_seen.append("captured")
	_points = _me.points
	var has_flag := MatchState.of(get_tree()).carried_by(SeedLayout.HOST_PEER) == ENEMY
	if has_flag and not _has_flag:
		_seen.append("has flag")
	_has_flag = has_flag


# The server fills health up again in the step that takes the last of it. A capture fills
# everyone's as well.
func _look_at_health(player: Player, who: String, captured: bool) -> void:
	var health := player.health.current
	var before: float = _health.get(who, health)
	if health < before:
		_seen.append("%s health %d to %d" % [who, roundi(before), roundi(health)])
	elif health > before and not captured:
		_seen.append("%s knocked out" % who)
	_health[who] = health
