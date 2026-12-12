class_name AiMacroObs
extends RefCounted

## What the macro policy sees: an exact copy of rl/mobs.py. AiObs's groups
## (itself, the opponent, the clock, the bridge, the piece grid) with the last
## option's kind in place of the old last action, then the option mask.
## Layout: [FLAT_SIZE | GRID_SIZE | AiPlan.COUNT]. Runs on the AI's own machine
## only, never sends or receives RPCs.

const LAST_SIZE := 11  # AiPlan.CATEGORIES.size()
const FLAT_SIZE := AiObs.SELF_SIZE + AiObs.OPP_SIZE + 1 + 2 * SeedLayout.LINE_LENGTH + LAST_SIZE
const GRID_SIZE := AiObs.GRID_SIZE
const SIZE := FLAT_SIZE + GRID_SIZE + AiPlan.COUNT


static func build(snap: Dictionary, me: int, last_option: int, mask: PackedByteArray) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(SIZE)
	var players: Array = snap["players"]
	var i := AiObs._self(out, 0, players[me], me)
	i = AiObs._opponent(out, i, players[me], players[1 - me], me)
	out[i] = float(snap["round_frac"])
	i += 1
	i = AiObs._bridge(out, i, snap["pieces"], me)
	out[i + AiPlan.category(last_option)] = 1.0
	i += LAST_SIZE
	AiObs._grid(out, i, snap["pieces"], AiObs.vec(players[me]["pos"]), me)
	i += GRID_SIZE
	for k in AiPlan.COUNT:
		out[i + k] = float(mask[k])
	return out
