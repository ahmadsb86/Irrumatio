class_name BodyItems
extends RefCounted

## What another player is seen holding: the same models as in the first-person hand, in
## the body's right hand. Every peer but the owner; local only, never sends RPCs.

const WORLD_LAYER := 1
const SCENES: Dictionary[String, PackedScene] = {
	HeldItems.BAT: HeldItems.BAT_SCENE,
	HeldItems.BUILD: HeldItems.BUILD_TOOL_SCENE,
	HeldItems.SMOKE: HeldItems.SMOKE_SCENE,
	HeldItems.IMPULSE: HeldItems.IMPULSE_SCENE,
}

## What is shown now; "" is an empty hand.
var item := ""
var slot: BoneAttachment3D
var _model: Node3D


func _init(skeleton: Skeleton3D) -> void:
	slot = BoneAttachment3D.new()
	slot.name = "HeldItem"
	slot.bone_name = "handslot.r"
	skeleton.add_child(slot)


## Shows `next` in the hand from now on ("" for nothing).
func show(next: String) -> void:
	if next == item:
		return
	item = next
	if _model:
		_model.queue_free()
		_model = null
	if item.is_empty():
		return
	if HeldItems.is_teleport(item):
		_model = TeleportModel.scene(item).instantiate() as Node3D
		_model.rotation = HeldItems.TELEPORT_TURN
		_model.position = _model.basis.y * HeldItems.TELEPORT_LIFT
	else:
		_model = SCENES[item].instantiate() as Node3D
		if item in [HeldItems.SMOKE, HeldItems.IMPULSE]:
			_model.transform = HeldItems.GRENADE_POSE
	slot.add_child(_model)
	for mesh: Node in _model.find_children("*", "VisualInstance3D", true, false) + [_model]:
		if mesh is VisualInstance3D:
			(mesh as VisualInstance3D).layers = WORLD_LAYER


## Hidden for a moment while it is thrown.
func let_go() -> void:
	if _model:
		_model.visible = false
