class_name AttackTests
extends RefCounted

## Light / heavy swings (AttackRules), damaged builds, stuns, teams (no
## friendly fire, team scores), no hits through ramps, respawns restarted by a
## point, and the measured speed. Run by tests/test_runner.gd. The test player
## "1" is also the server and stands on floor (0, -1, 0) facing -Z.

const TESTS: Array[String] = [
	"test_light_swing_damages_then_breaks",
	"test_heavy_swing_breaks_in_one_hit",
	"test_light_swing_is_a_stab",
	"test_switching_items_raises_the_arm",
	"test_every_hit_stuns",
	"test_heavy_stunned_player_cannot_hit_or_build",
	"test_light_stunned_player_can_hit_but_not_build",
	"test_server_limits_heavy_rate",
	"test_teammates_are_never_hit",
	"test_scoreboard_adds_up_teams",
	"test_no_hit_through_a_ramp",
	"test_a_point_restarts_every_countdown",
	"test_speed_is_the_distance_moved",
]

const STAND_Y := -0.6
## The furthest a swing may take the hand forward from its rest (view metres).
const REACH_MOST := 0.11

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func _player(player_name: String, pos: Vector3) -> Player:
	var p := t.PLAYER_SCENE.instantiate() as Player
	p.name = player_name
	t.root.add_child(p)
	p.set_physics_process(false)
	p.global_position = pos
	p.synchronizer.set_multiplayer_authority(1)  # this single peer gets its knockback RPCs
	return p


func _aim(pitch: float, yaw: float = 0.0) -> void:
	t.player.rotation.y = yaw
	t.player.camera.rotation.x = pitch
	for i in 2:
		await t.physics_frame


func _color(piece: Node3D) -> Color:
	var mesh := piece.get_node(Floor.MESH_PATH) as MeshInstance3D
	return (mesh.get_active_material(0) as StandardMaterial3D).albedo_color


func test_light_swing_damages_then_breaks() -> bool:
	var world := BuildWorld.of(t)
	var cell := Vector3(0, -1, -1)
	var before := _color(world.piece_at(cell))
	t.player.request_deletion.rpc_id(1, cell, false)
	t.check(world.has_piece(cell), "one light hit leaves the piece standing")
	t.check(world.is_damaged(cell), "but damaged")
	t.check(_color(world.piece_at(cell)) != before, "and tinted")
	t.player.request_deletion.rpc_id(1, cell, false)
	t.check(not world.has_piece(cell), "the second light hit breaks it")
	world.add_piece(cell, PlacementRules.FLOOR)
	t.check(not world.is_damaged(cell), "a rebuilt piece starts undamaged")
	return true


func test_heavy_swing_breaks_in_one_hit() -> bool:
	var cell := Vector3(0, -1, -1)
	t.player.request_deletion.rpc_id(1, cell, true)
	t.check(not BuildWorld.of(t).has_piece(cell), "one heavy hit breaks a piece")
	return true


func test_light_swing_is_a_stab() -> bool:
	t.check(AttackRules.cooldown(true) > AttackRules.cooldown(false), "a heavy swing recovers more slowly")
	var motion := t.player.held_items.motion
	t.player.player_input._swing(false)
	t.check(motion.is_stabbing(), "a light swing plays the stab")
	var home := HandMoves.rest(HeldItems.BAT, true)
	var swings: Array[HandClip] = [
		HandMoves.stab(home), HandMoves.cut(home), HandMoves.punch(home), HandMoves.haymaker(home)
	]
	for i in swings.size():
		var furthest := 0.0
		for step in int(swings[i].length * 200.0):
			furthest = maxf(furthest, home.at.z - swings[i].at(step / 200.0).at.z)
		t.check(furthest < REACH_MOST, "the arm never stretches out in swing %d (%.2f m)" % [i, furthest])
	t.check(HandMoves.STAB_LENGTH < AttackRules.LIGHT_COOLDOWN, "the hand is home before the next light swing")
	t.check(HandMoves.HEAVY_LENGTH < AttackRules.HEAVY_COOLDOWN, "and before the next heavy one")
	t.check(HandMoves.LIGHT_CONTACT <= 0.06, "which is right after the click")
	motion.tick(HandMoves.STAB_LENGTH + 0.01)
	t.check(not motion.is_stabbing(), "then back to rest")
	t.player.player_input._can_attack = true
	return true


