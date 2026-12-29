extends "res://effects/studio/film.gd"

## Dev only: scenes of trails, dust and flags. FILM=film_motion sh effects/studio/film.sh NAME

const HOP := 4.0


func _film_trails() -> void:
	await roll(Vector3(4.5, 0.6, 3.2), Vector3(4.5, -0.3, 0))
	me.spawn_thrown_smoke(Vector3(1, -0.2, 0), Vector3(7, 3.5, 0))
	await film(0.8)
	me.spawn_thrown_impulse(Vector3(1, -0.2, 0), Vector3(7, 3.5, 0))
	await film(0.8)


func _film_bat() -> void:
	await roll(Vector3(4.5, 0.6, 3.2), Vector3(4.5, -0.3, 0))
	me.spawn_thrown_bat(Vector3(1, -0.2, 0), Vector3(11, 2.5, 0))
	ClayTrail.follow(me.get_node("ThrownBat") as Node3D, Color("#e2a56f"), ClayBurst.Kind.SLIVER)
	await film(1.0)


# Another player, moved by hand along `path` (seconds -> position) in the game's own
# physics steps, since that is what its dust watches.
func _move(other: Player, seconds: float, path: Callable) -> void:
	var clock := [0.0]
	var step := func() -> void:
		clock[0] += 1.0 / Engine.physics_ticks_per_second
		var at: Vector3 = path.call(clock[0])
		other.sync_position = at
		other.global_position = at
	physics_frame.connect(step)
	await film(seconds)
	physics_frame.disconnect(step)


func _dusty(at: Vector3) -> Player:
	var other := enemy(at)
	if other.get_children().filter(func(n: Node) -> bool: return n is PlayerDust).is_empty():
		other.add_child(PlayerDust.new())
	return other


func _film_land() -> void:
	var stand := -1.0 + GridBody.FEET_BELOW_ORIGIN
	var other := _dusty(Vector3(3, stand, 0))
	await roll(Vector3(4.6, -0.1, 2.6), Vector3(4.6, -0.6, 0))
	var hop := func(t: float) -> Vector3: return Vector3(3 + 2.8 * t, maxf(stand + HOP * t - 7.5 * t * t, stand), 0)
	await _move(other, 0.75, hop)
	var drop := func(t: float) -> Vector3: return Vector3(5, maxf(stand + 3.0 - 7.5 * t * t, stand), 0)
	await _move(other, 1.1, drop)


# Footsteps as the body's animation would tell them, five a second.
func _film_steps() -> void:
	var stand := -1.0 + GridBody.FEET_BELOW_ORIGIN
	var other := _dusty(Vector3(3, stand, 0))
	var dust := other.get_children().filter(func(n: Node) -> bool: return n is PlayerDust)[0] as PlayerDust
	await roll(Vector3(4.6, -0.1, 2.0), Vector3(4.6, -0.7, 0))
	physics_frame.connect(
		func() -> void:
			if Engine.get_physics_frames() % 33 == 0:
				dust.call("_on_stepped", other.global_position + Vector3.DOWN * GridBody.FEET_BELOW_ORIGIN)
	)
	await _move(other, 1.0, func(t: float) -> Vector3: return Vector3(3 + 2.8 * t, stand, 0))


func _film_slide() -> void:
	var stand := -1.0 + GridBody.FEET_BELOW_ORIGIN
	var other := _dusty(Vector3(3, stand, 0))
	await roll(Vector3(4.6, -0.1, 2.6), Vector3(4.6, -0.6, 0))
	await _move(other, 0.7, func(t: float) -> Vector3: return Vector3(3 + 10.0 * minf(t, 0.25), stand, 0))


func _film_flight() -> void:
	var stand := -1.0 + GridBody.FEET_BELOW_ORIGIN
	var other := _dusty(Vector3(2, stand, 0))
	await roll(Vector3(4.6, 0.3, 3.6), Vector3(4.6, -0.3, 0))
	var fly := func(t: float) -> Vector3: return Vector3(2 + 4.8 * t, maxf(stand + 5.0 * t - 7.5 * t * t, stand), 0)
	await _move(other, 1.0, fly)


func _film_flag() -> void:
	var state := MatchState.of(self)
	var home := MatchRules.flag_home(0)
	var other := enemy(home + Vector3(0.4, 0.4, 0))
	await roll(home + Vector3(2.2, 0.9, 1.8), home + Vector3(0.3, 0.3, 0))
	state.set_flag(0, MatchState.Flag.CARRIED, ENEMY, other.global_position, 0.0)
	await film(0.65)
	state.set_flag(0, MatchState.Flag.DROPPED, 0, Vector3(1, -1, 0), 9.0)
	await film(0.5)
	state.set_flag(0, MatchState.Flag.HOME, 0, home, 0.0)
	await film(0.55)


func _film_capture() -> void:
	var state := MatchState.of(self)
	var goal := MatchRules.flag_home(0)
	me.global_position = goal + Vector3(1.2, 0.4, 0)  # near enough for the petals, too far for a real capture
	await wait(5)  # the server goes by its synced position
	state.set_flag(1, MatchState.Flag.CARRIED, 1, me.global_position, 0.0)
	await roll(goal + Vector3(3.2, 0.9, 2.2), goal + Vector3(0, 0.6, 0))
	state.set_flag(1, MatchState.Flag.HOME, 0, MatchRules.flag_home(1), 0.0)
	await film(1.35)
