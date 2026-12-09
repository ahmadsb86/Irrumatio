extends SceneTree

## Checks the GDScript copy of the policy (AiObs + AiNet) against Python:
## rl/export.py --parity N writes ai/parity_cases.json (sim states with the
## observation and logits Python computed). Run headless:
##   Summer.exe --headless --path . --script res://tools/ai_parity.gd
## Prints the largest differences; exits 0 if both are within TOLERANCE.

const TOLERANCE := 1e-3


func _initialize() -> void:
	var net := AiNet.load_file("res://ai/policy.json")
	var cases: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://ai/parity_cases.json"))
	if net == null or not cases is Array:
		print("[parity] missing ai/policy.json or ai/parity_cases.json")
		quit(2)
		return
	var worst_obs := 0.0
	var worst_logit := 0.0
	var worst_at := ""
	var start := Time.get_ticks_usec()
	var decisions := 0
	for n in (cases as Array).size():
		var case: Dictionary = cases[n]
		for me in 2:
			var obs := AiObs.build(case["snapshot"], me)
			var want: Array = case["obs"][me]
			for i in obs.size():
				var diff := absf(obs[i] - float(want[i]))
				if diff > worst_obs:
					worst_obs = diff
					worst_at = "case %d player %d input %d: gd %f py %f" % [n, me, i, obs[i], float(want[i])]
			var heads := net.logits(obs)
			decisions += 1
			for h in heads.size():
				var lg: PackedFloat32Array = heads[h]
				for k in lg.size():
					worst_logit = maxf(worst_logit, absf(lg[k] - float(case["logits"][me][h][k])))
	var ms := (Time.get_ticks_usec() - start) / 1000.0 / maxf(1.0, decisions)
	print("[parity] %d cases: largest obs difference %.6f (%s)" % [(cases as Array).size(), worst_obs, worst_at])
	print("[parity] largest logit difference %.6f, %.1f ms per decision" % [worst_logit, ms])
	var ok := worst_obs <= TOLERANCE and worst_logit <= TOLERANCE
	print("[parity] %s" % ("OK" if ok else "MISMATCH"))
	quit(0 if ok else 1)
