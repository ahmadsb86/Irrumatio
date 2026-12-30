class_name MatchBenchMark
extends Node

## Dev only: tells MatchBench when its turn in a frame comes, so that it can time what runs
## between two of them.

signal reached


func _process(_delta: float) -> void:
	reached.emit()
