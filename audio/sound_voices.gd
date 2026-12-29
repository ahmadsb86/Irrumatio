class_name SoundVoices
extends Node

## The players that sounds come out of: a fixed number, made at launch, so
## nothing is created in a fight and a busy moment can't pile up without end. When all are
## taken, or a sound already plays as often as it may, the least important and then
## the oldest makes room. A sound in the arena is heard from its place, softer with
## distance and dull from behind a floor or ramp. Local only.

## A sound begins (tests listen to this).
signal played(sound: String)

const PLACED := 28
const FLAT := 14
## How strongly a sound leans to the side it comes from.
const LEAN := 1.8
const PIECES_MASK := 8
## The most pieces in the way that count, and what each after the first takes away.
const MOST_WALLS := 3
const WALL_DB := -3.0
## A sound on a floor is not behind that floor: the line stops this short of it.
const CLEARANCE := 0.3
const FADE_TIME := 0.06
const SILENT_DB := -60.0

var _placed: Array[AudioStreamPlayer3D] = []
var _flat: Array[AudioStreamPlayer] = []
## By player: what it plays and since when.
var _sound: Dictionary[Node, String] = {}
var _since: Dictionary[Node, int] = {}
var _serial := 0


func _init() -> void:
	name = "Voices"
	for i in PLACED:
		var voice := AudioStreamPlayer3D.new()
		voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		voice.panning_strength = LEAN
		voice.max_db = 0.0  # full loudness is full loudness, however near
		add_child(voice)
		_placed.append(voice)
	for i in FLAT:
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		_flat.append(voice)


## Plays a sound with no place: the player's own body, the interface, news.
func play(sound: String, bus := SoundMixer.OWN, db := 0.0, pitch := 1.0) -> AudioStreamPlayer:
	var stream := SoundBank.pick(sound)
	if stream == null:
		return null
	var voice := _take(_flat, sound) as AudioStreamPlayer
	if voice == null:
		return null
	voice.stream = stream
	voice.bus = bus
	voice.volume_db = db
	voice.pitch_scale = _stray(sound, pitch)
	voice.play()
	played.emit(sound)
	return voice


## Plays a sound at a place in the arena.
func play_at(sound: String, at: Vector3, db := 0.0, pitch := 1.0) -> AudioStreamPlayer3D:
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.global_position.distance_to(at) > SoundBank.far(sound):
		return null
	var stream := SoundBank.pick(sound)
	if stream == null:
		return null
	var voice := _take(_placed, sound) as AudioStreamPlayer3D
	if voice == null:
		return null
	var walls := walls_between(camera.get_world_3d(), camera.global_position, at)
	voice.stream = stream
	voice.bus = SoundMixer.BEHIND if walls > 0 else SoundMixer.WORLD
	voice.volume_db = db + WALL_DB * maxi(walls - 1, 0)
	voice.pitch_scale = _stray(sound, pitch)
	voice.unit_size = SoundBank.near(sound)
	voice.max_distance = SoundBank.far(sound)
	voice.global_position = at
	voice.play()
	played.emit(sound)
	return voice


## Ends a sound softly.
func stop(voice: Node, time := FADE_TIME) -> void:
	if voice == null or not voice.get("playing"):
		return
	var was := _since.get(voice, 0) as int
	var tween := create_tween()
	tween.tween_property(voice, "volume_db", SILENT_DB, time)
	tween.tween_callback(_end.bind(voice, was))


## True while this player still plays what it was given (it may have been taken since).
func is_playing(voice: Node, sound: String) -> bool:
	return voice != null and voice.get("playing") as bool and _sound.get(voice, "") == sound


## How many built pieces stand between two places, at most MOST_WALLS.
static func walls_between(world: World3D, from: Vector3, to: Vector3) -> int:
	var way := to - from
	if way.length() <= CLEARANCE:
		return 0
	var end := to - way.normalized() * CLEARANCE
	var query := PhysicsRayQueryParameters3D.create(from, end, PIECES_MASK)
	var passed: Array[RID] = []
	for i in MOST_WALLS:
		query.exclude = passed
		var hit := world.direct_space_state.intersect_ray(query)
		if hit.is_empty():
			break
		passed.append(hit["rid"] as RID)
	return passed.size()


func busy() -> int:
	return _sound.keys().filter(func(voice: Node) -> bool: return voice.get("playing") as bool).size()


func _end(voice: Node, was: int) -> void:
	if _since.get(voice, 0) == was:
		voice.call("stop")


func _stray(sound: String, pitch: float) -> float:
	var stray := SoundBank.stray(sound)
	return pitch * randf_range(1.0 - stray, 1.0 + stray)


# A free player, or the one that matters least, or null when all matter more.
func _take(voices: Array, sound: String) -> Node:
	var free: Node = null
	var same: Array[Node] = []
	var least: Node = null
	for voice: Node in voices:
		if not voice.get("playing"):
			free = voice if free == null else free
			continue
		if _sound[voice] == sound:
			same.append(voice)
		if least == null or _weight(voice) < _weight(least):
			least = voice
	var taken := free
	if same.size() >= SoundBank.most(sound):
		same.sort_custom(func(x: Node, y: Node) -> bool: return _since[x] < _since[y])
		taken = same[0]
	elif free == null:
		if SoundBank.rank(_sound[least]) > SoundBank.rank(sound):
			return null
		taken = least
	_serial += 1
	_sound[taken] = sound
	_since[taken] = _serial
	return taken


func _weight(voice: Node) -> int:
	return SoundBank.rank(_sound[voice]) * 1000000 + _since[voice]
