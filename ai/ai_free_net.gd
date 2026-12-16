class_name AiFreeNet
extends RefCounted

## The free bot's network (rl/free/fnet.py), loaded from rl/free/fexport.py's
## JSON ("kind": "free"). Three input branches (flat, local grid, arena
## columns); the grids are mostly empty, so their layers only add the weight
## columns of their non-zero cells. One masked choice per head. Runs on the
## AI's own machine only, never sends or receives RPCs.

const HIDDEN := -1e9
const ARENA_HEIGHT_SCALE := 1.0 / 128.0

var _flat_w: Array[PackedFloat32Array] = []
var _flat_b := PackedFloat32Array()
var _local_cols: Array[PackedFloat32Array] = []
var _local_b := PackedFloat32Array()
var _arena_cols: Array[PackedFloat32Array] = []
var _arena_b := PackedFloat32Array()
var _body_w: Array = []
var _body_b: Array[PackedFloat32Array] = []
var _head_w: Array[PackedFloat32Array] = []
var _head_b := PackedFloat32Array()
var source := ""


static func is_free(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var start := f.get_buffer(64).get_string_from_utf8()
	return start.contains('"kind":"free"')


static func load_file(path: String) -> AiFreeNet:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_error("AiFreeNet: can't read %s" % path)
		return null
	var d := data as Dictionary
	var net := AiFreeNet.new()
	net._flat_w = AiNet._rows(d["flat"]["w"])
	net._flat_b = PackedFloat32Array(d["flat"]["b"])
	net._local_cols = AiMacroNet._columns(AiNet._rows(d["local"]["w"]))
	net._local_b = PackedFloat32Array(d["local"]["b"])
	net._arena_cols = AiMacroNet._columns(AiNet._rows(d["arena"]["w"]))
	net._arena_b = PackedFloat32Array(d["arena"]["b"])
	for layer: Dictionary in d["body"]:
		net._body_w.append(AiNet._rows(layer["w"]))
		net._body_b.append(PackedFloat32Array(layer["b"]))
	net._head_w = AiNet._rows(d["heads"]["w"])
	net._head_b = PackedFloat32Array(d["heads"]["b"])
	net.source = "%s update %s" % [d.get("run", "?"), d.get("update", "?")]
	return net


## relu(b + sum of the columns of the non-zero cells x value).
static func _sparse(
	cells: Dictionary, cols: Array[PackedFloat32Array], b: PackedFloat32Array, scale_to: int
) -> PackedFloat32Array:
	var out := b.duplicate()
	for c: int in cells:
		var v := float(cells[c])
		if c < scale_to:
			v *= ARENA_HEIGHT_SCALE
		var col: PackedFloat32Array = cols[c]
		for r in out.size():
			out[r] += col[r] * v
	for r in out.size():
		out[r] = maxf(out[r], 0.0)
	return out


## Masked logits of every head, one PackedFloat32Array per head.
func logits(flat: PackedFloat32Array, local: Dictionary, arena: Dictionary, mask: Array) -> Array[PackedFloat32Array]:
	var h := AiNet._dense(flat, _flat_w, _flat_b, true)
	h.append_array(_sparse(local, _local_cols, _local_b, 0))
	h.append_array(_sparse(arena, _arena_cols, _arena_b, 2 * AiFreeObs.ACELLS))
	for k in _body_w.size():
		h = AiNet._dense(h, _body_w[k], _body_b[k], true)
	var out := AiNet._dense(h, _head_w, _head_b, false)
	var heads: Array[PackedFloat32Array] = []
	var at := 0
	for n: int in AiFreeObs.HEAD_N:
		var lg := out.slice(at, at + n)
		for k in n:
			if not bool(mask[at + k]):
				lg[k] = HIDDEN
		heads.append(lg)
		at += n
	return heads


## One choice per head (AiNet.sample: softmax sampling).
static func sample(heads: Array[PackedFloat32Array], rng: RandomNumberGenerator) -> Array:
	return AiNet.sample(heads, rng)
