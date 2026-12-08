class_name AiMatchStats
extends RefCounted

## What happened in one training match, from the AI's own side: points for
## and against, damage dealt, knockouts, falls and how far toward the goal it
## got. Read from state every peer already has (points, synced health,
## positions), so it needs no RPCs. training/train.py turns it into fitness.
## Runs on the AI's own peer only.

## A jump back to full health this soon after a drop counts as our knockout.
const KO_WINDOW := 1.0

var points := 0
var conceded := 0
var damage := 0.0
var knockouts := 0
var falls := 0
## 0 at the AI's spawn floor, 1 at the floor it must reach (best this match).
var progress := 0.0
var seconds := 0.0
var _opp_health := PlayerHealth.MAX_HEALTH
var _since_drop := KO_WINDOW
var _was_fallen := false


func tick(me: Player, opponent: Player, senses: AiSenses, delta: float) -> void:
	seconds += delta
	points = me.points
	conceded = opponent.points
	var x := senses.to_side(me.global_position).x / float(SeedLayout.LINE_LENGTH - 1)
	if me.movement.respawn_left <= 0.0:
		progress = maxf(progress, clampf(x, 0.0, 1.0))
	var fallen := me.movement.has_fallen()
	if fallen and not _was_fallen:
		falls += 1
	_was_fallen = fallen
	# Only two players, so the opponent's health drops are ours (hits and slams).
	_since_drop += delta
	var health := opponent.health.current
	if health < _opp_health:
		damage += _opp_health - health
		_since_drop = 0.0
	elif health > _opp_health and _since_drop < KO_WINDOW:
		knockouts += 1
		damage += _opp_health  # the killing blow's damage never shows in health
	_opp_health = health


func to_dict() -> Dictionary:
	return {
		"points": points,
		"conceded": conceded,
		"damage": damage,
		"knockouts": knockouts,
		"falls": falls,
		"progress": progress,
		"seconds": seconds,
	}


func save(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("AiMatchStats: can't write %s" % path)
		return
	f.store_string(JSON.stringify(to_dict()))
	f.close()
