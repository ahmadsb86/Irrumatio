class_name MusicDirector
extends Node

## The music: one tune in parts that always play together, in step, and are faded in
## and out with the match. A quiet harmony while shopping, a light pulse in play, the
## drums once a flag is on the move, more when a team is one capture from winning. In
## calm play the parts take turns and sometimes all rest, so an hour of it
## doesn't wear. Local only.

enum Mood { SILENT, MENU, WAITING, PLAY, CLOSE, FLAG }

const PAD := 0
const BELLS := 1
const MARIMBA := 2
const BASS := 3
const DRIVE := 4
const OFF := -60.0
## Mood -> decibels of each part, in the order of SoundBank.STEMS.
const LEVELS: Dictionary[int, Array] = {
	Mood.SILENT: [OFF, OFF, OFF, OFF, OFF],
	Mood.MENU: [0.0, 0.0, OFF, OFF, OFF],
	Mood.WAITING: [0.0, OFF, OFF, -9.0, OFF],
	Mood.PLAY: [-3.0, OFF, 0.0, 0.0, OFF],
	Mood.CLOSE: [-2.0, 0.0, 0.0, 0.0, -9.0],
	Mood.FLAG: [-1.0, 0.0, 0.0, 0.0, 0.0],
}
## Calm play goes round these, one a time through the tune.
const ROUND: Array[Array] = [
	[-3.0, OFF, 0.0, 0.0, OFF],
	[-3.0, 0.0, 0.0, 0.0, OFF],
	[-3.0, OFF, OFF, -3.0, OFF],
	[-6.0, OFF, 0.0, OFF, OFF],
	[OFF, OFF, OFF, OFF, OFF],
]
## Decibels a second: what comes in is there soon, what goes takes its time.
const RISE := 40.0
const FALL := 12.0

var mood := Mood.SILENT
var _player := AudioStreamPlayer.new()
var _parts := AudioStreamSynchronized.new()
var _levels: Array[float] = [OFF, OFF, OFF, OFF, OFF]
var _length := 1.0
var _calm_time := 0.0


func _init() -> void:
	name = "Music"


func _ready() -> void:
	_parts.stream_count = SoundBank.STEMS.size()
	for i in SoundBank.STEMS.size():
		var takes := SoundBank.all(SoundBank.STEMS[i])
		if takes.is_empty():
			return  # no music without all of its parts
		var stem := takes[0] as AudioStream
		_length = stem.get_length()
		_parts.set_sync_stream(i, stem)
		_parts.set_sync_stream_volume(i, OFF)
	_player.stream = _parts
	_player.bus = SoundMixer.MUSIC
	add_child(_player)


func update(delta: float, new_mood: Mood) -> void:
	if new_mood != mood:
		mood = new_mood
	if mood == Mood.PLAY:
		_calm_time += delta
	if _player.stream == null:
		return
	if not _player.playing and mood != Mood.SILENT:
		_player.play()
	var wanted := levels_for(mood, _calm_time, _length)
	for i in _levels.size():
		var target := wanted[i] as float
		var next := move_toward(_levels[i], target, (RISE if target > _levels[i] else FALL) * delta)
		if next != _levels[i]:
			_levels[i] = next
			_parts.set_sync_stream_volume(i, next)


## The parts' levels in a mood, after this long in calm play.
static func levels_for(in_mood: Mood, calm_time: float, length: float) -> Array:
	if in_mood == Mood.PLAY:
		return ROUND[int(calm_time / length) % ROUND.size()]
	return LEVELS[in_mood]


## What the match calls for now. `me` is null outside a game.
static func mood_of(me: Player) -> Mood:
	if me == null:
		return Mood.MENU
	var state := MatchState.of(me.get_tree())
	if not state.match_running:
		return Mood.MENU  # alone, waiting for someone
	if me.movement.respawn_left > 0.0:
		return Mood.WAITING
	if MatchState.Flag.CARRIED in state.flag_state or MatchState.Flag.DROPPED in state.flag_state:
		return Mood.FLAG
	if MatchSounds.points(me.get_tree()).max() >= MatchRules.CAPTURES_TO_WIN - 1:
		return Mood.CLOSE
	return Mood.PLAY
