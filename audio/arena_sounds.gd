class_name ArenaSounds
extends RefCounted

## What happens to the arena, heard from where it happens: pieces built, cracked and
## broken, teleporters, thrown bats and grenades, smoke, blasts. It watches BuildWorld,
## TeleportWorld and the nodes that appear, on every machine; it changes nothing.

## More changes than this in one frame is an arena being loaded, not people building.
const MOST_AT_ONCE := 4
const SMOKE_END_BEFORE := SmokeCloud.SHRINK_TIME
## A bat that stops this close (metres) to a player hit them: that has its own sound.
const HIT_NEAR := 0.8
## The real Doppler effect of a thrown bat is too small to hear, so it counts this many times.
const DOPPLER := 6.0
const SPEED_OF_SOUND := 343.0
const IMPULSE_NAME := "ThrownImpulse"
const BLAST_DUCK_DB := 4.0
const BLAST_DUCK_TIME := 0.4

var _tree: SceneTree
var _voices: SoundVoices
var _mixer: SoundMixer
var _world: BuildWorld
var _built: Array[Vector3] = []
var _broken: Array[Vector3] = []
var _damaged := 0
var _teleports: TeleportWorld
var _placed: Dictionary[Vector3, bool] = {}
## Bats in the air -> the sound each makes; grenades in the air -> null.
var _flying: Dictionary[Node3D, AudioStreamPlayer3D] = {}
var _last_at: Dictionary[Node3D, Vector3] = {}


func _init(tree: SceneTree, voices: SoundVoices, mixer: SoundMixer) -> void:
	_tree = tree
	_voices = voices
	_mixer = mixer


## Call once per frame while in a game.
func update(delta: float) -> void:
	_watch_builds()
	_watch_teleports()
	for thing: Variant in _flying.keys():
		_follow(thing, delta)


## The game is over: what was watched is gone.
func forget() -> void:
	for voice: Variant in _flying.values():
		_voices.stop(voice as Node)
	_flying.clear()
	_last_at.clear()
	_world = null
	_teleports = null


## A node came into the tree during a game. It gets its place only after this.
func on_node_added(node: Node) -> void:
	if node is ThrownBat or node is ThrownSmoke:
		_launched.call_deferred(node)
	elif node is SmokeCloud:
		_smoke.call_deferred(node)
	elif node is ImpulseBlast:
		_blast.call_deferred(node)


func _watch_builds() -> void:
	var world := BuildWorld.of(_tree)
	if world != _world:
		_world = world
		_damaged = world.damaged.size()
		world.child_entered_tree.connect(_on_piece_in)
		world.child_exiting_tree.connect(_on_piece_out)
		return
	if _built.size() + _broken.size() <= MOST_AT_ONCE:
		for cell in _built:
			var ramp := String(world.registry.get(cell, "")).begins_with(PlacementRules.RAMP)
			_voices.play_at("build_ramp" if ramp else "build_floor", cell)
		for cell in _broken:
			_voices.play_at("break", cell)
	_built.clear()
	_broken.clear()
	if world.damaged.size() > _damaged:
		_voices.play_at("crack", world.damaged.keys()[-1] as Vector3)
	_damaged = world.damaged.size()


func _on_piece_in(piece: Node) -> void:
	var cell: Variant = BuildWorld.piece_cell(piece)
	if cell != null:
		_built.append(cell as Vector3)


func _on_piece_out(piece: Node) -> void:
	var cell: Variant = BuildWorld.piece_cell(piece)
	if cell != null:
		_broken.append(cell as Vector3)


func _watch_teleports() -> void:
	var teleports := TeleportWorld.of(_tree)
	if teleports != _teleports:
		_teleports = teleports
		teleports.changed.connect(_on_teleports_changed)
		teleports.hopped.connect(_on_hopped)
		_remember_teleports()


func _on_teleports_changed() -> void:
	var added: Array[Vector3] = []
	var gone: Array[Vector3] = []
	for cell in _teleports.pieces:
		if not _placed.has(cell):
			added.append(cell)
	for cell in _placed:
		if not _teleports.pieces.has(cell):
			gone.append(cell)
	if added.size() + gone.size() == 1:
		_voices.play_at("teleport_lift" if added.is_empty() else "teleport_place", (added + gone)[0])
	_remember_teleports()


