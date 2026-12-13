class_name AttackRules
extends RefCounted

## Light and heavy swings. Left click is a light swing (a stab,
## ViewmodelMotion), right click a heavy one (a sweeping slice, SWING_ANIM). A
## heavy swing takes 1.5x as long to recover
## and breaks a build in one hit; a light swing needs two hits on a build (the
## first tints it, BuildFx.mark_damaged). Every hit stuns its target for
## STUN_TIME: a light stun stops building, a heavy stun also stops swinging
## and throwing. Pure rules, used by the
## owning peer (cooldowns) and the server (stun, heavy rate check); player.gd
## does the networking. Never sends RPCs.
##
## Tuning knobs: LIGHT_COOLDOWN, HEAVY_COOLDOWN, STUN_TIME.

const LIGHT_COOLDOWN := 0.5
## A heavy swing's recovery, as a multiple of the light one's.
const HEAVY_COOLDOWN_SCALE := 1.5
const HEAVY_COOLDOWN := LIGHT_COOLDOWN * HEAVY_COOLDOWN_SCALE
## Seconds any hit stuns its target (light and heavy alike).
const STUN_TIME := 0.5
## Server: heavy swings closer together than this share of HEAVY_COOLDOWN are
## refused (network jitter can bunch two honest swings a little).
const SERVER_COOLDOWN_SHARE := 0.8
## The hand animation state the heavy swing (and the throw) plays; ViewmodelClips trims it.
const SWING_ANIM := "slice"


static func cooldown(heavy: bool) -> float:
	return HEAVY_COOLDOWN if heavy else LIGHT_COOLDOWN


## Server: may a heavy swing come now, `since_last_ms` after the last one?
static func server_heavy_ready(since_last_ms: int) -> bool:
	return since_last_ms >= int(HEAVY_COOLDOWN * SERVER_COOLDOWN_SHARE * 1000.0)
