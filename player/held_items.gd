class_name HeldItems
extends RefCounted

## What the first-person hand holds (the HUD arm rig). Local only, and not
## synced: other players don't see what you hold yet.
##
## Every item follows the same rules, so there is only one way to use them all:
## - each thing is its own slot with its own key (KEYS); nothing shares one;
## - what there is none of can't be taken out, and the wheel passes it by. The
##   bat slot is never empty: without a bat it is bare fists (has_bat);
## - the hand changes only when the player takes something out, or when what it
##   holds runs out: then it goes back to what it held before.
## A teleport kind can be held while any of it is owned, placed ones too, since
## holding one is how placed ones are picked up; what is picked up comes to hand.
## ViewmodelMotion plays the hand: switching, swings, and drawing back while a throw charges.

const BAT := "bat"
## One tool, a button for each piece (PlayerInput).
const BUILD := "build"
const SMOKE := "smoke"
const IMPULSE := "impulse"
const CROSS := TeleportPiece.CROSS
const ORTHO := TeleportPiece.ORTHO
const ZONE := TeleportPiece.ZONE
## Slot order: the hotbar and the mouse wheel's cycle.
const ORDER: Array[String] = [BAT, BUILD, CROSS, ORTHO, ZONE, IMPULSE, SMOKE]
## The default key that takes each item out (PlayerInput); the hotbar shows the set ones. All
## are in reach of a hand on WASD; the cross is on X and the zone on Z.
const KEYS: Dictionary[String, Key] = {
	BAT: KEY_1,
	BUILD: KEY_2,
	CROSS: KEY_X,
	ORTHO: KEY_V,
	ZONE: KEY_Z,
	IMPULSE: KEY_Q,
	SMOKE: KEY_E,
}

## Turns the piece in the hand so its face is to the camera (radians), and holds
## it up far enough (metres) to show whole above the fingers.
const TELEPORT_TURN := Vector3(-0.64, -1.63, -0.35)
const TELEPORT_LIFT := 0.075
## Stands a grenade up on the fist, its side to the camera.
const GRENADE_POSE := Transform3D(Basis(Vector3.BACK, -PI / 4.0), Vector3(0.0, 0.06, 0.03))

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
## Teleport kind -> its model, how many are in stock, and how many are owned
## (in stock or placed).
var _teleports: Dictionary[String, Node3D] = {}
var _teleport_stock: Dictionary[String, int] = {}
var _teleports_owned: Dictionary[String, int] = {}
## What the hand was last given to hold.
var _shown: Node3D
var _shown_item := ""
## What was held before, the last one first: where the hand goes back to.
var _before: Array[String] = []


func _init(skeleton: Skeleton3D) -> void:
	windup = ArmWindup.new()
	var slot := BoneAttachment3D.new()
	slot.name = "HandSlot"
	slot.bone_name = "handslot.r"
	skeleton.add_child(slot)
	_bat = BAT_SCENE.instantiate()
	_build_tool = BUILD_TOOL_SCENE.instantiate()
	_smoke = _posed_grenade(SMOKE_SCENE)
	_impulse = _posed_grenade(IMPULSE_SCENE)
	slot.add_child(_bat)
	slot.add_child(_build_tool)
	slot.add_child(_smoke)
	slot.add_child(_impulse)
	for kind in TeleportPiece.KINDS:
		var plate := TeleportModel.scene(kind).instantiate() as Node3D
		plate.rotation = TELEPORT_TURN
		plate.position = plate.basis.y * TELEPORT_LIFT
		_teleports[kind] = Node3D.new()  # ViewmodelMotion moves this one itself
		_teleports[kind].visible = false
		_teleports[kind].add_child(plate)
		_teleport_stock[kind] = 0
		_teleports_owned[kind] = 0
		slot.add_child(_teleports[kind])
	for model: Node3D in [_bat, _build_tool, _smoke, _impulse]:
		model.visible = false
	motion = ViewmodelMotion.new(skeleton, windup)
	_show(equipped)


## Inside a node of its own, because ViewmodelMotion moves that one itself.
func _posed_grenade(scene: PackedScene) -> Node3D:
	var holder := Node3D.new()
	var grenade := scene.instantiate() as Node3D
	grenade.transform = GRENADE_POSE
	holder.add_child(grenade)
	return holder


