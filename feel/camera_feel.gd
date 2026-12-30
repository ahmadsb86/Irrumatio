class_name CameraFeel
extends RefCounted

## Tells the owning player's camera (FeelCamera) what is happening to it: it listens to
## the movement and to the HUD's hit events, and watches the swings. A swing's hit is
## felt when the bat arrives, not when a slow connection confirms it. Reads the game,
## changes nothing in it, and never sends RPCs. PlayerHud makes it.

## Seconds from the click until the bat is where it hits (HandMoves), light and heavy.
const CONTACT: Array[float] = [0.05, 0.075]

enum Met { NOTHING, BUILD, PLAYER }

var camera: FeelCamera
var _player: Player
var _seen_attack := -1
## What a swing would have met a frame ago: a build that breaks is gone at once.
var _in_reach := Met.NOTHING
## A swing on its way: seconds until it arrives (negative: none), and what it meets.
var _arrives_in := -1.0
var _heavy := false
var _meets := Met.NOTHING
## A throw was being drawn back a frame ago: letting go of it is no swing.
var _was_charging := false


func _init(player: Player) -> void:
	_player = player
	_seen_attack = player.player_input.last_attack_ms
	camera = FeelCamera.new(player)
	player.add_child(camera)
	player.movement.landed.connect(camera.moves.land)
	player.movement.respawned.connect(camera.moves.stop)


## Hook up the HUD's events.
func listen(watcher: CombatWatcher, hits: HitFeedback) -> void:
	watcher.self_hurt.connect(_on_self_hurt)
	watcher.opponent_down.connect(_on_opponent_down)
	hits.pushed.connect(func(_from: Vector3) -> void: camera.moves.blast())


## Call once per rendered frame. `target`: whom a swing would hit now, or null.
func update(delta: float, target: Player) -> void:
	_watch_swings(target)
	if _arrives_in >= 0.0:
		_arrives_in -= delta
		if _arrives_in < 0.0:
			_arrive()
	camera.follow(delta)


func _watch_swings(target: Player) -> void:
	var reach := Met.NOTHING
	if _player.held_items.equipped == HeldItems.BAT:
		if target:
			reach = Met.PLAYER
		elif MeleeHitArea.find_piece_cell(_player) != null:
			reach = Met.BUILD
	var attack := _player.player_input.last_attack_ms
	if attack != _seen_attack:
		_seen_attack = attack
		if _player.held_items.equipped == HeldItems.BAT and not _was_charging:
			_heavy = _was_heavy()
			_arrives_in = CONTACT[int(_heavy)]
			if _heavy:
				camera.moves.wind_up()
			_meets = maxi(reach, _in_reach) as Met
	_in_reach = reach
	_was_charging = _player.player_input.is_charging()


# PlayerInput says so once it has last_attack_heavy; until then, what the hand does tells.
func _was_heavy() -> bool:
	var said: Variant = _player.player_input.get(&"last_attack_heavy")
	return said as bool if said != null else not _player.held_items.motion.is_stabbing()


func _arrive() -> void:
	if _heavy:
		camera.moves.lash()
	if _meets != Met.NOTHING:
		camera.moves.give_hit(_heavy, _meets == Met.PLAYER)


func _on_self_hurt(_amount: float, from: Vector3) -> void:
	var eye := _player.camera
	camera.moves.take_hit(_player.stun_heavy, eye.global_basis.inverse() * (from - eye.global_position))


func _on_opponent_down(_target: Player, _fell: bool, mine: bool) -> void:
	if mine:
		camera.moves.knock_out()