func test_switching_items_raises_the_arm() -> bool:
	var held := t.player.held_items
	var motion := held.motion
	held.equip(HeldItems.BAT)
	motion.tick(1.0)  # finish any rise in progress
	held.equip(HeldItems.BAT)
	t.check(not motion.is_equipping(), "taking out what is already held does nothing")
	held.equip(HeldItems.BUILD)
	t.check(motion.is_equipping(), "switching items raises the arm")
	motion.tick(ViewmodelMotion.LOWER_TIME + ViewmodelMotion.RISE_TIME + 0.05)
	t.check(not motion.is_equipping(), "and the rise ends at rest")
	held.equip(HeldItems.BAT)
	motion.tick(ViewmodelMotion.LOWER_TIME + (HandToss.FROM + HandToss.UNTIL) * 0.5)
	t.check(held._bat.position.length() > 0.1, "the bat is tossed out of the hand")
	motion.tick(1.0)
	t.check(not motion.is_equipping() and held._bat.transform == Transform3D.IDENTITY, "and caught back in it")
	return true


func test_every_hit_stuns() -> bool:
	var other := _player("2", Vector3(0, STAND_Y, -1.0))
	await _aim(0.0)
	t.player.perform_attack_attempt(false)
	t.check(other.health.current < PlayerHealth.MAX_HEALTH, "a light hit lands")
	t.check(is_equal_approx(other.stun_left, AttackRules.STUN_TIME), "a light hit stuns")
	t.check(not other.is_heavy_stunned(), "lightly")
	other._tick_stun(0.5)
	t.player.perform_attack_attempt(true)
	t.check(is_equal_approx(other.stun_left, AttackRules.STUN_TIME), "a heavy hit stuns for as long")
	t.check(other.is_heavy_stunned(), "heavily")
	other._tick_stun(AttackRules.STUN_TIME + 0.01)
	t.check(not other.is_stunned(), "the stun wears off")
	other.free()
	return true


func test_heavy_stunned_player_cannot_hit_or_build() -> bool:
	var other := _player("2", Vector3(0, STAND_Y, -1.0))
	await _aim(0.0)
	t.player.set_stunned(AttackRules.STUN_TIME, true)
	t.player.handle_hit.rpc_id(1, other.get_path(), Vector3(0, 1, -5), false)
	t.check(is_equal_approx(other.health.current, PlayerHealth.MAX_HEALTH), "the server refuses a stunned hit")
	t.player.request_floor.rpc_id(1, Vector3(1, -1, -1))
	t.check(not BuildWorld.of(t).has_piece(Vector3(1, -1, -1)), "and a stunned build")
	t.break_piece(t.player, Vector3(0, -1, -1))
	t.check(BuildWorld.of(t).has_piece(Vector3(0, -1, -1)), "and a stunned break")
	t.player._tick_stun(AttackRules.STUN_TIME)
	t.player.request_floor.rpc_id(1, Vector3(1, -1, -1))
	t.check(BuildWorld.of(t).has_piece(Vector3(1, -1, -1)), "building works again after the stun")
	other.free()
	return true


func test_light_stunned_player_can_hit_but_not_build() -> bool:
	var other := _player("2", Vector3(0, STAND_Y, -1.0))
	await _aim(0.0)
	t.player.set_stunned(AttackRules.STUN_TIME, false)
	t.player.request_floor.rpc_id(1, Vector3(1, -1, -1))
	t.check(not BuildWorld.of(t).has_piece(Vector3(1, -1, -1)), "the server refuses a light-stunned build")
	t.player.handle_hit.rpc_id(1, other.get_path(), Vector3(0, 1, -5), false)
	t.check(other.health.current < PlayerHealth.MAX_HEALTH, "but a light-stunned player can still hit")
	t.player._tick_stun(AttackRules.STUN_TIME)
	other.free()
	return true


func test_server_limits_heavy_rate() -> bool:
	var world := BuildWorld.of(t)
	t.player.request_deletion.rpc_id(1, Vector3(0, -1, -1), true)
	t.player.request_deletion.rpc_id(1, Vector3(1, -1, 0), true)
	t.check(not world.has_piece(Vector3(0, -1, -1)), "the first heavy breaks")
	t.check(world.has_piece(Vector3(1, -1, 0)), "a second heavy right away is refused")
	return true


# "2" and "3" both play from the far end (SeedLayout.team_of): they can't hurt
# each other with swings or thrown bats, and swings pass through a teammate.
func test_teammates_are_never_hit() -> bool:
	var two := _player("2", Vector3(0, STAND_Y, 0))
	var three := _player("3", Vector3(0, STAND_Y, -0.7))
	t.player.global_position = Vector3(0, STAND_Y, -1.2)
	t.check(MeleeHitArea.is_teammate(two, three) and not MeleeHitArea.is_teammate(two, t.player), "teams")
	two._server_apply_hit(three, Vector3(0, 1, -5), PlayerHealth.HIT_DAMAGE, true)
	t.check(is_equal_approx(three.health.current, PlayerHealth.MAX_HEALTH), "no damage to a teammate")
	t.check(not three.is_stunned(), "no stun on a teammate")
	two.rotation.y = 0.0
	for i in 2:
		await t.physics_frame
	t.check(MeleeHitArea.find_target(two) == t.player, "a swing passes the teammate and hits the opponent")
	var players: Array[Node] = [three]
	var from := three.global_position + Vector3(0, 0, 0.5)
	t.check(ThrownBat.first_player_hit(from, from + Vector3(0, 0, -1), two, players) == null, "bats skip teammates")
	two.free()
	three.free()
	return true


