class_name AiThrow
extends RefCounted

## The grenade options of the macro bot: an exact copy of rl/macro.py's
## `_grenades` and `throw_solution`. SMOKE drops a smoke on the bot's own
## cell; SMOKE_AT / IMPULSE_AT throw one at where the bot last saw its
## opponent (its feet), charged so it lands there. AiSteer aims, presses,
## holds and lets go inside one decision. Runs on the AI's own machine only,
## never sends or receives RPCs.

const PITCH := 0.5  # radians up: the launch angle the charge is picked for
const MIN_DIST := 1.0
const MAX_DIST := 3.2
const DROP := 0.4  # aim this far below the opponent's origin
const DT := 1.0 / 165.0
const MAX_HOLD := AiMacroPilot.DECISION_TICKS - 4


static func kind_of(option: int) -> int:
	if option == AiPlan.SMOKE:
		return 1
	if option == AiPlan.SMOKE_AT:
		return 2
	if option == AiPlan.IMPULSE_AT:
		return 3
	return 0


static func press_of(option: int) -> int:
	if option == AiPlan.SMOKE:
		return ReplayClip.BIT_EQUIP_SMOKE | ReplayClip.BIT_HEAVY
	if option == AiPlan.SMOKE_AT:
		return ReplayClip.BIT_EQUIP_SMOKE | ReplayClip.BIT_ATTACK
	return ReplayClip.BIT_EQUIP_IMPULSE | ReplayClip.BIT_ATTACK


## [hold ticks, pitch, ok] to land a grenade thrown from `eye` on `target`.
static func solve(eye: Vector3, target: Vector3) -> Array:
	var g := BatThrow.GRAVITY
	var d := target - eye
	var dist := maxf(sqrt(d.x * d.x + d.z * d.z), 1e-3)
	var dy := d.y
	var denom := 2.0 * cos(PITCH) * cos(PITCH) * (dist * tan(PITCH) - dy)
	var v_need := sqrt(g * dist * dist / maxf(denom, 1e-6))
	var span := SmokeThrow.MAX_SPEED - SmokeThrow.MIN_SPEED
	var hold := clampi(int(ceil((v_need - SmokeThrow.MIN_SPEED) / span / DT)), 1, MAX_HOLD)
	var v := SmokeThrow.MIN_SPEED + span * (hold * DT)
	var disc := v * v * v * v - g * (g * dist * dist + 2.0 * dy * v * v)
	var tan_low := (v * v - sqrt(maxf(disc, 0.0))) / (g * dist)
	var ok := disc >= 0.0 and dist >= MIN_DIST and dist <= MAX_DIST
	return [hold, atan(tan_low), ok]


## Masks and aims of the grenade options (snap: the believed snapshot).
static func fill(pl: AiPlan, snap: Dictionary) -> void:
	var mine: Dictionary = snap["players"][pl.me]
	var opp: Dictionary = snap["players"][1 - pl.me]
	var calm := not (float(mine["stun_left"]) > 0.0 and bool(mine["stun_heavy"]))
	var smoke := int(mine["smoke_left"]) > 0
	var impulse := int(mine["impulse_left"]) > 0
	var opp_live := not bool(opp["pending"])
	var pos := AiObs.vec(mine["pos"])
	var eye := pos + AiSteer.turned(AiSteer.CAMERA_OFFSET, float(mine["yaw"]))
	pl.throw_at = AiObs.vec(opp["pos"]) - Vector3(0.0, DROP, 0.0)
	var sol := solve(eye, pl.throw_at)
	pl.throw_hold = int(sol[0])
	pl.throw_pitch = float(sol[1])
	var ok: bool = sol[2]
	var base := pl.live and calm
	pl.mask[AiPlan.SMOKE] = 1 if base and smoke else 0
	pl.mask[AiPlan.SMOKE_AT] = 1 if base and smoke and opp_live and ok else 0
	pl.mask[AiPlan.IMPULSE_AT] = 1 if base and impulse and opp_live and ok else 0
