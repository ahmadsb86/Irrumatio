class_name AiNet
extends RefCounted

## The trained policy network (rl/net.py), loaded from rl/export.py's JSON.
## The piece grid's layer only adds the weight columns of filled cells, which
## keeps a decision cheap enough for GDScript. Runs on the AI's own machine
## only, never sends or receives RPCs.

var _flat_w: Array[PackedFloat32Array] = []
var _flat_b := PackedFloat32Array()
var _grid_cols: Array[PackedFloat32Array] = []  # one column (all outputs) per grid input
var _grid_b := PackedFloat32Array()
var _body_w: Array = []  # two layers, each an Array[PackedFloat32Array] of rows
var _body_b: Array[PackedFloat32Array] = []
var _head_w: Array = []
var _head_b: Array[PackedFloat32Array] = []
var source := ""


static func load_file(path: String) -> AiNet:
	var text := FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		push_error("AiNet: can't read %s" % path)
		return null
	var net := AiNet.new()
	var d := data as Dictionary
	net._flat_w = _rows(d["flat"]["w"])
	net._flat_b = PackedFloat32Array(d["flat"]["b"])
	var grid_rows := _rows(d["grid"]["w"])
	net._grid_b = PackedFloat32Array(d["grid"]["b"])
	for c in AiObs.GRID_SIZE:
		var col := PackedFloat32Array()
		col.resize(grid_rows.size())
		for r in grid_rows.size():
			col[r] = grid_rows[r][c]
		net._grid_cols.append(col)
	for layer: Dictionary in d["body"]:
		net._body_w.append(_rows(layer["w"]))
		net._body_b.append(PackedFloat32Array(layer["b"]))
	for layer: Dictionary in d["heads"]:
		net._head_w.append(_rows(layer["w"]))
		net._head_b.append(PackedFloat32Array(layer["b"]))
	net.source = "%s update %s" % [d.get("run", "?"), d.get("update", "?")]
	return net


static func _rows(w: Array) -> Array[PackedFloat32Array]:
	var out: Array[PackedFloat32Array] = []
	for row: Array in w:
		out.append(PackedFloat32Array(row))
	return out


static func _dense(x: PackedFloat32Array, w: Array, b: PackedFloat32Array, relu: bool) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(b.size())
	for r in b.size():
		var row: PackedFloat32Array = w[r]
		var acc := b[r]
		for c in x.size():
			acc += row[c] * x[c]
		out[r] = maxf(acc, 0.0) if relu else acc
	return out


## Logits of each action head for one observation (AiObs.build).
func logits(obs: PackedFloat32Array) -> Array[PackedFloat32Array]:
	var flat := _dense(obs.slice(0, AiObs.FLAT_SIZE), _flat_w, _flat_b, true)
	var grid := _grid_b.duplicate()
	for c in AiObs.GRID_SIZE:
		if obs[AiObs.FLAT_SIZE + c] != 0.0:
			var col: PackedFloat32Array = _grid_cols[c]
			for r in grid.size():
				grid[r] += col[r]
	for r in grid.size():
		grid[r] = maxf(grid[r], 0.0)
	var h := flat.duplicate()
	h.append_array(grid)
	for k in _body_w.size():
		h = _dense(h, _body_w[k], _body_b[k], true)
	var out: Array[PackedFloat32Array] = []
	for k in _head_w.size():
		out.append(_dense(h, _head_w[k], _head_b[k], false))
	return out


## One action index per head, sampled from the softmax of its logits.
static func sample(heads: Array[PackedFloat32Array], rng: RandomNumberGenerator) -> Array[int]:
	var out: Array[int] = []
	for lg: PackedFloat32Array in heads:
		var top := lg[0]
		for v: float in lg:
			top = maxf(top, v)
		var total := 0.0
		var p := PackedFloat32Array()
		p.resize(lg.size())
		for i in lg.size():
			p[i] = exp(lg[i] - top)
			total += p[i]
		var u := rng.randf() * total
		var pick := lg.size() - 1
		for i in lg.size():
			u -= p[i]
			if u <= 0.0:
				pick = i
				break
		out.append(pick)
	return out
