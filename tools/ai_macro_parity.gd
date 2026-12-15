extends SceneTree

## Checks the GDScript copy of the macro bot (AiPlan, AiThrow, AiMacroObs,
## AiMacroNet, AiSteer) against Python: rl/mexport.py --parity N writes
## ai/macro_parity_cases.json. Run headless:
##   Summer.exe --headless --path . --script res://tools/ai_macro_parity.gd
## Prints the largest differences; exits 0 if everything matches.

const TOLERANCE := 1e-3


func _initialize() -> void:
	var net := AiMacroNet.load_file("res://ai/macro_policy.json")
	var cases: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://ai/macro_parity_cases.json"))
	if net == null or not cases is Array:
		print("[macro parity] missing ai/macro_policy.json or ai/macro_parity_cases.json")
		quit(2)
		return
	var bad_mask := 0
	var bad_steer := 0
	var worst_obs := 0.0
	var worst_logit := 0.0
	var first_issue := ""
	var start := Time.get_ticks_usec()
	var decisions := 0
	for n in (cases as Array).size():
		var case: Dictionary = cases[n]
		var snap: Dictionary = case["snapshot"]
		for me in 2:
			var pl := AiPlan.observe(snap, me)
			var want_mask: Array = case["mask"][me]
			for k in AiPlan.COUNT:
				if int(pl.mask[k]) != int(want_mask[k]):
					bad_mask += 1
					if first_issue.is_empty():
						first_issue = (
							"case %d player %d option %d: mask gd %d py %d" % [n, me, k, pl.mask[k], want_mask[k]]
						)
			var obs := AiMacroObs.build(snap, me, int(case["last_option"][me]), pl.mask)
			var want: Array = case["obs"][me]
			for i in obs.size():
				worst_obs = maxf(worst_obs, absf(obs[i] - float(want[i])))
			var lg := net.logits(obs)
			decisions += 1
			for k in lg.size():
				if int(want_mask[k]) == 1:
					worst_logit = maxf(worst_logit, absf(lg[k] - float(case["logits"][me][k])))
			var steer := AiSteer.new()
			var planned := pl.plan(int(case["option"][me]))
			var want_plan: Array = case["plan"][me]
			var t: Vector3i = planned["target"]
			var got_plan := [int(planned["aim"]), int(planned["press"]), t.x, t.y, t.z]
			var same_plan := int(planned["aim"]) == int(want_plan[0]) and int(planned["press"]) == int(want_plan[1])
			if same_plan and int(planned["press"]) != 0:
				same_plan = t == Vector3i(int(want_plan[2]), int(want_plan[3]), int(want_plan[4]))
			if not same_plan:
				bad_steer += 1
				if first_issue.is_empty():
					first_issue = "case %d player %d: plan gd %s py %s" % [n, me, got_plan, want_plan]
			steer.start(planned, pl.nav, pl.node)
			var seen := bool(snap["memory"][me]["seen"])
			var opp: Dictionary = snap["players"][1 - me] if seen else AiSight.believed(snap, me)["players"][1 - me]
			var out := steer.tick(snap["players"][me], opp, snap["pieces"])
			var same := int(out[0]) == int(case["bits"][me])
			same = same and absf(float(out[1]) - float(case["dyaw"][me])) < TOLERANCE
			same = same and absf(float(out[2]) - float(case["dpitch"][me])) < TOLERANCE
			if not same:
				bad_steer += 1
				if first_issue.is_empty():
					first_issue = (
						"case %d player %d option %d: steer gd %s py [%d, %f, %f]"
						% [n, me, case["option"][me], out, case["bits"][me], case["dyaw"][me], case["dpitch"][me]]
					)
	var ms := (Time.get_ticks_usec() - start) / 1000.0 / maxf(1.0, decisions)
	print("[macro parity] %d cases, %.1f ms per decision" % [(cases as Array).size(), ms])
	print("[macro parity] mask differences %d, steer differences %d" % [bad_mask, bad_steer])
	print("[macro parity] largest obs difference %.6f, logit difference %.6f" % [worst_obs, worst_logit])
	if not first_issue.is_empty():
		print("[macro parity] first: %s" % first_issue)
	var ok := bad_mask == 0 and bad_steer == 0 and worst_obs <= TOLERANCE and worst_logit <= TOLERANCE
	print("[macro parity] %s" % ("OK" if ok else "MISMATCH"))
	quit(0 if ok else 1)
