class_name HeldItems
extends RefCounted

## The bat, build tool, smoke grenade and impulse grenade shown in the
## first-person hand (the HUD arm rig).
## Local only, and not synced: other players don't see what you hold yet.
## Without a bat (not bought yet, or thrown this life) the BAT slot is bare
## fists (has_bat); the SMOKE and IMPULSE slots are empty without grenades
## (smoke_left, impulse_left). The server hands all three out at each spawn
## (PlayerShopNet). ArmWindup draws the arm back while a
## throw charges.
## Switching items raises the arm into view (ViewmodelMotion).

const BAT := "bat"
const BUILD := "build"
const SMOKE := "smoke"
const IMPULSE := "impulse"
## Slot order: the hotbar and the mouse wheel's cycle.
const ORDER: Array[String] = [BAT, BUILD, SMOKE, IMPULSE]
## The key that takes each item out (PlayerInput); the hotbar shows them.
const KEYS: Dictionary[String, Key] = {BAT: KEY_1, BUILD: KEY_2, SMOKE: KEY_E, IMPULSE: KEY_Q}

const BAT_SCENE := preload("res://Items/BatItem.tscn")
const BUILD_TOOL_SCENE := preload("res://Items/BuildToolItem.tscn")
const SMOKE_SCENE := preload("res://Items/SmokeItem.tscn")
const IMPULSE_SCENE := preload("res://Items/ImpulseItem.tscn")

var equipped: String = BAT
## False means the BAT slot is fists.
var has_bat := false
## Smoke grenades left this life (the server keeps the real count).
var smoke_left := 0
## Impulse grenades left this life (the server keeps the real count).
var impulse_left := 0
var windup: ArmWindup
var motion: ViewmodelMotion
var _bat: Node3D
var _build_tool: Node3D
var _smoke: Node3D
var _impulse: Node3D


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
	_smoke = SMOKE_SCENE.instantiate()
	_impulse = IMPULSE_SCENE.instantiate()
	slot.add_child(_bat)
	slot.add_child(_build_tool)
	slot.add_child(_smoke)
	slot.add_child(_impulse)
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


## The next item in ORDER (`step` 1) or the one before (-1), wrapping round.
func cycle(step: int) -> void:
	var at := ORDER.find(equipped)
	equip(ORDER[posmod(at + step, ORDER.size())])


func set_has_bat(value: bool) -> void:
	var regained := value and not has_bat
	has_bat = value
	_show(equipped)
	if regained and equipped == BAT:
		_play_equip()  # the bat comes back on respawn


## Sets the smoke grenades left (a throw, or a respawn refilling them).
func set_smoke_left(value: int) -> void:
	var regained := value > 0 and smoke_left <= 0
	smoke_left = value
	_show(equipped)
	if regained and equipped == SMOKE:
		_play_equip()


## Sets the impulse grenades left (a throw, or a respawn refilling them).
func set_impulse_left(value: int) -> void:
	var regained := value > 0 and impulse_left <= 0
	impulse_left = value
	_show(equipped)
	if regained and equipped == IMPULSE:
		_play_equip()


## True when the held item can be thrown now: the bat, or a grenade.
func can_throw() -> bool:
	if equipped == BAT:
		return has_bat
	if equipped == SMOKE:
		return smoke_left > 0
	return equipped == IMPULSE and impulse_left > 0


func _show(item: String) -> void:
	equipped = item
	_bat.visible = item == BAT and has_bat
	_build_tool.visible = item == BUILD
	_smoke.visible = item == SMOKE and smoke_left > 0
	_impulse.visible = item == IMPULSE and impulse_left > 0


func _play_equip() -> void:
	if _bat.visible:
		motion.play_equip(_bat, true)
	elif _build_tool.visible:
		motion.play_equip(_build_tool, false)
	elif _smoke.visible:
		motion.play_equip(_smoke, false)
	elif _impulse.visible:
		motion.play_equip(_impulse, false)
	else:
		motion.play_equip(null, false)  # fists: just the rise
