class_name AiMacroNet
extends RefCounted

## The macro policy network (rl/mnet.py), loaded from rl/mexport.py's JSON
## ("kind": "macro"). One choice over AiPlan.COUNT options; options the mask
## hides get no chance. Three input branches (flat, grid, arena), as in
## rl/mnet.py; sparse inputs only add the weight columns of their non-zero
## entries. Runs on the AI's own machine only, never sends or receives RPCs.

const HIDDEN := -1e9

var _flat_cols: Array[PackedFloat32Array] = []
var _flat_b := PackedFloat32Array()
var _grid_cols: Array[PackedFloat32Array] = []
var _grid_b := PackedFloat32Array()
var _arena_cols: Array[PackedFloat32Array] = []
var _arena_b := PackedFloat32Array()
var _body_w: Array = []
var _body_b: Array[PackedFloat32Array] = []
var _head_w: Array[PackedFloat32Array] = []
var _head_b := PackedFloat32Array()
var _cat_w: Array[PackedFloat32Array] = []
var _cat_b := PackedFloat32Array()
var source := ""


static func is_macro(path: String) -> bool:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data is Dictionary and str((data as Dictionary).get("kind", "")) == "macro"


static func load_file(path: String) -> AiMacroNet:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_error("AiMacroNet: can't read %s" % path)
		return null
	var d := data as Dictionary
	var net := AiMacroNet.new()
	net._flat_cols = _columns(AiNet._rows(d["flat"]["w"]))
	net._flat_b = PackedFloat32Array(d["flat"]["b"])
	net._grid_cols = _columns(AiNet._rows(d["grid"]["w"]))
	net._grid_b = PackedFloat32Array(d["grid"]["b"])
	if not d.has("arena"):
		push_error("AiMacroNet: %s is from before the arena input; export it again (rl/mexport.py)" % path)
		return null
	net._arena_cols = _columns(AiNet._rows(d["arena"]["w"]))
	net._arena_b = PackedFloat32Array(d["arena"]["b"])
	for layer: Dictionary in d["body"]:
		net._body_w.append(AiNet._rows(layer["w"]))
		net._body_b.append(PackedFloat32Array(layer["b"]))
	net._head_w = AiNet._rows(d["head"]["w"])
	net._head_b = PackedFloat32Array(d["head"]["b"])
	net._cat_w = AiNet._rows(d["head_cat"]["w"])
	net._cat_b = PackedFloat32Array(d["head_cat"]["b"])
	net.source = "%s update %s" % [d.get("run", "?"), d.get("update", "?")]
	return net


static func _columns(rows: Array[PackedFloat32Array]) -> Array[PackedFloat32Array]:
	var cols: Array[PackedFloat32Array] = []
	var n := rows[0].size()
	for c in n:
		var col := PackedFloat32Array()
		col.resize(rows.size())
		for r in rows.size():
			col[r] = rows[r][c]
		cols.append(col)
	return cols


static func _sparse(
	x: PackedFloat32Array, cols: Array[PackedFloat32Array], b: PackedFloat32Array
) -> PackedFloat32Array:
	var out := b.duplicate()
	for c in x.size():
		var v := x[c]
		if v != 0.0:
			var col: PackedFloat32Array = cols[c]
			for r in out.size():
				out[r] += col[r] * v
	for r in out.size():
		out[r] = maxf(out[r], 0.0)
	return out


## Log-probabilities of every option for one observation (AiMacroObs.build):
## log p(kind) + log p(option | kind), as rl/mnet.py `combine`.
func logits(obs: PackedFloat32Array) -> PackedFloat32Array:
	var flat_end := AiMacroObs.FLAT_SIZE
	var grid_end := flat_end + AiMacroObs.GRID_SIZE
	var arena_end := grid_end + AiMacroObs.ARENA_SIZE
	var mask := obs.slice(arena_end)
	var flat := obs.slice(0, flat_end)
	flat.append_array(mask.slice(0, AiPlan.GOTO))
	flat.append_array(mask.slice(AiPlan.GOTO + AiPlan.GOTO_N))
	var grid := obs.slice(flat_end, grid_end)
	for k in AiPlan.CELLS:
		grid.append(mask[AiPlan.GOTO + k * AiPlan.SPOTS])
	var h := _sparse(flat, _flat_cols, _flat_b)
	h.append_array(_sparse(grid, _grid_cols, _grid_b))
	h.append_array(_sparse(obs.slice(grid_end, arena_end), _arena_cols, _arena_b))
	for k in _body_w.size():
		h = AiNet._dense(h, _body_w[k], _body_b[k], true)
	var out := AiNet._dense(h, _head_w, _head_b, false)
	for k in out.size():
		if mask[k] < 0.5:
			out[k] = HIDDEN
	return _combine(out, AiNet._dense(h, _cat_w, _cat_b, false), mask)


static func _combine(lg: PackedFloat32Array, cat: PackedFloat32Array, mask: PackedFloat32Array) -> PackedFloat32Array:
	var kinds := AiPlan.CATEGORIES.size()
	var lse := PackedFloat32Array()
	lse.resize(kinds)
	var top := -INF
	for c in kinds:
		var lo := AiPlan.CATEGORIES[c]
		var hi := AiPlan.CATEGORIES[c + 1] if c + 1 < kinds else AiPlan.COUNT
		var m := -INF
		var valid := false
		for k in range(lo, hi):
			m = maxf(m, lg[k])
			valid = valid or mask[k] > 0.5
		var total := 0.0
		for k in range(lo, hi):
			total += exp(lg[k] - m)
		lse[c] = m + log(total)
		if not valid:
			cat[c] = HIDDEN
		top = maxf(top, cat[c])
	var cat_total := 0.0
	for c in kinds:
		cat_total += exp(cat[c] - top)
	var out := PackedFloat32Array()
	out.resize(lg.size())
	for c in kinds:
		var lo := AiPlan.CATEGORIES[c]
		var hi := AiPlan.CATEGORIES[c + 1] if c + 1 < kinds else AiPlan.COUNT
		var cat_lp := cat[c] - top - log(cat_total)
		for k in range(lo, hi):
			out[k] = cat_lp + lg[k] - lse[c]
	return out


static func sample(lg: PackedFloat32Array, rng: RandomNumberGenerator) -> int:
	var heads: Array[PackedFloat32Array] = [lg]
	return AiNet.sample(heads, rng)[0]
