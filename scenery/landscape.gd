extends Node3D

## The land below the arena. On a graphics chip built into the processor it leaves out
## the grass and other small ground cover, which nobody needs to play. Every peer
## decides for its own machine; purely visual.

## Nodes in this group are small things on the ground (scenery/plants.py).
const DETAIL := &"scenery_detail"


func _ready() -> void:
	if RenderingServer.get_video_adapter_type() != RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		return
	for part in find_children("*", "GeometryInstance3D", true, false):
		if part.is_in_group(DETAIL):
			part.queue_free()
