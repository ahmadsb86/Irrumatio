class_name GraphicsGuard
extends Node

## Lowers the graphics (Graphics.level) one step when the card is too slow for them:
## what a card is called says little about how fast it is. Only for this launch, and
## never back up, so the picture doesn't keep changing. Every peer for itself, no RPCs.

## Milliseconds the card may take for a frame, before it is too slow for 60 a second.
const MOST_MS := 14.0
## Frames looked at together, and how many such looks in a row must be too slow.
const FRAMES := 180
const LOOKS := 3
## Seconds after a start or a change that don't count.
const SETTLE := 4.0

var _times: Array[float] = []
var _slow := 0
var _wait := SETTLE


func _ready() -> void:
	set_process(DisplayServer.get_name() != "headless")
	RenderingServer.viewport_set_measure_render_time(get_window().get_viewport_rid(), true)


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0 or not get_window().has_focus():
		return
	# A frame can't be shorter than the card's work for it. Only then is the card asked, because
	# the answer comes from the drawing thread and the game stands still for it.
	var took := delta * 1000.0
	if took > MOST_MS:
		took = RenderingServer.viewport_get_measured_render_time_gpu(get_window().get_viewport_rid())
	_times.append(took)
	if _times.size() < FRAMES:
		return
	_slow = _slow + 1 if too_slow(_times) else 0
	_times.clear()
	if _slow >= LOOKS:
		_slow = 0
		_lower()


## Whether half of these frames took too long: one long frame says nothing.
static func too_slow(times: Array[float]) -> bool:
	var sorted := times.duplicate()
	sorted.sort()
	return sorted[sorted.size() >> 1] > MOST_MS


func _lower() -> void:
	if Graphics.level <= Graphics.Level.LOW:
		set_process(false)
		return
	Graphics.level = (Graphics.level - 1) as Graphics.Level
	Graphics.apply(get_window(), true)
	_wait = SETTLE
