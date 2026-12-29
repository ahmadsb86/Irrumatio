class_name Ambience
extends Node

## The evening air round the arena: a slow wind, stronger near an edge or high up, and
## now and then a bird, leaves or clay chimes somewhere off to a side. Kept well under
## everything else, and sparse, so it never hides a footstep. Local only.

const WIND_DB := 0.0
const HIGH_DB := 4.0
## Metres over the starting level that count as high up.
const HIGH := 4.0
const SMOOTH := 0.8
## Seconds between two of the far sounds.
const LEAST_WAIT := 6.0
const MOST_WAIT := 17.0
const FAR_SOUNDS: Array[String] = ["ambience_bird", "ambience_bird", "ambience_leaves", "ambience_chime"]
const NEAREST := 14.0
const FURTHEST := 30.0

var _voices: SoundVoices
var _wind := AudioStreamPlayer.new()
var _wait := LEAST_WAIT


func _init(voices: SoundVoices) -> void:
	name = "Ambience"
	_voices = voices


func _ready() -> void:
	_wind.stream = SoundBank.pick(SoundBank.WIND)
	_wind.bus = SoundMixer.AMBIENCE
	_wind.volume_db = SoundVoices.SILENT_DB
	add_child(_wind)


func update(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _wind.stream == null:
		return
	if not _wind.playing:
		_wind.play()
	var height := clampf((camera.global_position.y - SeedLayout.LINE_Y) / HIGH, 0.0, 1.0)
	_wind.volume_db = lerpf(_wind.volume_db, WIND_DB + HIGH_DB * height, minf(SMOOTH * delta, 1.0))
	_wait -= delta
	if _wait <= 0.0:
		_wait = randf_range(LEAST_WAIT, MOST_WAIT)
		var way := Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)
		var at := camera.global_position + way * randf_range(NEAREST, FURTHEST) + Vector3.UP * randf_range(-3.0, 4.0)
		var voice := _voices.play_at(FAR_SOUNDS.pick_random() as String, at)
		if voice:
			voice.bus = SoundMixer.AMBIENCE
