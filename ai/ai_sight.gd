class_name AiSight
extends RefCounted

## What the bot knows of its opponent: a copy of sim/sight.py. Builds are
## always known; the opponent only while in sight. Line of sight: from the
## bot's camera to its opponent's feet, middle or head (MeleeHitArea's body
## axis), no built piece and no smoke cloud's box in between. Otherwise the
## bot remembers where it last saw it (pos, vel, yaw) and how long ago (age).
## A player waiting to respawn is hidden and known to come back at its spawn.
## Runs on the AI's own machine only, never sends or receives RPCs.

const HEIGHTS: Array[float] = [
	MeleeHitArea.CORE_BOTTOM, (MeleeHitArea.CORE_BOTTOM + MeleeHitArea.CORE_TOP) * 0.5, MeleeHitArea.CORE_TOP
]
const TINY := 1e-9

var pos := Vector3.ZERO
var vel := Vector3.ZERO
var yaw := 0.0
var age := 0.0
var seen := true


## Can the camera at `eye` see `target` (a live opponent)? `clouds`: AiSenses.clouds.
static func visible(space: PhysicsDirectSpaceState3D, eye: Vector3, target: Node3D, clouds: Array) -> bool:
	for dy: float in HEIGHTS:
		var point := target.global_position + Vector3.UP * dy
		if not MeleeHitArea.core_visible(space, eye, target, point):
			continue
		if not smoke_blocks(eye, point, clouds):
			return true
	return false


## Does the segment a -> b cross any cloud's box (SmokeThrow.cloud_box)? sim/sight.py box_hits_segment.
static func smoke_blocks(a: Vector3, b: Vector3, clouds: Array) -> bool:
	for c: Array in clouds:
		var box := SmokeThrow.cloud_box(Vector3(float(c[0]), float(c[1]), float(c[2])))
		if segment_hits_box(a, b, box.position, box.end):
			return true
	return false


static func segment_hits_box(a: Vector3, b: Vector3, lo: Vector3, hi: Vector3) -> bool:
	var d := b - a
	var t_near := -INF
	var t_far := INF
	for k in 3:
		var dk := d[k] if absf(d[k]) >= TINY else TINY
		var t1 := (lo[k] - a[k]) / dk
		var t2 := (hi[k] - a[k]) / dk
		t_near = maxf(t_near, minf(t1, t2))
		t_far = minf(t_far, maxf(t1, t2))
	return t_near <= t_far and t_far >= 0.0 and t_near <= 1.0


## Where player `p` (0 host's end, 1 the other) stands after a respawn (the sim's spawn_pos / spawn_yaw).
static func spawn_of(p: int) -> Dictionary:
	var x := 0.0 if p == 0 else SeedLayout.LINE_LENGTH - 1.0
	return {
		"pos": [x, SeedLayout.LINE_Y + SeedLayout.SPAWN_HEIGHT, 0.0],
		"vel": [0.0, 0.0, 0.0],
		"yaw": -PI / 2.0 if p == 0 else PI / 2.0,
	}


## A round starts: the opponent (snapshot form) is where everyone saw it spawn.
func reset(opp: Dictionary) -> void:
	_know(opp)
	seen = true


## At a decision, `seconds` after the last: `opp` is the opponent's true state
## (snapshot form, index `opp_index`), `in_sight` what visible() said.
func update(opp: Dictionary, opp_index: int, in_sight: bool, seconds: float) -> void:
	age += seconds
	var away := bool(opp["pending"])
	var now_seen := in_sight and not away
	if away:
		_know(spawn_of(opp_index))
	elif now_seen:
		_know(opp)
	seen = now_seen


func _know(o: Dictionary) -> void:
	pos = AiObs.vec(o["pos"])
	vel = AiObs.vec(o["vel"])
	yaw = float(o["yaw"])
	age = 0.0


## The memory as the snapshot's "memory"[me] entry (rl/mexport.py writes the same).
func as_dict() -> Dictionary:
	return {"pos": [pos.x, pos.y, pos.z], "vel": [vel.x, vel.y, vel.z], "yaw": yaw, "age": age, "seen": seen}


## A copy of `snap` with player 1 - me's position, velocity and facing where
## `me` believes them (snap["memory"][me]): what the planner works from.
static func believed(snap: Dictionary, me: int) -> Dictionary:
	var out := snap.duplicate()
	var players: Array = (snap["players"] as Array).duplicate()
	var opp: Dictionary = (players[1 - me] as Dictionary).duplicate()
	var mem: Dictionary = snap["memory"][me]
	opp["pos"] = mem["pos"]
	opp["vel"] = mem["vel"]
	opp["yaw"] = mem["yaw"]
	players[1 - me] = opp
	out["players"] = players
	return out
