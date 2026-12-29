class_name CombatSounds
extends RefCounted

## Hits, knockouts and falls, as this player's CombatWatcher reports them, and players
## coming and going. Owning peer only; it reads, and changes nothing.

const HIT_DUCK_DB := 2.0
const BIG_DUCK_DB := 6.0
const HIT_DUCK_TIME := 0.15
const BIG_DUCK_TIME := 0.7
## Heard through the void, or under one's own hurt.
const FALLEN_DB := -4.0

var _me: Player
var _voices: SoundVoices
var _mixer: SoundMixer


func _init(me: Player, voices: SoundVoices, mixer: SoundMixer) -> void:
	_me = me
	_voices = voices
	_mixer = mixer
	var watcher := me.player_hud.combat_watcher
	watcher.opponent_hurt.connect(_on_opponent_hurt)
	watcher.opponent_down.connect(_on_opponent_down)
	watcher.self_hurt.connect(_on_self_hurt)
	watcher.self_down.connect(_on_self_down)
	watcher.player_joined.connect(func(_player: Player) -> void: _voices.play("joined", SoundMixer.INTERFACE))
	watcher.player_left.connect(func(_name: String) -> void: _voices.play("left", SoundMixer.INTERFACE))


func _on_opponent_hurt(target: Player, amount: float, _mine: bool) -> void:
	_voices.play_at(hit_sound(amount, target.stun_heavy), target.global_position)
	_mixer.duck(HIT_DUCK_DB, HIT_DUCK_TIME)


func _on_self_hurt(amount: float, _from: Vector3) -> void:
	_voices.play("hurt")
	_voices.play(hit_sound(amount, _me.stun_heavy), SoundMixer.OWN, FALLEN_DB)
	_mixer.duck(HIT_DUCK_DB, HIT_DUCK_TIME)


func _on_opponent_down(target: Player, fell: bool, _mine: bool) -> void:
	# The body is already gone, and one that fell is far below: news more than a place.
	if fell:
		_voices.play("knockout", SoundMixer.BEHIND, FALLEN_DB)
	else:
		_voices.play_at("knockout", target.global_position)
	_mixer.duck(BIG_DUCK_DB, BIG_DUCK_TIME)


func _on_self_down(_fell: bool) -> void:
	_voices.play("knockout", SoundMixer.OWN, FALLEN_DB)
	_mixer.duck(BIG_DUCK_DB, BIG_DUCK_TIME)


## Fists do less than any bat, so the harm tells them apart.
static func hit_sound(amount: float, heavy: bool) -> String:
	if amount <= PlayerHealth.FIST_DAMAGE:
		return "hit_fist"
	return "hit_heavy" if heavy else "hit_light"
