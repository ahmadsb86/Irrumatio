extends RefCounted

## What the arena's walls add to the loading screen, see WarmUp.


static func things() -> Array[Callable]:
	return [_wall]


static func _wall() -> Node3D:
	return WallView.make_wall(Vector3(0.5, 0.5, WallLayout.THICKNESS))
