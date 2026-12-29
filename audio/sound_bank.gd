class_name SoundBank
extends RefCounted

## Every sound of the game: its recordings (audio/sounds, loaded once at launch so
## none is loaded in the middle of a fight) and how it is played. How loud sounds are
## against each other is in the files themselves (audio/source/make_effects.py), so
## the numbers here only say how far they carry and what gives way.

const FOLDER := "res://audio/sounds/"
const EXTENSION := ".res"

## Which sounds make room when too many play: the higher stays.
enum Rank { DETAIL, NORMAL, IMPORTANT }

## Name -> [metres at which it has its full loudness, metres at which it is gone, Rank,
## how many at once, how far its pitch strays (share)]. Played without a place, only the
## last three count.
const PLAYED: Dictionary[String, Array] = {
	"swing_light": [2.0, 16.0, Rank.NORMAL, 3, 0.05],
	"swing_heavy": [2.5, 20.0, Rank.NORMAL, 3, 0.04],
	"swing_fist": [2.0, 14.0, Rank.NORMAL, 3, 0.05],
	"hit_light": [5.0, 45.0, Rank.IMPORTANT, 3, 0.04],
	"hit_heavy": [6.0, 55.0, Rank.IMPORTANT, 3, 0.03],
	"hit_fist": [4.0, 35.0, Rank.IMPORTANT, 3, 0.05],
	"hurt": [4.0, 30.0, Rank.IMPORTANT, 2, 0.03],
	"knockout": [8.0, 60.0, Rank.IMPORTANT, 2, 0.03],
	"throw": [2.5, 22.0, Rank.NORMAL, 2, 0.05],
	"charge": [2.0, 10.0, Rank.NORMAL, 2, 0.0],
	"bat_whirl": [3.0, 25.0, Rank.IMPORTANT, 2, 0.0],
	"bat_land": [3.5, 30.0, Rank.NORMAL, 2, 0.05],
	"grenade_land": [3.5, 28.0, Rank.IMPORTANT, 3, 0.05],
	"smoke_pop": [4.0, 35.0, Rank.IMPORTANT, 2, 0.04],
	"smoke_end": [3.0, 14.0, Rank.DETAIL, 2, 0.04],
	"impulse": [6.0, 55.0, Rank.IMPORTANT, 3, 0.03],
	"step_clay": [2.6, 17.0, Rank.NORMAL, 4, 0.06],
	"step_stone": [2.6, 17.0, Rank.NORMAL, 4, 0.06],
	"step_ramp": [2.6, 17.0, Rank.NORMAL, 4, 0.06],
	"step_teleport": [2.6, 17.0, Rank.NORMAL, 4, 0.03],
	"step_cracked": [2.8, 18.0, Rank.NORMAL, 4, 0.06],
	"hop": [2.6, 18.0, Rank.NORMAL, 3, 0.05],
	"land": [2.8, 20.0, Rank.NORMAL, 3, 0.05],
	"land_hard": [3.5, 28.0, Rank.IMPORTANT, 2, 0.04],
	"slide": [3.0, 24.0, Rank.IMPORTANT, 2, 0.04],
	"fall_wind": [2.0, 10.0, Rank.NORMAL, 1, 0.0],
	"build_floor": [3.0, 32.0, Rank.NORMAL, 4, 0.05],
	"build_ramp": [3.0, 32.0, Rank.NORMAL, 4, 0.05],
	"build_no": [1.0, 5.0, Rank.DETAIL, 1, 0.03],
	"crack": [4.0, 38.0, Rank.IMPORTANT, 3, 0.05],
	"break": [5.0, 48.0, Rank.IMPORTANT, 4, 0.05],
	"teleport_place": [3.0, 28.0, Rank.IMPORTANT, 2, 0.0],
	"teleport_lift": [3.0, 28.0, Rank.IMPORTANT, 2, 0.0],
	"teleport_go": [4.5, 40.0, Rank.IMPORTANT, 3, 0.0],
	"equip": [1.0, 5.0, Rank.DETAIL, 2, 0.05],
	"equip_bat": [1.0, 5.0, Rank.DETAIL, 1, 0.03],
	"ui_hover": [1.0, 5.0, Rank.DETAIL, 2, 0.04],
	"ui_press": [1.0, 5.0, Rank.IMPORTANT, 2, 0.03],
	"ui_back": [1.0, 5.0, Rank.IMPORTANT, 1, 0.02],
	"ui_slider": [1.0, 5.0, Rank.DETAIL, 2, 0.03],
	"shop_open": [1.0, 5.0, Rank.NORMAL, 1, 0.02],
	"shop_close": [1.0, 5.0, Rank.NORMAL, 1, 0.02],
	"buy": [1.0, 5.0, Rank.IMPORTANT, 3, 0.02],
	"refund": [1.0, 5.0, Rank.IMPORTANT, 2, 0.02],
	"coin": [1.0, 5.0, Rank.DETAIL, 2, 0.03],
	"brick": [1.0, 5.0, Rank.DETAIL, 2, 0.05],
	"count": [1.0, 5.0, Rank.IMPORTANT, 1, 0.0],
	"count_go": [1.0, 5.0, Rank.IMPORTANT, 1, 0.0],
	"joined": [1.0, 5.0, Rank.NORMAL, 1, 0.0],
	"left": [1.0, 5.0, Rank.NORMAL, 1, 0.0],
	"flag_taken_ours": [1.0, 5.0, Rank.IMPORTANT, 1, 0.0],
	"flag_taken_theirs": [1.0, 5.0, Rank.IMPORTANT, 1, 0.0],
	"flag_dropped": [1.0, 5.0, Rank.IMPORTANT, 2, 0.0],
	"flag_home": [1.0, 5.0, Rank.IMPORTANT, 2, 0.0],
	"capture_ours": [1.0, 5.0, Rank.IMPORTANT, 1, 0.0],
	"capture_theirs": [1.0, 5.0, Rank.IMPORTANT, 1, 0.0],
	"win": [1.0, 5.0, Rank.IMPORTANT, 1, 0.0],
	"lose": [1.0, 5.0, Rank.IMPORTANT, 1, 0.0],
	"mint_taken": [1.0, 5.0, Rank.IMPORTANT, 2, 0.0],
	"mint_lost": [1.0, 5.0, Rank.IMPORTANT, 2, 0.0],
	"ambience_leaves": [6.0, 40.0, Rank.DETAIL, 1, 0.08],
	"ambience_bird": [12.0, 90.0, Rank.DETAIL, 2, 0.05],
	"ambience_chime": [10.0, 80.0, Rank.DETAIL, 1, 0.0],
}
## Played by MusicDirector and Ambience, which mix them themselves.
const STEMS: Array[String] = ["music_pad", "music_bells", "music_marimba", "music_bass", "music_drive"]
const WIND := "ambience_wind"

