class_name PlayerAnimation
extends RefCounted

## What others see of a player. The owning peer writes how it moves, what it holds, its
## latest move and where it looks into the player's synced state, all only for looks:
## hits and timing never read them. On other peers the body follows the synced
## position smoothly and BodyMotion plays the rest.
## Never sends RPCs.

## This player's hand began a move (every peer; sounds and effects can listen).
signal acted(move: BodyMotion.Move)
## One of this player's feet came down at this spot (every peer).
signal stepped(at: Vector3)

const REMOTE_LERP_SPEED := 15.0
## A synced position moving further than this (metres) in one update may be a
## teleport: neighbouring tiles are 1 m apart, a run covers a few centimetres.
const MIN_HOP := 0.5
## Drawn further below its synced place than this (metres): it came back from a fall.
const MIN_RETURN := 5.0
## player.sync_act is a count of moves times this, plus the move, so that the same
## move twice in a row is still news.
const ACT_BASE := 8
const ACT_COUNTS := 1000
## The feet, from the player's origin (metres).
const FEET := Vector3(0.0, -0.4, 0.0)

var player: Player
## The synced position last tick, to notice a teleport.
var _last_synced := Vector3.INF
## Moves the body on peers that don't own the player.
var body: BodyMotion
var _acts := 0
var _seen_act := 0


func _init(p_player: Player) -> void:
	player = p_player
	# Bodies are posed by code; the clips would only cost time.
	(player.body_mesh.get_node("AnimationTree") as AnimationTree).active = false


## Owning peer, every physics frame after movement.
func update_owned() -> void:
	var movement := player.movement
	player.playback_path = state_for(player.velocity, player.rotation.y, movement.on_floor(), movement.slide.active)
	var held := player.held_items
	var bare := held.equipped == HeldItems.BAT and not held.has_bat
	player.sync_item = 0 if bare else HeldItems.ORDER.find(held.equipped) + 1
	player.sync_look = player.camera.rotation.x


## Owning peer: shows the others every move this hand makes from now on.
func follow(motion: ViewmodelMotion) -> void:
	motion.made.connect(_on_made)
	motion.sway.stepped.connect(func() -> void: stepped.emit(player.global_position + FEET))


func _on_made(move: BodyMotion.Move) -> void:
	_acts = (_acts + 1) % ACT_COUNTS
	player.sync_act = _acts * ACT_BASE + move
	acted.emit(move)


## Every peer: a hit landed on this player.
func struck() -> void:
	if body:
		body.struck()


## The item `synced` stands for (HeldItems), or "" for bare fists. A number no item has,
## as another version of the game could send, is bare fists too.
static func item_for(synced: int) -> String:
	return HeldItems.ORDER[synced - 1] if synced > 0 and synced <= HeldItems.ORDER.size() else ""


## The state a body moving like this is in.
static func state_for(velocity: Vector3, yaw: float, on_floor: bool, sliding: bool) -> String:
	if not on_floor:
		return "jump_start" if velocity.y > 0 else "jump_idle"
	if sliding:
		return "jump_idle"
	if velocity.length() <= 0.1:
		return "idle"
	# Directional movement from the velocity in the player's own frame.
	var local_dir := velocity.rotated(Vector3.UP, -yaw)
	if absf(local_dir.x) > absf(local_dir.z):
		return "right" if local_dir.x > 0 else "left"
	return "back" if local_dir.z > 0 else "forward"


## Other peers, every physics frame: play the synced state and follow the
## synced position (dead reckoning on the last velocity, then ease in).
func update_remote(delta: float) -> void:
	if body == null:
		_take_over_body()
	_show_news()
	if _went_through_link() or _came_back_up():
		player.global_position = player.sync_position  # there at once, no gliding across
	if player.presence != null and player.presence.is_hidden():
		# Not seen until it is back at its spawn: be there already, no gliding from where it died.
		player.global_position = player.sync_position
		player.rotation.y = player.sync_rotation
	player.global_position += player.sync_velocity * delta
	player.global_position = player.global_position.lerp(player.sync_position, REMOTE_LERP_SPEED * delta)
	player.rotation.y = lerp_angle(player.rotation.y, player.sync_rotation, REMOTE_LERP_SPEED * delta)


# What the owner's hand does now. A move comes before what it leaves in the hand.
func _show_news() -> void:
	if player.sync_act != _seen_act:
		_seen_act = player.sync_act
		var move := posmod(_seen_act, ACT_BASE) as BodyMotion.Move
		if move in BodyMotion.Move.values():
			body.play(move)
			acted.emit(move)
	body.hold(item_for(player.sync_item))
	if is_finite(player.sync_look):
		body.weight.look = clampf(player.sync_look, -PI * 0.5, PI * 0.5)


func _take_over_body() -> void:
	body = BodyMotion.new(player)
	player.add_child(body)
	body.stepped.connect(func(at: Vector3) -> void: stepped.emit(at))
	_seen_act = player.sync_act  # what it did before we came is over


## True when the player is drawn far below where it is: it walked off and is back (WalkOff).
func _came_back_up() -> bool:
	return player.sync_position.y - player.global_position.y > MIN_RETURN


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
