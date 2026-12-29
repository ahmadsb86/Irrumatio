class_name SoundMixer
extends RefCounted

## The mixing desk: makes the audio buses at launch, sets the volumes, and changes
## the mix with what happens (GameSound calls update every frame):
## - big moments push the music and ambience down for a moment (duck);
## - a heavy hit, and waiting to respawn, dull the world and the music (muffle);
## - the echo grows when there are builds around and above the listener.
## Local only.

const MASTER := "Master"
const MUSIC := "Music"
const EFFECTS := "Effects"
const AMBIENCE := "Ambience"
## Everything heard from a place in the arena.
const WORLD := "World"
## The same from behind a floor or a ramp.
const BEHIND := "Behind"
## The player's own body and hands.
const OWN := "Own"
const INTERFACE := "Interface"
## Bus -> where it goes. A bus can only feed one made before it.
const ROUTES: Dictionary[String, String] = {
	MUSIC: MASTER,
	EFFECTS: MASTER,
	AMBIENCE: EFFECTS,
	WORLD: EFFECTS,
	BEHIND: WORLD,
	OWN: EFFECTS,
	INTERFACE: EFFECTS,
}
## The music sits under everything that tells the player something.
const MUSIC_TRIM_DB := -7.0
const BEHIND_CUTOFF := 1100.0
const BEHIND_DB := -4.0
const OPEN_CUTOFF := 20000.0
const MUFFLED_CUTOFF := 650.0
const CEILING_DB := -1.0
const DUCK_IN := 40.0  # decibels a second
const DUCK_OUT := 7.0
## How fast (share a second) the dullness comes and clears.
const MUFFLE_IN := 9.0
const MUFFLE_OUT := 1.6
const ECHO_SPEED := 1.5
const ECHO_LEAST := 0.03
const ECHO_MOST := 0.2
const ROOM_LEAST := 0.25
const ROOM_MOST := 0.6

static var _world_filter: AudioEffectLowPassFilter
static var _music_filter: AudioEffectLowPassFilter
static var _echo: AudioEffectReverb

var _duck_db := 0.0
var _duck_target := 0.0
var _duck_left := 0.0
var _muffled := 0.0
var _enclosed := 0.0


## Makes the buses, once; later calls find them there.
static func make_buses() -> void:
	if AudioServer.get_bus_index(MUSIC) >= 0:
		return
	for bus in ROUTES:
		var at := AudioServer.bus_count
		AudioServer.add_bus(at)
		AudioServer.set_bus_name(at, bus)
		AudioServer.set_bus_send(at, ROUTES[bus])
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = CEILING_DB
	AudioServer.add_bus_effect(AudioServer.get_bus_index(MASTER), limiter)
	_music_filter = _low_pass(MUSIC, OPEN_CUTOFF)
	_world_filter = _low_pass(WORLD, OPEN_CUTOFF)
	_echo = AudioEffectReverb.new()
	_echo.damping = 0.7
	_echo.hipass = 0.25
	_echo.spread = 0.8
	_echo.dry = 1.0
	_echo.wet = ECHO_LEAST
	_echo.room_size = ROOM_LEAST
	AudioServer.add_bus_effect(AudioServer.get_bus_index(WORLD), _echo)
	_low_pass(BEHIND, BEHIND_CUTOFF)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(BEHIND), BEHIND_DB)
	apply_volumes()


static func _low_pass(bus: String, cutoff: float) -> AudioEffectLowPassFilter:
	var filter := AudioEffectLowPassFilter.new()
	filter.cutoff_hz = cutoff
	filter.resonance = 0.4
	filter.db = AudioEffectFilter.FILTER_12DB
	AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), filter)
	return filter


static func apply_volumes() -> void:
	_set_volume(MASTER, SoundSettings.ALL, 0.0)
	_set_volume(MUSIC, SoundSettings.MUSIC, MUSIC_TRIM_DB)
	_set_volume(EFFECTS, SoundSettings.EFFECTS, 0.0)


static func _set_volume(bus: String, kind: String, trim_db: float) -> void:
	var at := AudioServer.get_bus_index(bus)
	if at < 0:
		return  # a game without sound (headless)
	AudioServer.set_bus_volume_db(at, SoundSettings.decibels(kind) + trim_db)
	AudioServer.set_bus_mute(at, is_zero_approx(SoundSettings.volume(kind)))


## Music and ambience down by `amount_db` (a positive number) for `seconds`.
func duck(amount_db: float, seconds: float) -> void:
	_duck_target = maxf(_duck_target if _duck_left > 0.0 else 0.0, amount_db)
	_duck_left = maxf(_duck_left, seconds)


## Everything goes dull at once and clears by itself.
func stun(strength: float) -> void:
	_muffled = maxf(_muffled, strength)


func update(delta: float, dull: bool, enclosed: float) -> void:
	_duck_left -= delta
	var target := _duck_target if _duck_left > 0.0 else 0.0
	_duck_db = move_toward(_duck_db, target, (DUCK_IN if target > _duck_db else DUCK_OUT) * delta)
	var music := AudioServer.get_bus_index(MUSIC)
	AudioServer.set_bus_volume_db(music, SoundSettings.decibels(SoundSettings.MUSIC) + MUSIC_TRIM_DB - _duck_db)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(AMBIENCE), -_duck_db)
	if dull:
		_muffled = move_toward(_muffled, 1.0, MUFFLE_IN * delta)
	else:
		_muffled = move_toward(_muffled, 0.0, MUFFLE_OUT * delta)
	# Even steps in pitch, not in hertz, or all of the change would be in its last moment.
	var cutoff := OPEN_CUTOFF * pow(MUFFLED_CUTOFF / OPEN_CUTOFF, _muffled)
	if not is_equal_approx(cutoff, _world_filter.cutoff_hz):
		_world_filter.cutoff_hz = cutoff
		_music_filter.cutoff_hz = cutoff
	if not is_equal_approx(_enclosed, enclosed):
		_enclosed = move_toward(_enclosed, enclosed, ECHO_SPEED * delta)
		_echo.wet = lerpf(ECHO_LEAST, ECHO_MOST, _enclosed)
		_echo.room_size = lerpf(ROOM_LEAST, ROOM_MOST, _enclosed)


func music_dip() -> float:
	return _duck_db


func muffled() -> float:
	return _muffled
