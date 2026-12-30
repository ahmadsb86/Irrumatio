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

## Shaders lit at their corners, with what is added to each one's render_mode.
const LIGHTER: Dictionary[String, String] = {
	"res://scenery/far_clay.gdshader": ", vertex_lighting, shadows_disabled",
	"res://effects/smoke_puffs.gdshader": ", vertex_lighting",
	"res://player/smoke_cloud.gdshader": ", vertex_lighting, shadows_disabled",  # only seen from inside
	"res://effects/clay_burst.gdshader": ", vertex_lighting",
	"res://player/impulse_blast.gdshader": ", vertex_lighting",
}
## What each of their render_modes has, so where to add it.
const WRAP := "diffuse_lambert_wrap"

static var on := false
static var _shaders: Dictionary[String, Shader] = {}
static var _copies: Array[WeakRef] = []


static func apply(fast: bool) -> void:
	if fast == on:
		return
	on = fast
	HudStyle.set_plain_glass(fast)
	for path in LIGHTER:
		if not _shaders.has(path):
			_shaders[path] = load(path) as Shader
		var shader := _shaders[path]
		var lighter := WRAP + LIGHTER[path]
		shader.code = shader.code.replace(WRAP, lighter) if fast else shader.code.replace(lighter, WRAP)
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
