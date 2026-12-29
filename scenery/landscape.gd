extends Node3D

## The land below the arena. The grass and other small ground cover only show on a PC
## that runs everything at full strength (Graphics.level), since nobody needs them to
## play. The level can also drop during a match, so it is looked at all the time.
## Every peer for its own machine; purely visual.

## Nodes in this group are small things on the ground (scenery/plants.py).
const DETAIL := &"scenery_detail"

var _shown := true


func _process(_delta: float) -> void:
	var wanted := Graphics.level == Graphics.Level.HIGH
	if wanted == _shown:
		return
	_shown = wanted
	for part in find_children("*", "GeometryInstance3D", true, false):
		if part.is_in_group(DETAIL):
			(part as GeometryInstance3D).visible = wanted
