class_name AiGameRecord
extends RefCounted

## Records a whole bot-v-bot game in the real game for the top-down viewer
## (python -m rl.viz --showcase): one AiVision frame per decision, with the
## score, until a side reaches `points_to_win` or `max_seconds` pass. Started
## with --ai-record=PATH on the host's bot (rl/viz/showcase.py). Runs on the
## AI's own machine only, writes one local file, never sends or receives RPCs.

const SAVE_EVERY := 100  # frames: the file stays usable if the game is stopped

var path := ""
var points_to_win := 7
var max_seconds := 600.0
var title := ""
var frames: Array = []
var _start_ms := -1
var _last_pieces := ""


static func from_args(args: PackedStringArray) -> AiGameRecord:
	var rec: AiGameRecord = null
	for arg: String in args:
		if arg.begins_with("--ai-record="):
			rec = AiGameRecord.new()
			rec.path = arg.trim_prefix("--ai-record=")
	if rec == null:
		return null
	for arg: String in args:
		if arg.begins_with("--ai-game-to="):
			rec.points_to_win = arg.trim_prefix("--ai-game-to=").to_int()
		elif arg.begins_with("--ai-game-seconds="):
			rec.max_seconds = arg.trim_prefix("--ai-game-seconds=").to_float()
		elif arg.begins_with("--ai-record-title="):
			rec.title = arg.trim_prefix("--ai-record-title=")
	return rec


## Adds a frame once both players are in; true when the game is over (and saved).
func add(frame: Dictionary, score: Array, both_in: bool) -> bool:
	if not both_in and frames.is_empty():
		return false
	if _start_ms < 0:
		_start_ms = Time.get_ticks_msec()
	var t := (Time.get_ticks_msec() - _start_ms) / 1000.0
	frame["t"] = t
	frame["score"] = score
	var key := str(frame["pieces"])
	if key == _last_pieces:
		frame["pieces"] = null  # unchanged: the viewer keeps the last list
	_last_pieces = key
	frames.append(frame)
	var over := maxi(int(score[0]), int(score[1])) >= points_to_win or t >= max_seconds
	if over or frames.size() % SAVE_EVERY == 0:
		save(score, over)
	return over


func save(score: Array, over: bool) -> void:
	var end := "" if over else ", still playing"
	var label := "%s (%d : %d%s)" % [title if not title.is_empty() else "bot v bot", score[0], score[1], end]
	var data := {"title": label, "dt": AiMacroPilot.DECISION_TICKS / 165.0, "frames": frames}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("AiGameRecord: can't write %s" % path)
		return
	f.store_string(JSON.stringify(data))
	f.close()
