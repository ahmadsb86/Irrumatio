class_name HeldItems
extends RefCounted

## The bat and build tool shown in the first-person hand (the HUD arm rig).
## Local only, and not synced: other players don't see what you hold yet.

const BAT := "bat"
const BUILD := "build"

const BAT_SCENE := preload("res://Items/BatItem.tscn")
const BUILD_TOOL_SCENE := preload("res://Items/BuildToolItem.tscn")

signal equipped_changed(item: String)

var equipped: String = BAT
var _bat: Node3D
var _build_tool: Node3D


func _init(skeleton: Skeleton3D) -> void:
	var slot := BoneAttachment3D.new()
	slot.name = "HandSlot"
	slot.bone_name = "handslot.r"
	skeleton.add_child(slot)
	_bat = BAT_SCENE.instantiate()
	_build_tool = BUILD_TOOL_SCENE.instantiate()
	slot.add_child(_bat)
	slot.add_child(_build_tool)
	equip(equipped)


func equip(item: String) -> void:
	equipped = item
	_bat.visible = item == BAT
	_build_tool.visible = item == BUILD
	equipped_changed.emit(item)


func toggle() -> void:
	equip(BUILD if equipped == BAT else BAT)