func _remember_teleports() -> void:
	_placed.clear()
	for cell in _teleports.pieces:
		_placed[cell] = true


## Someone went through a link: heard at the end they come out of. Through their own
## game a player is already there; others are looked for near both ends.
func _on_hopped(link: TeleportLink) -> void:
	if link == null:
		return
	var out := link.a.cell
	var nearest := INF
	for node: Node in _tree.get_nodes_in_group("players"):
		var player := node as Player
		if SeedLayout.team_of(str(player.name).to_int()) != link.team():
			continue
		var at := player.global_position if player.player_hud else player.sync_position
		for piece: TeleportPiece in [link.a, link.b]:
			if at.distance_to(piece.cell) < nearest:
				nearest = at.distance_to(piece.cell)
				out = piece.cell
	_voices.play_at("teleport_go", out + Vector3.UP * GridBody.FEET_BELOW_ORIGIN)


func _launched(thing: Node3D) -> void:
	if not is_instance_valid(thing) or not thing.is_inside_tree():
		return
	var thrower := thing.get_parent() as Player
	if thrower and thrower.player_hud == null:
		_voices.play_at("throw", thing.global_position)
	_last_at[thing] = thing.global_position
	_flying[thing] = _voices.play_at("bat_whirl", thing.global_position) if thing is ThrownBat else null


# Untyped: a thing may have been freed since the last frame, and typed values can't be.
func _follow(thing: Variant, delta: float) -> void:
	if not is_instance_valid(thing) or not (thing as Node3D).is_inside_tree():
		_voices.stop(_flying[thing])
		_flying.erase(thing)
		_last_at.erase(thing)
		return
	var node := thing as Node3D
	if node.get("flying") as bool:
		_whirl(node, delta)
		return
	_voices.stop(_flying[node])
	_flying.erase(node)
	_last_at.erase(node)
	if node.global_position.y < PlayerMovement.RESPAWN_Y:
		return
	if node is ThrownBat:
		if not _near_player(node.global_position, node.get_parent()):
			_voices.play_at("bat_land", node.global_position)
	elif not node.name.begins_with(IMPULSE_NAME):
		_voices.play_at("grenade_land", node.global_position)


func _whirl(bat: Node3D, delta: float) -> void:
	var voice := _flying[bat]
	var before := _last_at[bat]
	_last_at[bat] = bat.global_position
	if not _voices.is_playing(voice, "bat_whirl"):
		return
	voice.global_position = bat.global_position
	var camera := bat.get_viewport().get_camera_3d()
	if camera == null or bat.global_position == before:
		return  # between two physics steps
	var ear := camera.global_position
	var closing := (before.distance_to(ear) - bat.global_position.distance_to(ear)) / maxf(delta, 0.001)
	voice.pitch_scale = lerpf(voice.pitch_scale, doppler_pitch(closing), 0.3)


## Higher while it comes closer, lower while it goes; `closing` in m/s.
static func doppler_pitch(closing: float) -> float:
	return clampf(1.0 / (1.0 - DOPPLER * closing / SPEED_OF_SOUND), 0.7, 1.6)


func _near_player(at: Vector3, thrower: Node) -> bool:
	for node: Node in _tree.get_nodes_in_group("players"):
		if node != thrower and (node as Node3D).global_position.distance_to(at) < HIT_NEAR:
			return true
	return false


func _smoke(cloud: SmokeCloud) -> void:
	if not is_instance_valid(cloud) or not cloud.is_inside_tree():
		return
	_voices.play_at("smoke_pop", cloud.global_position)
	await _tree.create_timer(SmokeThrow.CLOUD_TIME - SMOKE_END_BEFORE).timeout
	if is_instance_valid(cloud) and cloud.is_inside_tree():
		_voices.play_at("smoke_end", cloud.global_position)


func _blast(blast: ImpulseBlast) -> void:
	if is_instance_valid(blast) and blast.is_inside_tree():
		_voices.play_at("impulse", blast.global_position)
		_mixer.duck(BLAST_DUCK_DB, BLAST_DUCK_TIME)
