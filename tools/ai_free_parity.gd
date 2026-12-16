extends SceneTree

## Checks the GDScript copy of the free bot (AiFreeNav, AiFreeObs,
## AiFreeSenses.masks, AiFreeNet, AiFreeDrive) against the compiled sim:
## rl/free/fexport.py --parity N writes ai/free_parity_cases.json. Run headless:
##   Summer.exe --headless --path . --script res://tools/ai_free_parity.gd
## Prints the largest differences; exits 0 if everything matches.

const TOLERANCE := 1e-3

var first_issue := ""


func _issue(text: String) -> void:
	if first_issue.is_empty():
		first_issue = text


func _initialize() -> void:
	var net := AiFreeNet.load_file("res://ai/free_policy.json")
	var cases: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://ai/free_parity_cases.json"))
	if net == null or not cases is Array:
		print("[free parity] missing ai/free_policy.json or ai/free_parity_cases.json")
		quit(2)
		return
	var bad_mask := 0
	var bad_grid := 0
	var bad_tick := 0
	var worst_flat := 0.0
	var worst_logit := 0.0
	var start := Time.get_ticks_usec()
	for n in (cases as Array).size():
		var case: Dictionary = cases[n]
		var snap: Dictionary = case["snapshot"]
		var me := int(case["me"])
		var t: Array = case["tgt"]
		var pl := {"has_tgt": bool(case["has_tgt"]), "tgt": Vector3i(int(t[0]), int(t[1]), int(t[2]))}
		var drive := AiFreeDrive.new()
		drive.has_tgt = pl["has_tgt"]
		drive.tgt = pl["tgt"]
		drive.replan(snap, me)
		var flat := AiFreeObs.flat(snap, me, drive.nav, pl)
		var want_flat: Array = case["flat"]
		for i in flat.size():
			var d := absf(flat[i] - float(want_flat[i]))
			if d > TOLERANCE:
				_issue("case %d: flat[%d] gd %f sim %f" % [n, i, flat[i], want_flat[i]])
			worst_flat = maxf(worst_flat, d)
		var local := AiFreeObs.local(snap, me, drive.nav)
		var arena := AiFreeObs.arena(snap, me)
		bad_grid += _grid_diff(n, "local", local, case["local"])
		bad_grid += _grid_diff(n, "arena", arena, case["arena"])
		var mask := AiFreeSenses.masks(snap, me, drive.has_tgt)
		var want_mask: Array = case["mask"]
		for k in mask.size():
			if bool(mask[k]) != (int(want_mask[k]) == 1):
				bad_mask += 1
				_issue("case %d: mask[%d] gd %s sim %d" % [n, k, mask[k], want_mask[k]])
		var heads := net.logits(flat, local, arena, want_mask.map(func(v: Variant) -> bool: return int(v) == 1))
		var at := 0
		for h: PackedFloat32Array in heads:
			for k in h.size():
				if int(want_mask[at + k]) == 1:
					worst_logit = maxf(worst_logit, absf(h[k] - float(case["logits"][at + k])))
			at += h.size()
		drive.begin(snap, me, case["pick"])
		var out := drive.tick(snap["players"][me], 0)
		var same := int(out[0]) == int(case["bits"])
		same = same and absf(float(out[1]) - float(case["dyaw"])) < TOLERANCE
		same = same and absf(float(out[2]) - float(case["dpitch"])) < TOLERANCE
		if not same:
			bad_tick += 1
			_issue(
				(
					"case %d pick %s: tick gd %s sim [%d, %f, %f]"
					% [n, case["pick"], out, case["bits"], case["dyaw"], case["dpitch"]]
				)
			)
	var ms := (Time.get_ticks_usec() - start) / 1000.0 / maxf(1.0, (cases as Array).size())
	print("[free parity] %d cases, %.1f ms per decision" % [(cases as Array).size(), ms])
	print(
		"[free parity] mask differences %d, grid differences %d, tick differences %d" % [bad_mask, bad_grid, bad_tick]
	)
	print("[free parity] largest flat difference %.6f, logit difference %.6f" % [worst_flat, worst_logit])
	if not first_issue.is_empty():
		print("[free parity] first: %s" % first_issue)
	var ok := bad_mask == 0 and bad_grid == 0 and bad_tick == 0
	ok = ok and worst_flat <= TOLERANCE and worst_logit <= TOLERANCE
	print("[free parity] %s" % ("OK" if ok else "MISMATCH"))
	quit(0 if ok else 1)


## Cells that differ between a sparse grid (index: value) and the sim's [[index, value]].
func _grid_diff(n: int, name: String, got: Dictionary, want: Array) -> int:
	var bad := 0
	var seen := {}
	for pair: Array in want:
		var i := int(pair[0])
		seen[i] = true
		if int(got.get(i, 0)) != int(pair[1]):
			bad += 1
			_issue("case %d: %s[%d] gd %d sim %d" % [n, name, i, int(got.get(i, 0)), int(pair[1])])
	for i: int in got:
		if not seen.has(i) and int(got[i]) != 0:
			bad += 1
			_issue("case %d: %s[%d] gd %d sim 0" % [n, name, i, int(got[i])])
	return bad