static var _streams: Dictionary[String, Array] = {}
static var _last: Dictionary[String, int] = {}


## Loads everything. Files are name.res, or name_1.res, name_2.res... for a sound
## with several recordings.
static func load_all() -> void:
	if not _streams.is_empty():
		return
	for sound: String in PLAYED.keys() + STEMS + [WIND]:
		var found: Array[AudioStream] = []
		if ResourceLoader.exists(FOLDER + sound + EXTENSION):
			found.append(load(FOLDER + sound + EXTENSION) as AudioStream)
		var i := 1
		while ResourceLoader.exists("%s%s_%d%s" % [FOLDER, sound, i, EXTENSION]):
			found.append(load("%s%s_%d%s" % [FOLDER, sound, i, EXTENSION]) as AudioStream)
			i += 1
		_streams[sound] = found


static func all(sound: String) -> Array:
	return _streams.get(sound, [])


## One of the sound's recordings, never the same twice in a row, or null.
static func pick(sound: String) -> AudioStream:
	var takes := all(sound)
	if takes.is_empty():
		return null
	var at := randi() % takes.size()
	if takes.size() > 1 and at == _last.get(sound, -1):
		at = (at + 1 + randi() % (takes.size() - 1)) % takes.size()
	_last[sound] = at
	return takes[at] as AudioStream


static func near(sound: String) -> float:
	return PLAYED[sound][0]


static func far(sound: String) -> float:
	return PLAYED[sound][1]


static func rank(sound: String) -> int:
	return PLAYED[sound][2]


static func most(sound: String) -> int:
	return PLAYED[sound][3]


static func stray(sound: String) -> float:
	return PLAYED[sound][4]