func test_scoreboard_adds_up_teams() -> bool:
	var two := _player("2", Vector3(5, STAND_Y, 0))
	var three := _player("3", Vector3(6, STAND_Y, 0))
	t.player.points = 1
	two.points = 2
	three.points = 3
	var hud := t.player.player_hud.match_hud
	hud.update(t.player, false)
	var score := hud.get_child(0).get_child(0).get_child(0) as Label
	t.check_eq(score.text, "1 : 5", "both opponents' points count")
	two.free()
	three.free()
	return true


# The probe case: the attacker on a ramp's low end, the target under its high
# end with the edge of its (wider than the model) collision body poking out
# beside the ramp. That edge alone must not take a hit.
func test_no_hit_through_a_ramp() -> bool:
	var world := BuildWorld.of(t)
	world.add_piece(Vector3(5, 0, 0), BuildWorld.ramp_type(Vector3(1, 0, 0)))
	var other := _player("2", Vector3(5.5, STAND_Y, 0.4))
	t.player.set_physics_process(false)
	t.player.global_position = Vector3(4.5, -0.41, 0.4)
	await _aim(0.0, -PI / 2.0)
	t.check(MeleeHitArea.find_target(t.player) == null, "no hit through the ramp")
	var space := t.player.get_world_3d().direct_space_state
	t.check(not MeleeHitArea.server_sight_ok(space, t.player.camera.global_position, other), "the server agrees")
	other.global_position = Vector3(5.5, STAND_Y, 1.0)  # out from under the ramp, still in reach
	t.player.global_position = Vector3(4.6, STAND_Y, 1.0)
	await _aim(0.0, -PI / 2.0)
	t.check(MeleeHitArea.find_target(t.player) == other, "beside the ramp it is hit")
	other.free()
	return true


# A player waiting to respawn when someone scores starts its countdown over,
# so everyone comes back at the same time.
func test_a_point_restarts_every_countdown() -> bool:
	var other := _player("2", Vector3(5, STAND_Y, 0))
	other._server_respawn(false, PlayerHealth.RESPAWN_DELAY)
	t.check(other.respawn_pending, "waiting to respawn")
	other.movement.respawn_left = 1.0  # as if two seconds had passed
	await t.create_timer(1.0).timeout
	other._server_respawn(true, PlayerHealth.RESPAWN_DELAY)  # someone scored
	t.check(is_equal_approx(other.movement.respawn_left, PlayerHealth.RESPAWN_DELAY), "the countdown starts over")
	await t.create_timer(PlayerHealth.RESPAWN_DELAY - 0.5).timeout
	t.check(other.respawn_pending, "the first countdown's end no longer respawns it")
	await t.create_timer(1.2).timeout
	t.check(not other.respawn_pending, "the restarted countdown ends it")
	other.free()
	return true


# The speed shown is how far the body really moved: ~0 running into a wall,
# the walk speed walking freely.
func test_speed_is_the_distance_moved() -> bool:
	# A ramp just ahead, side on, stands as a wall.
	var p := t.player.global_position
	var feet := p.y - GridBody.FEET_BELOW_ORIGIN
	var cell := Vector3(roundf(p.x), roundf(feet) + 1.0, roundf(p.z) - 1.0)
	var world := BuildWorld.of(t)
	world.add_piece(cell, BuildWorld.ramp_type(Vector3(1, 0, 0)))
	t.player.movement.keys.scripted = true
	t.player.movement.keys.held_keys[KEY_W] = true
	await _aim(0.0)
	for i in 40:
		await t.physics_frame
	t.check(t.player.movement.measured_speed < 0.1, "not moving (%.2f)" % t.player.movement.measured_speed)
	world.remove_piece(cell)
	for i in 20:
		await t.physics_frame
	var start := t.player.global_position
	await t.physics_frame
	var moved := t.player.global_position - start
	var step := Vector2(moved.x, moved.z).length() * Engine.physics_ticks_per_second
	t.check(t.player.movement.measured_speed > 2.0, "walking freely reads the walk speed")
	t.check(is_equal_approx(t.player.movement.measured_speed, step), "exactly the distance moved per second")
	return true
