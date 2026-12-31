extends RefCounted

## What the pause menu adds to the loading screen, see WarmUp: the blur behind it.


static func things() -> Array[Callable]:
	return [_blur]


# On the window itself, not in the loading screen's small view, whose picture has another format.
static func _blur() -> Node3D:
	var holder := Node3D.new()
	holder.ready.connect(
		func() -> void:
			var layer := CanvasLayer.new()
			layer.layer = PauseMenu.TOP_LAYER
			var blur := MenuBlur.new()
			blur.modulate.a = 0.01
			layer.add_child(MenuBlur.fresh_copy())
			layer.add_child(blur)
			holder.tree_exiting.connect(layer.queue_free)
			holder.get_tree().root.add_child.call_deferred(layer)
	)
	return holder
