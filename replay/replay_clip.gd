class_name ReplayClip
extends RefCounted

## Dev only: one replay clip, as written by the GPU simulator (sim/replay_io.py).
## A clip is a start state plus each player's input for every physics tick.
## Pure data, no scene access and no networking.
##
## JSON layout:
##   ticks:   number of physics ticks to play
##   players: optional, one entry per player (peer 1, then peer 2), each
##            null or {pos: [x, y, z], yaw: float, pitch: float}
##   pieces:  optional extra pieces on top of the starting line,
##            [[x, y, z, "floor" | "ramp:dx,0,dz"], ...]
##   actions: per player, per tick: [bits, yaw_change, pitch_change] (radians)

## Held this tick.
const BIT_FORWARD := 1
const BIT_BACK := 2
const BIT_LEFT := 4
const BIT_RIGHT := 8
const BIT_JUMP := 16
## Pressed (and released) this tick.
const BIT_ATTACK := 32
const BIT_FLOOR := 64
const BIT_RAMP := 128
const BIT_EQUIP_BAT := 256
const BIT_EQUIP_BUILD := 512
## Right click (heavy swing, or drop a smoke).
const BIT_HEAVY := 1024
## The left button let go (throws a charged grenade).
const BIT_RELEASE := 2048
const BIT_EQUIP_SMOKE := 4096
const BIT_EQUIP_IMPULSE := 8192
## The throw key (F) pressed: takes the bat out and charges a throw.
const BIT_THROW := 16384
## The throw key (F) let go: throws the bat being charged.
const BIT_THROW_RELEASE := 32768
## The items as the sim and the bots number them: one build tool, no teleports.
const ITEM_NUMBERS: Dictionary[String, int] = {
	HeldItems.BAT: 0, HeldItems.FLOOR: 1, HeldItems.RAMP: 1, HeldItems.SMOKE: 2, HeldItems.IMPULSE: 3
}

var ticks := 0
## Start state per player: {} to keep the normal spawn.
var starts: Array[Dictionary] = []
## Extra pieces: cell (Vector3) -> registry type.
var pieces: Dictionary = {}
## actions[player][tick] = [bits, yaw_change, pitch_change].
var actions: Array[Array] = []


## Reads a clip file; returns null (and prints why) when it can't.
static func load_file(path: String) -> ReplayClip:
	var text := FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		push_error("ReplayClip: can't read %s" % path)
		return null
	var clip := ReplayClip.new()
	var d := data as Dictionary
	clip.ticks = int(d.get("ticks", 0))
	for entry: Variant in d.get("players", []):
		var start: Dictionary = {}
		if entry is Dictionary:
			var e := entry as Dictionary
			var p: Array = e.get("pos", [0, 0, 0])
			start = {
				"pos": Vector3(p[0], p[1], p[2]), "yaw": float(e.get("yaw", 0.0)), "pitch": float(e.get("pitch", 0.0))
			}
		clip.starts.append(start)
	for entry: Variant in d.get("pieces", []):
		var a := entry as Array
		clip.pieces[Vector3(a[0], a[1], a[2])] = String(a[3])
	for per_player: Variant in d.get("actions", []):
		clip.actions.append(per_player as Array)
	return clip


## The action [bits, yaw_change, pitch_change] of `player_index` at `tick`.
func action(player_index: int, tick: int) -> Array:
	if player_index >= actions.size() or tick >= actions[player_index].size():
		return [0, 0.0, 0.0]
	return actions[player_index][tick] as Array


static func has_bit(bits: int, bit: int) -> bool:
	return bits & bit != 0
