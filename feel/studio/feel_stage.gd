class_name FeelStage
extends Node

## Dev only (feel_reel.gd): the hosted game the recorder films. Makes the arena, the filmed
## player "1" (also the server) and an idle opponent "2", which this process owns too, so hits
## on either go through the server's normal path. Side offsets are metres to the filmed
## player's right and ahead of it.

const MAIN := "res://Main.tscn"
const PLAYER := "res://player.tscn"
const FLOOR_Y := -1
const LAST_X := 22
const HALF_WIDTH := 2
const RAMP_FROM := 5
const RAMPS := 4
## The raised floors of ground=edge go this far.
const EDGE_X := 5
## Standing body's centre over its floor's cell, and a little more to drop from.
const STAND := 0.45
const DROP_IN := 0.05
const LOOK_DOWN := deg_to_rad(-6.0)
const SETTLE_FRAMES := 60
const MOST_FRAMES := 600
const SLIDES := 99
const LOW_HEALTH := PlayerHealth.HIT_DAMAGE * 0.5
const ENEMY := 1

var main: Node
var me: Player
var foe: Player


## Starts hosting. False when the port is taken.
func host(tree: SceneTree, port: int) -> bool:
	GameSession.launched = true  # no menu, no loading screen
	PlayerShopNet.free_items = true
	main = (load(MAIN) as PackedScene).instantiate()
	tree.root.add_child(main)
	tree.current_scene = main
	main.add_child(self)
	var session := main.get("session") as GameSession
	session.port = port
	if not session.host():
		return false
	while main.get_node_or_null("1") == null:
		await tree.process_frame
	me = main.get_node("1") as Player
	me.movement.keys.scripted = true
	# The real mouse stays free, and never turns the filmed view.
	me.set_process_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return true


## Lays the floors and stands the filmed player on cell `start` of the line, looking along it.
func build(ground: String, levels: int, start: float) -> void:
	var world := BuildWorld.of(get_tree())
	for x in range(1, LAST_X + 1):
		for z in range(-HALF_WIDTH, HALF_WIDTH + 1):
			world.add_piece(Vector3(x, FLOOR_Y, z), PlacementRules.FLOOR, 1)
			if ground == "edge" and x <= EDGE_X:
				world.add_piece(Vector3(x, FLOOR_Y + levels, z), PlacementRules.FLOOR, 1)
			elif ground == "ramp" and x >= RAMP_FROM + RAMPS:
				world.add_piece(Vector3(x, FLOOR_Y + RAMPS, z), PlacementRules.FLOOR, 1)
	if ground == "ramp":
		for i in RAMPS:
			# A ramp's cell is its high end's.
			world.add_piece(Vector3(RAMP_FROM + i, FLOOR_Y + 1 + i, 0), BuildWorld.ramp_type(Vector3.RIGHT), 1)
	var top := FLOOR_Y + (levels if ground == "edge" else 0)
	me.movement.slide.left = SLIDES
	me._server_stock_teleports({"cross": 2, "ortho": 2, "zone": 2})
	_put(me, Vector3(start, top + STAND + DROP_IN, 0))
	me.rotation.y = -PI / 2.0
	me.camera.rotation.x = LOOK_DOWN
	var waited := 0
	while waited < SETTLE_FRAMES or (not me.movement.on_floor() and waited < MOST_FRAMES):
		await get_tree().process_frame
		waited += 1
	PauseMenu.of(get_tree()).visible = false


## Stands the opponent there, facing the filmed player. It joins on first use.
func place_foe(right: float, ahead: float) -> void:
	if foe == null:
		foe = (load(PLAYER) as PackedScene).instantiate() as Player
		foe.name = "2"
		main.add_child(foe)
		foe.set_physics_process(false)  # driven here: it has no input or HUD of its own
		foe.synchronizer.set_multiplayer_authority(1)
		foe.movement.keys.scripted = true
	_put(foe, _beside(right, ahead))
	var toward := me.global_position - foe.global_position
	foe.rotation.y = atan2(-toward.x, -toward.z)
	foe.sync_rotation = foe.rotation.y


## The opponent's next hit taken is its last. The HUD's watcher is told the new
## health as well, or it would count this as a hit.
func weaken_foe() -> void:
	if foe == null:
		return
	foe.set_health.rpc(LOW_HEALTH)
	me.player_hud.combat_watcher._health[str(foe.name)] = LOW_HEALTH


## The opponent steps there and its hit lands, as the server applies one.
func hurt(right: float, ahead: float, heavy: bool) -> void:
	place_foe(right, ahead)
	foe._server_apply_hit(me, MeleeHitArea.knockback_for(foe, me), PlayerHealth.HIT_DAMAGE, heavy)


## One of the filmed player's own impulse grenades goes off on the ground there.
func blast(right: float, ahead: float) -> void:
	me._on_impulse_landed(_beside(right, ahead) + Vector3.DOWN * GridBody.FEET_BELOW_ORIGIN, Vector3.ZERO)


## The filmed player has the enemy flag: the broadcast the server sends at a touch.
func take_flag() -> void:
	me.set_flag.rpc(ENEMY, MatchState.Flag.CARRIED, SeedLayout.HOST_PEER, me.global_position, 0.0)


## Onto the home floor; with the enemy flag, the server's next tick makes it a capture.
func go_home() -> void:
	_put(me, SeedLayout.spawn_cell(SeedLayout.HOST_PEER) + Vector3.UP * STAND)


func drop(levels: float) -> void:
	_put(me, me.global_position + Vector3.UP * levels)


func _beside(right: float, ahead: float) -> Vector3:
	var turn := Basis(Vector3.UP, me.rotation.y)
	return me.global_position + turn * Vector3(right, 0.0, -ahead)


func _put(player: Player, at: Vector3) -> void:
	player.global_position = at
	player.sync_position = at
	player.velocity = Vector3.ZERO
	player.movement.grid.on_floor = false


# The parts of Player._physics_process that an opponent without input needs.
func _physics_process(delta: float) -> void:
	if foe == null:
		return
	foe._tick_stun(delta)
	foe.movement.physics_step(delta)
	foe.sync_position = foe.global_position
	foe.sync_velocity = foe.velocity
	foe.animation.update_owned()
	# Knocked out: gone until its respawn, as on any other peer's screen.
	if foe.movement.respawn_left > 0.0 and not foe.presence.is_hidden():
		foe.presence.hide_for(foe.movement.respawn_left)
	foe.presence.tick(delta)
