class_name HeldItems
extends RefCounted

## The bat and build tool shown in the first-person hand (the HUD arm rig).
## Local only, and not synced: other players don't see what you hold yet.
## After the bat is thrown the BAT slot is bare fists until the player
## respawns (has_bat), and ArmWindup draws the arm back while a throw charges.
## Switching items raises the arm into view (ViewmodelMotion).

const BAT := "bat"
const BUILD := "build"

const BAT_SCENE := preload("res://Items/BatItem.tscn")
const BUILD_TOOL_SCENE := preload("res://Items/BuildToolItem.tscn")

var equipped: String = BAT
## False from throwing the bat until respawning: the BAT slot is fists.
var has_bat := true
var windup: ArmWindup
var motion: ViewmodelMotion
var _bat: Node3D
var _build_tool: Node3D


func _init(skeleton: Skeleton3D) -> void:
	windup = ArmWindup.new()
	windup.name = "ArmWindup"
	skeleton.add_child(windup)
	var slot := BoneAttachment3D.new()
	slot.name = "HandSlot"
	slot.bone_name = "handslot.r"
	skeleton.add_child(slot)
	_bat = BAT_SCENE.instantiate()
	_build_tool = BUILD_TOOL_SCENE.instantiate()
	slot.add_child(_bat)
	slot.add_child(_build_tool)
	_show(equipped)
	motion = ViewmodelMotion.new(skeleton)


## Call once per rendered frame.
func tick(delta: float) -> void:
	motion.tick(delta)


## Takes out `item`; the arm rises into view if it wasn't already held.
func equip(item: String) -> void:
	if item == equipped:
		return
	_show(item)
	_play_equip()


func toggle() -> void:
	equip(BUILD if equipped == BAT else BAT)


func set_has_bat(value: bool) -> void:
	var regained := value and not has_bat
	has_bat = value
	_show(equipped)
	if regained and equipped == BAT:
		_play_equip()  # the bat comes back on respawn


## True when a right-click can start charging a throw.
func can_throw() -> bool:
	return equipped == BAT and has_bat


func _show(item: String) -> void:
	equipped = item
	_bat.visible = item == BAT and has_bat
	_build_tool.visible = item == BUILD


func _play_equip() -> void:
	if _bat.visible:
		motion.play_equip(_bat, true)
	elif _build_tool.visible:
		motion.play_equip(_build_tool, false)
	else:
		motion.play_equip(null, false)  # fists: just the rise
