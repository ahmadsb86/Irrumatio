class_name PlayerSounds
extends RefCounted

## One player's body: footsteps on whatever they walk on, hops, landings, slides. It
## watches how the body moves, which every machine knows of every player, so an
## opponent is heard coming. This player's own are played close and softly, the
## opponent's from where they are and a bit louder, since those tell something.

## Metres between two steps, and until the first from standing. Every second footfall of
## an opponent's body at a run is this far apart too, so equal speeds sound equal.
const STRIDE := 0.99
const FIRST_STEP := 0.25
## Slower than this (m/s) is standing or being nudged.
const WALKING := 0.7
const HOP_SPEED := 2.0
const LAND_SPEED := 2.5
const HARD_SPEED := 7.5
const SLIDE_SPEED := 6.5
## A slide slows below its full speed before it is over.
const SLIDE_AGAIN := 0.6
## Further than this in one frame (metres) is a teleporter or a spawn, not a run.
const JUMP_CUT := 0.6
const OWN_DB := -3.0
const OTHER_DB := 3.0
## The body animation's own news, when it has them: a foot coming down, and a move of the
## hand (BodyMotion.Move's values). An opponent's steps are heard from it, one foot of the
## two, as both would be a patter. This player sees no feet: theirs are counted by distance.
const STEPPED := "stepped"
const ACTED := "acted"
const LIGHT := 1
const HEAVY := 2
const DRAW := 3
const HELD_ITEM := "sync_item"
const HAND_LIFT := 0.35
## Sound comes from the feet, but not from inside the floor.
const FEET_LIFT := 0.12

var player: Player
var _voices: SoundVoices
var _mine: bool
var _at := Vector3.INF
var _grounded := true
var _walked := 0.0
var _fastest_fall := 0.0
var _rise := 0.0
var _slide_wait := 0.0
var _feet_tell := false
var _speed := 0.0
## The next foot to come down is the one that isn't heard.
var _skip := false
## Draws back a throw: heard until it is let go.
var _charge: AudioStreamPlayer3D


func _init(p_player: Player, voices: SoundVoices, mine: bool) -> void:
	player = p_player
	_voices = voices
	_mine = mine
	_feet_tell = not mine and player.animation != null and player.animation.has_signal(STEPPED)
	if _feet_tell:
		player.animation.connect(STEPPED, _on_stepped)
	if not mine and player.animation and player.animation.has_signal(ACTED):
		player.animation.connect(ACTED, _on_acted)


## Call once per frame.
func update(delta: float) -> void:
	var before := _at
	_at = player.global_position
	_slide_wait -= delta
	if _away() or not before.is_finite() or before.distance_to(_at) > JUMP_CUT:
		_start_over()
		return
	var moved := _at - before
	var speed := Vector2(moved.x, moved.z).length() / maxf(delta, 0.0001)
	var vertical := player.velocity.y if _mine else player.sync_velocity.y
	# An opponent's place moves unevenly from frame to frame, what it sends of its speed does not.
	_speed = speed if _mine else Vector2(player.sync_velocity.x, player.sync_velocity.z).length()
	if _speed < WALKING:
		_skip = false
	var world := BuildWorld.of(player.get_tree())
	var cell: Variant = FootGround.cell_under(FootGround.feet_of(_at), world.registry)
	var grounded := cell != null and vertical <= HOP_SPEED
	if _mine:
		grounded = player.movement.on_floor()
	if grounded and not _grounded:
		_landed()
	elif _grounded and not grounded and vertical > HOP_SPEED:
		_play("hop")
	elif not grounded and _rise < -HOP_SPEED and vertical > HOP_SPEED:
		_play("hop")  # touched the ground between two looks
	if not grounded:
		_fastest_fall = minf(_fastest_fall, vertical) if vertical < 0.0 else 0.0
	elif cell != null and not _feet_tell:
		_walk(cell as Vector3, speed, Vector2(moved.x, moved.z).length(), world)
	if speed > SLIDE_SPEED and _sliding(vertical) and _slide_wait <= 0.0:
		_slide_wait = SLIDE_AGAIN
		_play("slide")
	_grounded = grounded
	_rise = vertical


# Waiting to respawn: there is no body.
func _away() -> bool:
	if _mine:
		return player.movement.respawn_left > 0.0
	return player.presence != null and player.presence.is_hidden()


func _start_over() -> void:
	_grounded = true
	_skip = false
	_walked = 0.0
	_fastest_fall = 0.0
	_rise = 0.0


func _sliding(vertical: float) -> bool:
	if _mine:
		return player.movement.slide.active
	return absf(vertical) < 1.0 and _speed > SLIDE_SPEED


func _landed() -> void:
	if _fastest_fall < -HARD_SPEED:
		_play("land_hard")
	elif _fastest_fall < -LAND_SPEED:
		_play("land")
	_fastest_fall = 0.0
	_walked = 0.0
	_skip = true


func _walk(cell: Vector3, speed: float, way: float, world: BuildWorld) -> void:
	if speed < WALKING:
		_walked = STRIDE - FIRST_STEP
		return
	if _slide_wait > 0.0:
		return
	_walked += way
	if _walked < STRIDE:
		return
	_walked = fmod(_walked, STRIDE)
	_step(cell, world)


func _on_stepped(_spot: Vector3) -> void:
	if _speed < WALKING or _slide_wait > 0.0 or _away():
		return
	_skip = not _skip
	if not _skip:
		return
	var world := BuildWorld.of(player.get_tree())
	var cell: Variant = FootGround.cell_under(FootGround.feet_of(player.global_position), world.registry)
	if cell != null:
		_step(cell as Vector3, world)


## An opponent's swing, or a throw being drawn back: a warning to whoever is near.
func _on_acted(move: int) -> void:
	if _voices.is_playing(_charge, "charge"):
		_voices.stop(_charge)
	_charge = null
	if _away():
		return
	var hand := player.global_position + Vector3.UP * HAND_LIFT
	if move == DRAW:
		_charge = _voices.play_at("charge", hand, OTHER_DB)
	elif move == LIGHT or move == HEAVY:
		var item: Variant = player.get(HELD_ITEM)
		if item is int and item as int == 0:
			_voices.play_at("swing_fist", hand, OTHER_DB)
		else:
			_voices.play_at("swing_heavy" if move == HEAVY else "swing_light", hand, OTHER_DB)


func _step(cell: Vector3, world: BuildWorld) -> void:
	var tree := player.get_tree()
	var teleports := tree.root.get_node_or_null(TeleportWorld.NODE_NAME) as TeleportWorld
	_play(FootGround.step_sound(cell, world, teleports))


func _play(sound: String) -> void:
	if _mine:
		_voices.play(sound, SoundMixer.OWN, OWN_DB)
	else:
		_voices.play_at(sound, FootGround.feet_of(_at) + Vector3.UP * FEET_LIFT, OTHER_DB)
