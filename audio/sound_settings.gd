class_name SoundSettings
extends RefCounted

## This player's volumes (0 to 1), kept in user://sound.cfg. Local only.

const PATH := "user://sound.cfg"
const SECTION := "volume"
const ALL := "all"
const MUSIC := "music"
const EFFECTS := "effects"
const DEFAULTS: Dictionary[String, float] = {ALL: 0.8, MUSIC: 0.8, EFFECTS: 1.0}

static var _volumes: Dictionary[String, float] = DEFAULTS.duplicate()


static func load_all(path := PATH) -> void:
	var file := ConfigFile.new()
	file.load(path)  # a missing file leaves the defaults
	for kind in DEFAULTS:
		_volumes[kind] = clampf(file.get_value(SECTION, kind, DEFAULTS[kind]) as float, 0.0, 1.0)


static func save(path := PATH) -> void:
	var file := ConfigFile.new()
	for kind in _volumes:
		file.set_value(SECTION, kind, _volumes[kind])
	file.save(path)


static func volume(kind: String) -> float:
	return _volumes[kind]


static func set_volume(kind: String, value: float) -> void:
	_volumes[kind] = clampf(value, 0.0, 1.0)
	SoundMixer.apply_volumes()


## Decibels for a slider's place: squared, since ears judge loudness that way.
static func decibels(kind: String) -> float:
	return linear_to_db(maxf(_volumes[kind] * _volumes[kind], 0.0001))
