class_name PlayerAnimation
extends RefCounted

## The third-person body: its animation state and, on peers that don't own
## the player, smoothing towards the synced position. The owning peer picks the
## state and writes it to player.playback_path (synced); other peers play it.
## Never sends RPCs.

const REMOTE_LERP_SPEED := 15.0
## A synced position moving further than this (metres) in one update may be a
## teleport: neighbouring tiles are 1 m apart, a run covers a few centimetres.
const MIN_HOP := 0.5

var player: Player
## The synced position last tick, to notice a teleport.
var _last_synced := Vector3.INF


func _init(p_player: Player) -> void:
	player = p_player


## Owning peer, every physics frame after movement.
func update_owned() -> void:
	var playback := player.playback
	var velocity := player.velocity
	var local_dir: Vector3 = velocity.rotated(Vector3.UP, -player.rotation.y)

	if not player.movement.on_floor():
		playback.travel("jump_start" if velocity.y > 0 else "jump_idle")
	elif player.movement.slide.active:
		playback.travel("jump_idle")
	elif velocity.length() > 0.1:
		# Directional movement from the velocity in the player's own frame.
		if abs(local_dir.x) > abs(local_dir.z):
			playback.travel("right" if local_dir.x > 0 else "left")
		else:
			playback.travel("back" if local_dir.z > 0 else "forward")
	else:
		playback.travel("idle")

	player.playback_path = playback.get_current_node()


## Other peers, every physics frame: play the synced state and follow the
## synced position (dead reckoning on the last velocity, then ease in).
func update_remote(delta: float) -> void:
	var playback := player.playback
	if playback.get_current_node() != player.playback_path:
		playback.travel(player.playback_path)
	if _went_through_link():
		player.global_position = player.sync_position  # there at once, no gliding across
	player.global_position += player.sync_velocity * delta
	player.global_position = player.global_position.lerp(player.sync_position, REMOTE_LERP_SPEED * delta)
	player.rotation.y = lerp_angle(player.rotation.y, player.sync_rotation, REMOTE_LERP_SPEED * delta)


## True on the tick the synced position jumps from one end of a teleport link to the other.
func _went_through_link() -> bool:
	var from := _last_synced
	_last_synced = player.sync_position
	if not from.is_finite() or from.distance_to(player.sync_position) < MIN_HOP:
		return false
	var world := TeleportWorld.of(player.get_tree())
	var link := world.link_near(from, player.sync_position, SeedLayout.team_of(str(player.name).to_int()))
	if link:
		world.hopped.emit(link)
	return link != null
