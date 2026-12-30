class_name FastLook
extends RefCounted

## What Graphics.Level.FAST leaves out of the clay and the HUD, for as many frames as can be:
## the finger prints, light worked out for every pixel (the clay's faces are flat, so once a
## corner is nearly the same), the same and the arena's shadows on the land far below, and the
## blur behind the HUD's panels. Every peer for itself, no
## RPCs.

## Everything made of plain engine clay. The copies that code makes are kept in _copies.
const CLAYS: Array[StandardMaterial3D] = [
	preload("res://models/clay.tres"),
	preload("res://models/clay_tile.tres"),
	preload("res://models/clay_print.tres"),
]

const LAND_LOOK := "diffuse_lambert_wrap, specular_disabled"
const LAND_FAST := LAND_LOOK + ", vertex_lighting, shadows_disabled"

static var on := false
## Not a constant, because the script changes it.
static var _land: Shader = preload("res://scenery/far_clay.gdshader")
static var _copies: Array[WeakRef] = []


static func apply(fast: bool) -> void:
	if fast == on:
		return
	on = fast
	HudStyle.set_plain_glass(fast)
	_land.code = _land.code.replace(LAND_LOOK, LAND_FAST) if fast else _land.code.replace(LAND_FAST, LAND_LOOK)
	for clay in CLAYS:
		_change(clay)
	var alive: Array[WeakRef] = []
	for copy in _copies:
		var clay := copy.get_ref() as StandardMaterial3D
		if clay:
			_change(clay)
			alive.append(copy)
	_copies = alive


## A copy of a clay that follows the setting too.
static func copy_of(clay: StandardMaterial3D) -> StandardMaterial3D:
	var copy := clay.duplicate() as StandardMaterial3D
	# While the finger prints are off, the engine leaves them out of a copy.
	copy.normal_texture = clay.normal_texture
	copy.normal_scale = clay.normal_scale
	_copies.append(weakref(copy))
	return copy


static func _change(clay: StandardMaterial3D) -> void:
	clay.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX if on else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	if clay.normal_texture:
		clay.normal_enabled = not on
