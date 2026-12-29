class_name WarmAnimation
extends RefCounted

## What the animations can make appear, for the loading screen (WarmUp) to show once
## unseen: the smear behind a fast bat, in the world and in the first-person hand. The
## things others hold and the body left behind by a knockout use models WarmUp has already.

const WORLD_LAYER := 1
const HAND_LAYER := 16


static func things() -> Array[Callable]:
	return [_smear.bind(WORLD_LAYER), _smear.bind(HAND_LAYER)]


static func _smear(layer: int) -> Node3D:
	var smear := BatSmear.new(layer)
	for i in 3:
		smear.mark(0.0, Vector3(i * 0.3, 0.2, 0.0), Vector3(i * 0.3, 0.8, 0.0))
	smear.draw()
	return smear
