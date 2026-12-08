class_name DebugKnockback
extends RefCounted

## DEBUG ONLY: press K to knock yourself back as if hit from the front, to test
## knockback feel without a second player. Owning peer only, debug builds only,
## and it sends nothing over the network (your movement syncs as usual).
## To strip it: delete this file and the DebugKnockback line in player.gd _input.

const TEST_KEY := KEY_K


## Applies the test knockback when `event` is a K press. Call from _input.
static func handle_input(event: InputEvent, player: Player) -> void:
	var key := event as InputEventKey
	if not OS.is_debug_build() or key == null or not key.pressed or key.echo or key.keycode != TEST_KEY:
		return
	apply(player)


## Same push a bat hit from straight in front would give (MeleeHitArea).
static func apply(player: Player) -> void:
	var away := player.global_transform.basis.z  # backwards, away from a hitter in front
	away.y = 0.0
	var push := (away.normalized() + Vector3.UP * MeleeHitArea.KNOCKBACK_LIFT).normalized()
	player.velocity += push * MeleeHitArea.KNOCKBACK_STRENGTH
	player.movement.start_knockback()
