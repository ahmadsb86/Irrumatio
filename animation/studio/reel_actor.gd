class_name ReelActor
extends Node

## Dev only (reel.gd): plays an opponent. A hidden body runs the real movement
## code; its state reaches the shown player late and unevenly, as over the network.

const JITTER := 0.012

var shown: Player
var ghost: CharacterBody3D
var movement: PlayerMovement
var _delay := 0.0
var _clock := 0.0
## What is on its way: [arrival time, callable].
var _mail: Array[Array] = []
var _dice := RandomNumberGenerator.new()


func start(player: Player, at: Vector3, yaw: float, delay: float) -> void:
	shown = player
	_delay = delay
	_dice.seed = 7
	ghost = CharacterBody3D.new()
	add_child(ghost)
	ghost.global_position = at
	ghost.rotation.y = yaw
	var camera := Camera3D.new()
	ghost.add_child(camera)
	camera.current = false
	var hud := CanvasLayer.new()
	ghost.add_child(hud)
	movement = PlayerMovement.new(ghost, camera, hud)
	movement.keys.scripted = true
	movement.slide.left = 99
	shown.global_position = at
	shown.rotation.y = yaw
	_deliver(at, Vector3.ZERO, yaw, "idle")


func _physics_process(delta: float) -> void:
	_clock += delta
	movement.physics_step(delta)
	var state := PlayerAnimation.state_for(ghost.velocity, ghost.rotation.y, movement.on_floor(), movement.slide.active)
	_post(_deliver.bind(ghost.global_position, ghost.velocity, ghost.rotation.y, state))
	while not _mail.is_empty() and float(_mail[0][0]) <= _clock:
		var next := _mail.pop_front() as Array
		(next[1] as Callable).call()


func act(word: String, text: String) -> void:
	match word:
		"hit", "hitheavy":
			var from := text.split_floats(",")
			var push := Vector3(-from[0], 0.35, -from[1]).normalized() * MeleeHitArea.KNOCKBACK_STRENGTH
			ghost.velocity += push
			movement.start_knockback()
			shown.set_stunned(AttackRules.STUN_TIME, word == "hitheavy")
			shown.animation.body.struck()
		"die":
			shown.respawn_countdown(PlayerHealth.RESPAWN_DELAY)
		_:
			_post(_perform.bind(word, text))


# Moves of the hands, and what is in them.
func _perform(word: String, text: String) -> void:
	var body := shown.animation.body
	match word:
		"light":
			body.play(BodyMotion.Move.LIGHT)
		"heavy":
			body.play(BodyMotion.Move.HEAVY)
		"throw", "hold":
			body.play(BodyMotion.Move.DRAW)
		"release":
			body.play(BodyMotion.Move.THROW)
			body.hold("")
		"floor", "ramp":
			body.play(BodyMotion.Move.PLACE)
		"look":
			body.weight.look = deg_to_rad(text.to_float())
		"fists":
			body.hold("")
		_:
			body.hold(word)


func _post(what: Callable) -> void:
	var when := _clock + _delay + _dice.randf() * JITTER
	if not _mail.is_empty():
		when = maxf(when, float(_mail[-1][0]))
	_mail.append([when, what])


func _deliver(at: Vector3, velocity: Vector3, yaw: float, state: String) -> void:
	shown.sync_position = at
	shown.sync_velocity = velocity
	shown.sync_rotation = yaw
	shown.playback_path = state
