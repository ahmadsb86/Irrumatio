class_name AiBrain
extends RefCounted

## A small neural network (one tanh hidden layer, tanh outputs) loaded from a
## genome file the Python trainer (training/genome.py) writes. Pure maths, no
## networking: the AI's own peer runs it to turn AiSenses' inputs into
## AiActions' outputs.
##
## Genome file: {"layers": [inputs, hidden, outputs], "weights": [...]}, with
## the weights flat in this order: hidden x inputs, hidden biases,
## outputs x hidden, output biases (row-major, one row per neuron).

var inputs := 0
var hidden := 0
var outputs := 0
var _w1 := PackedFloat32Array()
var _b1 := PackedFloat32Array()
var _w2 := PackedFloat32Array()
var _b2 := PackedFloat32Array()


## A brain from a genome file, or null (with an error) when it can't be read.
static func load_file(path: String) -> AiBrain:
	var text := FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		push_error("AiBrain: can't read genome %s" % path)
		return null
	var brain := AiBrain.new()
	if not brain.setup(data as Dictionary):
		push_error("AiBrain: genome %s has the wrong shape" % path)
		return null
	return brain


## Fills the network from a parsed genome. Returns false when sizes don't match.
func setup(data: Dictionary) -> bool:
	var layers: Array = data.get("layers", [])
	var weights: Array = data.get("weights", [])
	if layers.size() != 3:
		return false
	inputs = int(layers[0])
	hidden = int(layers[1])
	outputs = int(layers[2])
	var sizes: Array[int] = [hidden * inputs, hidden, outputs * hidden, outputs]
	var total := 0
	for s: int in sizes:
		total += s
	if weights.size() != total:
		return false
	var flat := PackedFloat32Array(weights)
	var at := 0
	_w1 = flat.slice(at, at + sizes[0])
	at += sizes[0]
	_b1 = flat.slice(at, at + sizes[1])
	at += sizes[1]
	_w2 = flat.slice(at, at + sizes[2])
	at += sizes[2]
	_b2 = flat.slice(at, at + sizes[3])
	return true


## The network's outputs (each -1..1) for these inputs.
func think(x: PackedFloat32Array) -> PackedFloat32Array:
	var h := PackedFloat32Array()
	h.resize(hidden)
	for j in hidden:
		var s := _b1[j]
		var row := j * inputs
		for i in inputs:
			s += _w1[row + i] * x[i]
		h[j] = tanh(s)
	var out := PackedFloat32Array()
	out.resize(outputs)
	for k in outputs:
		var s := _b2[k]
		var row := k * hidden
		for j in hidden:
			s += _w2[row + j] * h[j]
		out[k] = tanh(s)
	return out
