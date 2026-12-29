class_name FeelEase
extends RefCounted

## Easing shared by the on-screen feedback: fast in, soft out, never past the
## target and never looping. Pure maths, runs anywhere (the HUD uses it on the
## owning peer only).

## `approach` lands on its target once this close, so nothing redraws for ever.
const SNAP := 0.01


## 0 to 1 over `t` = 0..1: most of the way at once, then settling.
static func out_cubic(t: float) -> float:
	return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 3.0)


## 1 to 0 over `t` = 0..1: drops at once, then trails off.
static func fall(t: float) -> float:
	return pow(1.0 - clampf(t, 0.0, 1.0), 2.0)


## 1 for `hold` seconds, then smoothly to 0 over `fade` seconds.
static func hold_fade(age: float, hold: float, fade: float) -> float:
	return 1.0 - smoothstep(hold, hold + fade, age)


## One frame of `value` closing in on `target`, `rate` per second. Two half
## frames end where one whole frame does, so the frame rate doesn't matter.
static func approach(value: float, target: float, rate: float, delta: float) -> float:
	var next := lerpf(value, target, 1.0 - exp(-rate * delta))
	return target if absf(next - target) < SNAP else next
