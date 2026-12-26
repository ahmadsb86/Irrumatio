class_name TeleportAim
extends RefCounted

## What the teleport tool points at: the floor under the crosshair, within
## building reach, where a piece could go or one of the player's own could be
## picked up. While the tool is out it outlines that floor and shows the
## connections a piece placed there would make. Owning peer only; it changes
## nothing itself, Player asks the server.

## Keeps the outline clear of the floor and the mark lying on it.
const OUTLINE_LIFT := 0.015

var player: Player
var outline := BuildPreview.new()
var _ghost: TeleportGhost
## What the ghost was last worked out for.
var _shown: Array = []


func _init(p_player: Player) -> void:
	player = p_player
	player.add_child(outline)
	_ghost = TeleportGhost.new()
	player.add_child(_ghost)
	TeleportWorld.of(player.get_tree()).changed.connect(_forget)


## The floor cell under the crosshair, or null.
func aimed_floor() -> Variant:
	var ray := player.build_ray
	if not ray.is_colliding():
		return null
	var cell: Variant = BuildWorld.piece_cell(ray.get_collider() as Node)
	return cell if cell != null and player.building_registry.get(cell) == PlacementRules.FLOOR else null


## Where the held piece would go now, or null.
func place_cell() -> Variant:
	var cell: Variant = aimed_floor()
	if cell == null or player.held_items.teleports_left() == 0:
		return null
	var world := TeleportWorld.of(player.get_tree())
	var ok := world.can_place(cell as Vector3, _peer(), BuildWorld.of(player.get_tree()))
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
	var kind := player.held_items.teleport_kind
	if [place, lift, kind] == _shown:
		return
	_shown = [place, lift, kind]
	if place == null and lift == null:
		outline.hide_piece()
	else:
		var cell := (place if place != null else lift) as Vector3
		outline.show_piece(PlacementRules.FLOOR, cell + Vector3.UP * OUTLINE_LIFT, 0.0)
	if place == null:
		_ghost.hide_piece()
	else:
		_ghost.show_piece(kind, place as Vector3, _links_from(kind, place as Vector3))


# The working links a piece of `kind` would have at `cell`.
func _links_from(kind: String, cell: Vector3) -> Array[TeleportLink]:
	var pieces := TeleportWorld.of(player.get_tree()).all()
	var held := TeleportRules.pick(player.teleport_stock, kind, cell)
	var out: Array[TeleportLink] = []
	if held == null:
		return out
	var piece := held.copy()
	var newest := 0
	for other in pieces:
		newest = maxi(newest, other.stamp)
	TeleportRules.put_down(piece, cell, newest + 1, pieces)
	pieces.append(piece)
	for link: TeleportLink in TeleportRules.resolve(pieces)["live"]:
		if link.other_end(piece):
			out.append(link)
	return out


func _peer() -> int:
	return str(player.name).to_int()


func _forget() -> void:
	_shown = []
