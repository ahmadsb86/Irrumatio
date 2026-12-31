class_name TeleportAim
extends RefCounted

## What the teleport tool points at: the floor under the crosshair, within
## building reach, else the one on the square in front of the player. A piece could go
## there or one of the player's own be picked up. While the tool is out it outlines that
## floor and shows the connections a piece placed there would make, in the world and
## on the minimap (`plan`, `plan_links`). Owning peer only; it changes
## nothing itself, Player asks the server.

## Keeps the outline clear of the floor and the mark lying on it.
const OUTLINE_LIFT := 0.015
## The square in front is the first of these distances (metres) ahead that is not the player's own.
const AHEAD: Array[float] = [1.0, 1.25, 1.5]
## Furthest (metres) above or below the feet that a floor in front is still picked.
const AHEAD_HEIGHT := 1.6

var player: Player
var outline := BuildPreview.new()
## The piece as it would be placed now, or null, and the connections it would make
## (a new array on every change).
var plan: TeleportPiece
var plan_links: Array[TeleportLink] = []
var _ghost: TeleportGhost
## What the ghost was last worked out for.
var _shown: Array = []


func _init(p_player: Player) -> void:
	player = p_player
	player.add_child(outline)
	_ghost = TeleportGhost.new()
	player.add_child(_ghost)
	TeleportWorld.of(player.get_tree()).changed.connect(_forget)


## The floor cell under the crosshair, else the one in front, or null.
func aimed_floor() -> Variant:
	var ray := player.build_ray
	var cell: Variant = BuildWorld.piece_cell(ray.get_collider() as Node) if ray.is_colliding() else null
	if cell != null and player.building_registry.get(cell) == PlacementRules.FLOOR:
		return cell
	return _floor_in_front()


# The floor on the square in front of the player, wherever up or down it looks, or null.
func _floor_in_front() -> Variant:
	var feet := player.global_position + Vector3.DOWN * GridBody.FEET_BELOW_ORIGIN
	var own := TeleportRules.flat(feet.round())
	for ahead in AHEAD:
		var square := (feet - player.global_basis.z * ahead).round()
		if TeleportRules.flat(square) == own:
			continue
		for level in PlacementRules.BUILD_LEVELS + 1:
			var cell := Vector3(square.x, SeedLayout.LINE_Y + level, square.z)
			var near := absf(cell.y - feet.y) <= AHEAD_HEIGHT
			if near and player.building_registry.get(cell) == PlacementRules.FLOOR:
				return cell
		return null
	return null


## Where the held piece would go now, or null.
func place_cell() -> Variant:
	var cell: Variant = aimed_floor()
	var held := player.held_items
	if cell == null or not HeldItems.is_teleport(held.equipped) or held.count(held.equipped) == 0:
		return null
	var world := TeleportWorld.of(player.get_tree())
	var ok := world.can_place(cell as Vector3, BuildWorld.of(player.get_tree()))
	return cell if ok else null


## The own piece that would be picked up now, or null.
func lift_cell() -> Variant:
	var cell: Variant = aimed_floor()
	var pieces := TeleportWorld.of(player.get_tree()).pieces
	if cell == null or not pieces.has(cell):
		return null
	return cell if pieces[cell].builder == _peer() else null


## Call every physics frame.
func update(held: bool) -> void:
	var place: Variant = place_cell() if held else null
	var lift: Variant = lift_cell() if held else null
	var kind := player.held_items.equipped
	if [place, lift, kind] == _shown:
		return
	_shown = [place, lift, kind]
	if place == null and lift == null:
		outline.hide_piece()
	else:
		var cell := (place if place != null else lift) as Vector3
		outline.show_piece(PlacementRules.FLOOR, cell + Vector3.UP * OUTLINE_LIFT, 0.0)
	if place == null:
		plan = null
		plan_links = []
		_ghost.hide_piece()
	else:
		plan = TeleportPiece.make(0, kind, _peer())
		plan.cell = place as Vector3
		plan_links = _links_from(plan)
		_ghost.show_piece(kind, plan.cell, plan_links)


# The working links `piece` would have.
func _links_from(piece: TeleportPiece) -> Array[TeleportLink]:
	var pieces := TeleportWorld.of(player.get_tree()).all()
	var out: Array[TeleportLink] = []
	pieces.append(piece)
	for link in TeleportRules.links(pieces):
		if link.other_end(piece):
			out.append(link)
	return out


func _peer() -> int:
	return str(player.name).to_int()


func _forget() -> void:
	_shown = []
