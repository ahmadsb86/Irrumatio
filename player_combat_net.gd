class_name PlayerCombatNet
extends PlayerBuildNet

## The server side of hits on the player's networking: applying a hit
## (knockback, damage, stun), health, and refusing actions while
## stunned. Player (player.gd) extends this, so these RPCs live on the same
## player node with the same names as before, and every peer runs it. The
## swing and throw requests themselves stay in player.gd (they need its
## components). Split out of player.gd only to keep files small; see CLAUDE.md rule 1.

## Seconds after a spawn in which the player can't be hit.
const SPAWN_PROTECTION := 0.5
## The protection runs from when the server sees the player this close (metres) to its spawn,
## so a slow connection doesn't eat it, but it waits no longer than SPAWN_ARRIVAL_WAIT for that.
const SPAWN_ARRIVAL := 1.0
const SPAWN_ARRIVAL_WAIT := 0.5

## On every peer; only the server changes it (see _take_hit_damage).
var health := PlayerHealth.new()
## Server and owning peer: false until a bat is bought, and from throwing it
## until respawning (fists until then). Changed only by spawn_thrown_bat and
## respawns (PlayerShopNet).
var has_bat := false
## Server: true from a death / score / fall until the respawn countdown ends.
var respawn_pending := false
## Server: seconds left in which nobody can hit this player, because it just spawned.
var spawn_protection_left := 0.0
## Server: seconds left to wait for the owner's new position before the protection runs anyway.
var _spawn_arrival_left := 0.0
## Every peer: seconds left of a stun. Every hit stuns (set_stunned): any
## stun blocks building; a heavy one also blocks swings and throws. The
## server's copy is the one that refuses requests.
var stun_left := 0.0
## Every peer: the current stun came from a heavy hit.
var stun_heavy := false
## Server: Time.get_ticks_msec() of this player's last heavy swing it accepted.
var _last_heavy_ms := -1000000

@onready var synchronizer: MultiplayerSynchronizer = $MultiplayerSynchronizer


## Every peer, every physics frame: the stun wears off.
func _tick_stun(delta: float) -> void:
	stun_left = maxf(stun_left - delta, 0.0)


## Server: the player was just sent to its spawn.
func _server_protect_spawn() -> void:
	spawn_protection_left = SPAWN_PROTECTION
	_spawn_arrival_left = SPAWN_ARRIVAL_WAIT


## Server, every physics frame; `at` is the latest position the owner reported.
func _server_tick_protection(delta: float, at: Vector3) -> void:
	if spawn_protection_left <= 0.0:
		return
	if _spawn_arrival_left > 0.0:
		_spawn_arrival_left -= delta
		if at.distance_to(SeedLayout.spawn_position(str(name).to_int())) > SPAWN_ARRIVAL:
			return
		_spawn_arrival_left = 0.0
	spawn_protection_left -= delta


func is_spawn_protected() -> bool:
	return spawn_protection_left > 0.0


func is_stunned() -> bool:
	return stun_left > 0.0


## A heavy hit's stun: no swings or throws either.
func is_heavy_stunned() -> bool:
	return is_stunned() and stun_heavy


## Server: building is refused during any stun.
func _server_can_act() -> bool:
	return not is_stunned()


## Server: swings, throws and breaking pieces are refused only in a heavy stun.
func _server_can_hit() -> bool:
	return not is_heavy_stunned()


func _server_take_heavy() -> bool:
	var now := Time.get_ticks_msec()
	if not AttackRules.server_heavy_ready(now - _last_heavy_ms):
		return false
	_last_heavy_ms = now
	return true


## Server only: the one path every hit (swing or thrown bat) takes. Hits on a
## teammate, or on a player waiting to respawn or just spawned, do nothing.
func _server_apply_hit(target: PlayerCombatNet, knockback_vector: Vector3, damage: float, heavy: bool) -> void:
	if target.respawn_pending or target.is_spawn_protected() or MeleeHitArea.is_teammate(self, target):
		return
	# Knockback runs where the target's movement runs: its owning peer (the
	# synchronizer's authority; the player node's own authority is always 1).
	var owner_peer := target.synchronizer.get_multiplayer_authority()
	var push := knockback_vector.limit_length(MeleeHitArea.KNOCKBACK_STRENGTH)  # never trust the client's size
	push *= PlayerHealth.knockback_multiplier(target.health.current)  # hurt players fly further
	target.receive_knockback_rpc.rpc_id(owner_peer, push)
	target.set_stunned.rpc(AttackRules.STUN_TIME, heavy)  # every hit stuns; heavy ones also stop hitting
	target._take_hit_damage(damage)
	play_hit_effects.rpc(target.global_position)


## Every peer: this player is stunned for `seconds` by a hit (`heavy` or light).
@rpc("authority", "call_local", "reliable")
func set_stunned(seconds: float, heavy: bool) -> void:
	stun_left = seconds
	stun_heavy = heavy
	_on_stunned()


## The owning peer drops a throw it was charging in a heavy stun (Player overrides this).
func _on_stunned() -> void:
	pass


# --- Network: health ----------------------------------------------------------
# Only the server changes health. It broadcasts the new value (set_health) and,
# on death, tells the owning peer to respawn (its movement runs there).


## Server only: take damage, then share the result; at 0 the player respawns
## at full health.
func _take_hit_damage(amount: float) -> void:
	if not multiplayer.is_server():
		return
	if health.take_damage(amount):
		_server_respawn()
	set_health.rpc(health.current)


## Server only: start the respawn countdown (Player implements it).
func _server_respawn(_restart := false, _seconds := PlayerHealth.RESPAWN_DELAY) -> void:
	pass


@rpc("authority", "call_local", "reliable")
func set_health(value: float) -> void:
	health.current = value


# The owning peer saw its knocked-back player slam into a build. Retired: the
# game has no slam damage any more, so this scores nothing (PlayerHealth).
@rpc("any_peer", "call_local", "reliable")
func report_slam(cell: Vector3) -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	var damage := health.slam_damage_for(cell, global_position, BuildWorld.of(get_tree()))
	if damage > 0.0:
		_take_hit_damage(damage)


@rpc("authority", "call_local", "reliable")
func receive_knockback_rpc(strength_vector: Vector3) -> void:
	velocity += strength_vector
	_on_knocked_back()


## The owning peer lets the push carry before input takes over (Player overrides this).
func _on_knocked_back() -> void:
	pass
