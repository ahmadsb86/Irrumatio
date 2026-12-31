class_name GameSound
extends Node

## All of the game's sound, started by one line in main.gd. One per machine, at
## /root/GameSound; it stays through leaving and joining, so the music doesn't break off. It
## only listens: to signals and to what this machine already knows of the match. It
## never sends RPCs and changes no state of the game.
##
## What it is made of: SoundMixer (buses), SoundVoices (the players), SoundBank (the
## recordings); PlayerSounds, OwnSounds, CombatSounds, ArenaSounds and MatchSounds say
## what is heard; MusicDirector and Ambience go on by themselves.

const NODE_NAME := "GameSound"
## The sound is looked after this often (seconds), not every frame of a fast game: it is mixed
## in longer pieces than this anyway.
const LOOK_EVERY := 0.005
## The room round the listener is looked at this often (seconds), this far (cells).
const ROOM_WAIT := 0.25
const ROOM_REACH := 2
## This many pieces round the listener is as closed in as it gets.
const ROOM_FULL := 14.0

var voices := SoundVoices.new()
var mixer := SoundMixer.new()
var _music := MusicDirector.new()
var _ambience := Ambience.new(voices)
var _me: Player
var _own: OwnSounds
var _combat: CombatSounds
var _match: MatchSounds
var _arena: ArenaSounds
## By the player's instance id.
var _bodies: Dictionary[int, PlayerSounds] = {}
var _room_wait := 0.0
var _since_look := 0.0
var _enclosed := 0.0


## Starts the sound once per launch. Not in a game without a window: bots and checks.
static func start(tree: SceneTree) -> void:
	SoundSettings.load_all()
	if DisplayServer.get_name() == "headless" or tree.root.has_node(NODE_NAME):
		return
	tree.root.add_child.call_deferred(GameSound.new())


## A sound of the interface, from anywhere; silent when there is no sound.
static func press(sound := "ui_press") -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var here := tree.root.get_node_or_null(NODE_NAME) as GameSound
	if here:
		here.voices.play(sound, SoundMixer.INTERFACE)


func _init() -> void:
	name = NODE_NAME
	SoundMixer.make_buses()
	SoundBank.load_all()


func _ready() -> void:
	add_child(voices)
	add_child(_music)
	add_child(_ambience)
	_arena = ArenaSounds.new(get_tree(), voices, mixer)
	get_tree().node_added.connect(_on_node_added)


func _input(event: InputEvent) -> void:
	if _own and is_instance_valid(_me):
		var press := Keybinds.translate(event)
		if press:
			_own.on_input(press)


func _process(delta: float) -> void:
	if not GameSession.launched:
		return  # the loading screen
	_since_look += delta
	if _since_look < LOOK_EVERY:
		return
	delta = _since_look
	_since_look = 0.0
	var me := _find_me()
	if me != _me or (_me == null and _own != null):
		_change_player(me)
	if _me:
		_own.update()
		_match.update(delta)
		_arena.update(delta)
		_update_bodies(delta)
		_look_around(delta)
	mixer.update(delta, _me != null and _own.is_waiting(), _enclosed)
	_music.update(delta, MusicDirector.mood_of(_me))
	_ambience.update(delta)


## The player this machine plays, or null outside a game.
func _find_me() -> Player:
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player := node as Player
		if player and player.player_hud and not player.is_queued_for_deletion():
			return player
	return null


func _change_player(me: Player) -> void:
	if _own:
		_own.stop()
	_own = null
	_combat = null
	_match = null
	_enclosed = 0.0
	_bodies.clear()
	_arena.forget()
	_me = me
	if me:
		_own = OwnSounds.new(me, voices, mixer)
		_combat = CombatSounds.new(me, voices, mixer)
		_match = MatchSounds.new(me, voices, mixer)


func _update_bodies(delta: float) -> void:
	var here: Dictionary[int, bool] = {}
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player := node as Player
		if player == null or player.movement == null:
			continue
		var id := player.get_instance_id()
		here[id] = true
		if not _bodies.has(id):
			_bodies[id] = PlayerSounds.new(player, voices, player == _me)
		_bodies[id].update(delta)
	for id: int in _bodies.keys():
		if not here.has(id):
			_bodies.erase(id)


func _look_around(delta: float) -> void:
	_room_wait -= delta
	if _room_wait > 0.0:
		return
	_room_wait = ROOM_WAIT
	_enclosed = enclosure(_me.camera.global_position, BuildWorld.of(get_tree()).registry)


## 0 in the open to 1 among builds. A piece overhead closes a place in more than
## one beside it; the floor underfoot doesn't.
static func enclosure(ear: Vector3, registry: Dictionary) -> float:
	var centre := ear.round()
	var found := 0.0
	for x in range(-ROOM_REACH, ROOM_REACH + 1):
		for z in range(-ROOM_REACH, ROOM_REACH + 1):
			for y in range(1, ROOM_REACH + 2):
				if registry.has(centre + Vector3(x, y, z)):
					found += 2.0 if x == 0 and z == 0 else 1.0
	return clampf(found / ROOM_FULL, 0.0, 1.0)


func _on_node_added(node: Node) -> void:
	if _me and is_instance_valid(_me):
		_arena.on_node_added(node)
