class_name MatchSounds
extends RefCounted

## News of the match, the same loudness wherever it happens: flags, captures, mints,
## winning and losing. It listens to this machine's MatchState and the players' points,
## and says what they mean for this player's team.

## A flag also goes home in a capture, and that news arrives in pieces: wait this long
## (seconds) to see which it was.
const SETTLE := 0.12
## A new match sends every flag home and frees every mint: no news in that.
const START_QUIET := 1.0
const NEWS_DUCK_DB := 5.0
const NEWS_DUCK_TIME := 1.0
const END_DUCK_DB := 40.0

var _me: Player
var _tree: SceneTree
var _voices: SoundVoices
var _mixer: SoundMixer
var _state: MatchState
var _team := 0
var _flags: Array[int] = []
var _mints: Dictionary[Vector3, int] = {}
var _points: Array[int] = [0, 0]
var _home_wait := -1.0
var _coin_wait := 0.0
var _won := false


func _init(me: Player, voices: SoundVoices, mixer: SoundMixer) -> void:
	_me = me
	_tree = me.get_tree()
	_voices = voices
	_mixer = mixer
	_team = SeedLayout.team_of(str(me.name).to_int())
	_state = MatchState.of(_tree)
	_state.flag_changed.connect(_on_flag)
	_state.mint_changed.connect(_on_mint)
	_state.mint_paid.connect(_on_paid)
	_flags = _state.flag_state.duplicate()
	_mints = _state.mint_owner.duplicate()
	_points = points(_tree)


## Captures by team.
static func points(tree: SceneTree) -> Array[int]:
	var out: Array[int] = [0, 0]
	for node: Node in tree.get_nodes_in_group("players"):
		out[SeedLayout.team_of(str(node.name).to_int())] += (node as Player).points
	return out


## Call once per frame.
func update(delta: float) -> void:
	_coin_wait -= delta
	var now := points(_tree)
	for team in MatchRules.TEAMS:
		if now[team] > _points[team]:
			_captured(team, now[team] >= MatchRules.CAPTURES_TO_WIN)
	_points = now
	if _home_wait > 0.0:
		_home_wait -= delta
		if _home_wait <= 0.0:
			_news("flag_home")


func _captured(team: int, last: bool) -> void:
	_home_wait = -1.0
	var ours := team == _team
	if last:
		_voices.play("win" if ours else "lose", SoundMixer.INTERFACE)
		_mixer.duck(END_DUCK_DB, MatchRules.WIN_TIME)
	else:
		_news("capture_ours" if ours else "capture_theirs")


func _news(sound: String) -> void:
	_voices.play(sound, SoundMixer.INTERFACE)
	_mixer.duck(NEWS_DUCK_DB, NEWS_DUCK_TIME)


func _on_flag(team: int) -> void:
	var before := _flags[team]
	var now := _state.flag_state[team]
	_flags[team] = now
	if now == before:
		return
	match now:
		MatchState.Flag.CARRIED:
			_news("flag_taken_theirs" if team == _team else "flag_taken_ours")
		MatchState.Flag.DROPPED:
			_news("flag_dropped")
		_:
			if not _just_started():
				_home_wait = SETTLE


func _on_mint(cell: Vector3) -> void:
	var before: int = _mints.get(cell, MatchRules.NO_TEAM)
	var now := _state.mint_owner[cell]
	_mints[cell] = now
	if now == before or _just_started():
		return
	if now == _team:
		_voices.play("mint_taken", SoundMixer.INTERFACE)
	elif before == _team:
		_voices.play("mint_lost", SoundMixer.INTERFACE)


## Several mints may pay together: that is one sound.
func _on_paid(cell: Vector3) -> void:
	if _state.mint_owner[cell] == _team and _coin_wait <= 0.0 and _me.movement.respawn_left <= 0.0:
		_coin_wait = SETTLE
		_voices.play("coin", SoundMixer.INTERFACE)


func _just_started() -> bool:
	return _state.match_time < START_QUIET