## Call once per rendered frame.
func tick(delta: float) -> void:
	motion.tick(delta)


## Takes out `item`, if there is any; the arm rises into view if it wasn't
## already held.
func equip(item: String) -> void:
	if item == equipped or not has(item):
		return
	_before.erase(item)
	_before.push_front(equipped)
	_switch_to(item)


## The next item in ORDER (`step` 1) or the one before (-1) there is any of,
## wrapping round.
func cycle(step: int) -> void:
	var at := ORDER.find(equipped)
	for i in range(1, ORDER.size()):
		var item := ORDER[posmod(at + step * i, ORDER.size())]
		if has(item):
			equip(item)
			return


## True when `item` can be taken out.
func has(item: String) -> bool:
	return _teleports_owned[item] > 0 if is_teleport(item) else count(item) != 0


## How many of `item` there are to use now, or -1 when it never runs out.
func count(item: String) -> int:
	if is_teleport(item):
		return _teleport_stock[item]
	match item:
		SMOKE:
			return smoke_left
		IMPULSE:
			return impulse_left
	return -1


## True for what is used up: grenades and teleport pieces.
static func runs_out(item: String) -> bool:
	return item == SMOKE or item == IMPULSE or is_teleport(item)


static func is_teleport(item: String) -> bool:
	return item in TeleportPiece.KINDS


func set_has_bat(value: bool) -> void:
	var regained := value and not has_bat
	has_bat = value
	_show(equipped, regained and equipped == BAT)  # the bat comes back on respawn


## Sets the smoke grenades left (a throw, or a respawn refilling them).
func set_smoke_left(value: int) -> void:
	if value < smoke_left and not motion.is_throwing():
		motion.play_drop()  # let fall on the spot
	smoke_left = value
	_leave_if_out()


## Sets the impulse grenades left (a throw, or a respawn refilling them).
func set_impulse_left(value: int) -> void:
	impulse_left = value
	_leave_if_out()


## Sets how many of each teleport kind are in stock, and owned altogether.
func set_teleports(stock: Dictionary[String, int], owned: Dictionary[String, int]) -> void:
	var picked_up := ""
	for kind in TeleportPiece.KINDS:
		if stock[kind] > _teleport_stock[kind] and owned[kind] == _teleports_owned[kind]:
			picked_up = kind
	var ran_out := is_teleport(equipped) and _teleport_stock[equipped] > 0 and stock[equipped] == 0
	var placed := is_teleport(equipped) and stock[equipped] < _teleport_stock[equipped]
	_teleport_stock = stock
	_teleports_owned = owned
	if not picked_up.is_empty() and is_teleport(equipped):
		equip(picked_up)
	if placed:
		motion.play_place()
	if ran_out or not has(equipped):
		_go_back()
	_show(equipped)


## True when the held item can be thrown now: the bat, or a grenade.
func can_throw() -> bool:
	if equipped == BAT:
		return has_bat
	return (equipped == SMOKE or equipped == IMPULSE) and count(equipped) > 0


# A count changed: with none left of what is held, the hand goes back.
func _leave_if_out() -> void:
	if not has(equipped):
		_go_back()
	_show(equipped)


# To the last thing held that there still is any of to use, or the bat slot.
func _go_back() -> void:
	while not _before.is_empty():
		var item: String = _before.pop_front()
		if item != equipped and count(item) != 0:
			_switch_to(item)
			return
	_switch_to(BAT)


func _switch_to(item: String) -> void:
	_show(item, true)


# `raised`: the hand goes down for it and comes back up with it.
func _show(item: String, raised := false) -> void:
	equipped = item
	var model := _model_of(item)
	if raised or model != _shown or item != _shown_item:
		_shown = model
		_shown_item = item
		motion.take(model, item, has_bat, raised)


# What the hand holds for this item now, or null for an empty hand.
func _model_of(item: String) -> Node3D:
	match item:
		BAT:
			return _bat if has_bat else null
		BUILD:
			return _build_tool
		SMOKE:
			return _smoke
		IMPULSE:
			return _impulse
	return _teleports[item] if count(item) > 0 else null
