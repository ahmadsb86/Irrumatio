class_name AiVision
extends RefCounted

## Writes what the bot knows at each decision as one frame of the top-down
## viewer (rl/viz/viewer.html, the same format as rl/viz/record.py), for
## `python -m rl.viz --live`. Started with --ai-vision=PATH (play_vs_ai.ps1
## -Vision). Runs on the AI's own machine only, writes one local file, never
## sends or receives RPCs.

const ITEM_COUNT := 4


## One viewer frame of `snap` (with "memory") for bot `mine`, `t` seconds into the round.
static func frame(snap: Dictionary, mine: int, t: float, option_name: String) -> Dictionary:
	var players: Array = []
	for p in 2:
		var s: Dictionary = snap["players"][p]
		var d := {
			"pos": s["pos"],
			"yaw": float(s["yaw"]),
			"hp": float(s["health"]),
			"pending": bool(s["pending"]),
			"item": int(s.get("item", 0)) % ITEM_COUNT,
			"stun": float(s.get("stun_left", 0.0)),
			"heavy": bool(s.get("stun_heavy", false)),
			"smoke": int(s.get("smoke_left", 0)),
			"impulse": int(s.get("impulse_left", 0)),
		}
		if p == mine:
			var mem: Dictionary = snap["memory"][mine]
			d["seen"] = bool(mem["seen"])
			d["mem"] = {"pos": mem["pos"], "age": float(mem["age"])}
		players.append(d)
	var pieces: Array = []
	for piece: Array in snap["pieces"]:
		var damaged := int(piece[6]) if piece.size() > 6 else 0
		pieces.append([piece[0], piece[1], piece[2], piece[3], piece[4], damaged, piece[5]])
	var clouds: Array = []
	for c: Array in snap.get("clouds", []):
		clouds.append([c[0], c[1], c[2], 0.0])
	var options: Array = ["", ""]
	options[mine] = option_name
	return {
		"t": t,
		"players": players,
		"pieces": pieces,
		"clouds": clouds,
		"grenades": [],
		"options": options,
		"bot": mine,
	}


static func write(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data))
	f.close()
