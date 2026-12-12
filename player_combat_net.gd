class_name PlayerCombatNet
extends PlayerBuildNet

## The server side of hits on the player's networking: applying a hit
## (knockback, damage, slams, stun), health, and refusing actions while
## stunned. Player (player.gd) extends this, so these RPCs live on the same
## player node with the same names as before, and every peer runs it. The
## swing and throw requests themselves stay in player.gd (they need its
## components). Split out of player.gd only to keep files small; see CLAUDE.md rule 1.

## On every peer; only the server changes it (see _take_hit_damage).
var health := PlayerHealth.new()
## Server and owning peer: false from throwing the bat until respawning
## (fists until then). Changed only by spawn_thrown_bat and respawns.
var has_bat := true
## Server: true from a death / score / fall until the respawn countdown ends.
var respawn_pending := false
## Every peer: seconds left of a stun (no swings, throws or builds). The
## server starts it when a heavy hit lands (set_stunned); its own copy is the
## one that refuses requests.
var stun_left := 0.0
## Server: Time.get_ticks_msec() of this player's last heavy swing it accepted.
var _last_heavy_ms := -1000000

@onready var synchronizer: MultiplayerSynchronizer = $MultiplayerSynchronizer


## Every peer, every physics frame: the stun wears off.
func _tick_stun(delta: float) -> void:
	stun_left = maxf(stun_left - delta, 0.0)


func is_stunned() -> bool:
	return stun_left > 0.0


func _server_can_act() -> bool:
	return not is_stunned()


func _server_take_heavy() -> bool:
	var now := Time.get_ticks_msec()
	if not AttackRules.server_heavy_ready(now - _last_heavy_ms):
		return false
	_last_heavy_ms = now
	return true


## Server only: the one path every hit (swing or thrown bat) takes. Hits on a
## teammate or on a player waiting to respawn do nothing.
func _server_apply_hit(target: PlayerCombatNet, knockback_vector: Vector3, damage: float, heavy: bool) -> void:
	if target.respawn_pending or MeleeHitArea.is_teammate(self, target):
		return
	# Knockback runs where the target's movement runs: its owning peer (the
	# synchronizer's authority; the player node's own authority is always 1).
	var owner_peer := target.synchronizer.get_multiplayer_authority()
	var push := knockback_vector.limit_length(MeleeHitArea.KNOCKBACK_STRENGTH)  # never trust the client's size
	push *= PlayerHealth.knockback_multiplier(target.health.current)  # hurt players fly further
	if SlamRule.slams(target.global_position, push, BuildWorld.of(get_tree()).registry):
		damage += SlamRule.SLAM_DAMAGE  # a build blocks the knockback: slammed into it
	target.receive_knockback_rpc.rpc_id(owner_peer, push)
	if heavy:
		target.set_stunned.rpc(AttackRules.STUN_TIME)
	target._take_hit_damage(damage)
	play_hit_effects.rpc(target.global_position)


## Every peer: this player is stunned for `seconds` (a heavy hit landed on it).
@rpc("authority", "call_local", "reliable")
func set_stunned(seconds: float) -> void:
	stun_left = seconds
	_on_stunned()


## The owning peer drops a throw it was charging (Player overrides this).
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
func _server_respawn(_restart := false) -> void:
	pass


@rpc("authority", "call_local", "reliable")
func set_health(value: float) -> void:
	health.current = value


# The owning peer saw its knocked-back player slam into a build. Retired: the
# server scores slams at the hit (SlamRule), so this scores nothing (PlayerHealth).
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
