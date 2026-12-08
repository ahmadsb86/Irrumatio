class_name CombatWatcher
extends RefCounted

## Turns what every peer already knows (each player's health, set by the
## server's set_health, and their position) into HUD events: hits, knockouts,
## falls, joins and leaves. Owning peer only, read-only: it sends nothing and
## changes no state.
##
## The server sends no "who hit whom", so a hit on an opponent counts as yours
## when it lands within ATTRIBUTION_MS of your last swing or throw. With two
## players that is always right; with more it can credit the wrong player.
## The server resets health on death in the same step, so a knockout shows up
## as health jumping back to full, and a fall as the player coming back up
## from below the respawn line.

signal opponent_hurt(target: Player, amount: float, mine: bool)
signal opponent_down(target: Player, fell: bool, mine: bool)
signal self_hurt(amount: float, from: Vector3)
signal self_down(fell: bool)
signal player_joined(player: Player)
signal player_left(player_name: String)

## A thrown bat flies for a while, and a slam can come SLAM_WINDOW after it.
const ATTRIBUTION_MS := 3000
## One respawn can show up twice (health, then position); count it once.
const DOWN_COOLDOWN_MS := 1500

var _health: Dictionary[String, float] = {}
var _below: Dictionary[String, bool] = {}
var _down_at: Dictionary[String, int] = {}
var _names: Dictionary[String, String] = {}
var _started := false


## Call once per frame. `last_attack_ms` is when the local player last swung
## or threw (Time.get_ticks_msec()), or a negative number.
func update(me: Player, last_attack_ms: int) -> void:
	var now := Time.get_ticks_msec()
	var mine := last_attack_ms >= 0 and now - last_attack_ms <= ATTRIBUTION_MS
	var seen: Dictionary[String, bool] = {}
	for node: Node in me.get_tree().get_nodes_in_group("players"):
		var p := node as Player
		if p == null or not p.is_inside_tree():
			continue
		var key := str(p.name)
		seen[key] = true
		var hp := p.health.current
		var below := p.global_position.y < PlayerMovement.RESPAWN_Y
		if not _health.has(key):
			_health[key] = hp
			_below[key] = below
			_names[key] = HudStyle.player_name(p, me)
			if _started and p != me:
				player_joined.emit(p)
			continue
		var before := _health[key]
		if hp < before:
			if p == me:
				self_hurt.emit(before - hp, _nearest_opponent(me))
			else:
				opponent_hurt.emit(p, before - hp, mine)
		elif hp > before and is_equal_approx(hp, PlayerHealth.MAX_HEALTH):
			_down(p, me, _below[key], mine, now)
		if _below[key] and not below:
			_down(p, me, true, false, now)  # came back up: respawned after a fall
		_health[key] = hp
		_below[key] = below
	for key: String in _health.keys():
		if not seen.has(key):
			player_left.emit(_names[key])
			_health.erase(key)
			_below.erase(key)
			_down_at.erase(key)
			_names.erase(key)
	_started = true


func _down(p: Player, me: Player, fell: bool, mine: bool, now: int) -> void:
	var key := str(p.name)
	var last: int = _down_at.get(key, -DOWN_COOLDOWN_MS)
	if now - last < DOWN_COOLDOWN_MS:
		return
	_down_at[key] = now
	if p == me:
		self_down.emit(fell)
	else:
		opponent_down.emit(p, fell, mine and not fell)


## Where the nearest other player stands, the likeliest source of a hit; the
## local player's own position when alone.
func _nearest_opponent(me: Player) -> Vector3:
	var best := me.global_position
	var best_distance := INF
	for node: Node in me.get_tree().get_nodes_in_group("players"):
		var p := node as Player
		if p == null or p == me:
			continue
		var d := p.global_position.distance_squared_to(me.global_position)
		if d < best_distance:
			best_distance = d
			best = p.global_position
	return best
