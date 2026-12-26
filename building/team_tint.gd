class_name TeamTint
extends RefCounted

## Colours the other team's builds a dusty red, so you can tell whose piece
## you stand on; your own team's keep the purple of their scenes, untouched. Every peer
## dresses its own pieces, so each team sees the other's in red. Purely visual,
## never sends RPCs.
##
## The red keeps a fair share of green and blue, because BuildFx.mark_damaged
## takes those down: a damaged enemy piece drops to a deep crimson as clearly
## as a purple one turns pinker.

const ENEMY_COLOR := Color(0.74, 0.31, 0.32)
## The grid of the prototype textures, drawn here because no red one is this
## muted: pixels per metre, then how white each spacing's lines are.
const TEXTURE_SIZE := 1024
const LINE_WIDTH := 2
const GRID: Dictionary[int, float] = {128: 0.05, 256: 0.18, 512: 0.8}

## A scene's own material -> its enemy version, shared by every such piece.
static var _enemy: Dictionary[StandardMaterial3D, StandardMaterial3D] = {}
static var _texture: ImageTexture


## Call on a new piece before BuildFx.pop_in. A piece nobody built
## (builder 0: spawn floors, mints) keeps its look.
static func dress(piece: Node3D, builder_peer: int, my_peer: int) -> void:
	if builder_peer <= 0 or SeedLayout.same_team(builder_peer, my_peer):
		return
	for child: Node in piece.get_children():
		var mesh := child as MeshInstance3D
		if mesh == null:
			continue
		var own := mesh.get_active_material(0) as StandardMaterial3D
		if own:
			mesh.material_override = _enemy_version(own)


static func _enemy_version(own: StandardMaterial3D) -> StandardMaterial3D:
	if not _enemy.has(own):
		var mat := own.duplicate() as StandardMaterial3D
		mat.albedo_texture = _enemy_texture()
		_enemy[own] = mat
	return _enemy[own]


static func _enemy_texture() -> ImageTexture:
	if _texture == null:
		var image := Image.create_empty(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGB8)
		image.fill(ENEMY_COLOR)
		for spacing in GRID:  # finest first: stronger lines go over fainter ones
			var color := ENEMY_COLOR.lerp(Color.WHITE, GRID[spacing])
			for at in range(0, TEXTURE_SIZE + 1, spacing):
				var from := at - LINE_WIDTH / 2
				image.fill_rect(Rect2i(from, 0, LINE_WIDTH, TEXTURE_SIZE), color)
				image.fill_rect(Rect2i(0, from, TEXTURE_SIZE, LINE_WIDTH), color)
		image.generate_mipmaps()
		_texture = ImageTexture.create_from_image(image)
	return _texture
