class_name AttackRules
extends RefCounted

## Light and heavy swings. Left click is a light swing, right click a heavy
## one. A heavy swing takes twice as long (cooldown and arm animation), breaks
## a build in one hit and stuns the player it lands on; a light swing needs
## two hits on a build (the first tints it, BuildFx.mark_damaged). A stunned
## player can't swing, throw or build for STUN_TIME. Pure rules, used by the
## owning peer (cooldowns) and the server (stun, heavy rate check); player.gd
## does the networking. Never sends RPCs.
##
## Tuning knobs: LIGHT_COOLDOWN, HEAVY_COOLDOWN, STUN_TIME.

const LIGHT_COOLDOWN := 0.5
const HEAVY_COOLDOWN := LIGHT_COOLDOWN * 2.0
## The heavy swing's arm animation runs this many times slower than the light one.
const HEAVY_ANIM_STRETCH := 2.0
## Seconds a heavy hit stuns its target.
const STUN_TIME := 1.0
## Server: heavy swings closer together than this share of HEAVY_COOLDOWN are
## refused (network jitter can bunch two honest swings a little).
const SERVER_COOLDOWN_SHARE := 0.8
## The hand animation state each swing plays (the heavy one is added at run
## time by HeldItems, a slowed copy of the light one).
const LIGHT_ANIM := "slice"
const HEAVY_ANIM := "heavy"


static func cooldown(heavy: bool) -> float:
	return HEAVY_COOLDOWN if heavy else LIGHT_COOLDOWN


## Server: may a heavy swing come now, `since_last_ms` after the last one?
static func server_heavy_ready(since_last_ms: int) -> bool:
	return since_last_ms >= int(HEAVY_COOLDOWN * SERVER_COOLDOWN_SHARE * 1000.0)


## A slower copy of the hand state machine's light swing, for the heavy one.
## The state machine resource is shared by every player instance, so it is
## added once.
static func add_heavy_animation(machine: AnimationNodeStateMachine) -> void:
	if machine.has_node(HEAVY_ANIM) or not machine.has_node(LIGHT_ANIM):
		return
	var light := machine.get_node(LIGHT_ANIM) as AnimationNodeAnimation
	var heavy := light.duplicate() as AnimationNodeAnimation
	heavy.timeline_length = light.timeline_length * HEAVY_ANIM_STRETCH
	machine.add_node(HEAVY_ANIM, heavy, machine.get_node_position(LIGHT_ANIM) + Vector2(0, 112))
	var into := AnimationNodeStateMachineTransition.new()
	into.xfade_time = 0.1
	machine.add_transition("idle", HEAVY_ANIM, into)
	var back := AnimationNodeStateMachineTransition.new()
	back.xfade_time = 0.1
	back.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
	back.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	machine.add_transition(HEAVY_ANIM, "idle", back)
