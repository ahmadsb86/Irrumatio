class_name AiMacroNet
extends RefCounted

## The macro policy network (rl/mnet.py), loaded from rl/mexport.py's JSON
## ("kind": "macro"). One choice over AiPlan.COUNT options; options the mask
## hides get no chance. Sparse inputs (the grid, the walk-to spots) only add the
## weight columns of their non-zero entries. Runs on the AI's own machine only,
## never sends or receives RPCs.

const HIDDEN := -1e9

var _flat_cols: Array[PackedFloat32Array] = []
var _flat_b := PackedFloat32Array()
var _grid_cols: Array[PackedFloat32Array] = []
var _grid_b := PackedFloat32Array()
var _body_w: Array = []
var _body_b: Array[PackedFloat32Array] = []
var _head_w: Array[PackedFloat32Array] = []
var _head_b := PackedFloat32Array()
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
	for layer: Dictionary in d["body"]:
		net._body_w.append(AiNet._rows(layer["w"]))
		net._body_b.append(PackedFloat32Array(layer["b"]))
	net._head_w = AiNet._rows(d["head"]["w"])
	net._head_b = PackedFloat32Array(d["head"]["b"])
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


## The masked logits for one observation (AiMacroObs.build).
func logits(obs: PackedFloat32Array) -> PackedFloat32Array:
	var flat_end := AiMacroObs.FLAT_SIZE
	var grid_end := flat_end + AiMacroObs.GRID_SIZE
	var mask := obs.slice(grid_end)
	var flat := obs.slice(0, flat_end)
	flat.append_array(mask.slice(0, AiPlan.GOTO))
	flat.append_array(mask.slice(AiPlan.GOTO + AiPlan.GOTO_N))
	var grid := obs.slice(flat_end, grid_end)
	for k in AiPlan.CELLS:
		grid.append(mask[AiPlan.GOTO + k * AiPlan.SPOTS])
	var h := _sparse(flat, _flat_cols, _flat_b)
	h.append_array(_sparse(grid, _grid_cols, _grid_b))
	for k in _body_w.size():
		h = AiNet._dense(h, _body_w[k], _body_b[k], true)
	var out := AiNet._dense(h, _head_w, _head_b, false)
	for k in out.size():
		if mask[k] < 0.5:
			out[k] = HIDDEN
	return out


static func sample(lg: PackedFloat32Array, rng: RandomNumberGenerator) -> int:
	var heads: Array[PackedFloat32Array] = [lg]
	return AiNet.sample(heads, rng)[0]
