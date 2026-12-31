class_name WarmUp
extends CanvasLayer

## The loading screen at launch. It shows everything a match can make appear once,
## in a small view nobody sees, so the graphics card's programs for it are ready
## before the menu. Without this the game stood still the first time
## a teleporter, a smoke or a flag carrier showed up, for seconds on a PC that had
## never run it. New models, shaders and effects belong in _things() (or _flat() for
## the HUD's materials), or in a script of their own in loading/warm/;
## tools/hitch_test.ps1 tells which ones are missing.
##
## Each script in loading/warm/ has `static func things() -> Array[Callable]`. Each
## callable makes one Node3D, which is then put in the view (or null, if there is
## nothing to place). What only works inside the tree goes in the node's `ready` signal.
## Every peer, once per launch; no RPCs, and it is gone before a game starts.

const BACK := Color(0.07, 0.08, 0.08)
## The title's size as a share of the window's height.
const TITLE_SHARE := 0.08
const VIEW_SIZE := Vector2i(256, 256)
## The things stand in rows before the camera, further than the teleporters' fading.
const PER_ROW := 7
const SPACING := 1.3
const NEAREST := 3.0
## Frames for the title to be on the screen before the wait.
const SHOW_FIRST := 2
## Frames without new work for the graphics card before it counts as ready.
const QUIET_FRAMES := 6
## And at least this long (ms): drawing has a thread of its own, so frames can pass here
## while it is still busy with one program.
const QUIET_MS := 150
## The Mobile renderer's (fast graphics) programs aren't baked into the game and take longer.
const QUIET_MS_MOBILE := 500
## The longest to wait for that.
const MOST_MS := 20000
const PREVIEW := 0.5
const WORLD_LAYER := 1
const HAND_LAYER := 16
const MAIN := "res://Main.tscn"
const MORE_THINGS := "res://loading/warm/"

## Programs belong to materials and go when the last material using them does, so
## the ones made on the way stay for as long as the game runs.
static var _kept: Dictionary[Material, bool] = {}

var _view := SubViewport.new()
var _placed := 0
## Hits and blasts bring a lamp.
var _spark := OmniLight3D.new()


## Not in a game without a window, and only the first time the main scene loads.
static func needed() -> bool:
	return not GameSession.launched and DisplayServer.get_name() != "headless"


## Shows the loading screen under `parent` until everything is ready.
static func run(parent: Node) -> void:
	var screen := WarmUp.new()
	parent.add_child(screen)
	await screen._show_all(parent)
	screen.queue_free()


func _init() -> void:
	name = "WarmUp"
	layer = 100


func _ready() -> void:
	var back := ColorRect.new()
	back.color = BACK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var title := HudStyle.label(roundi(back.get_viewport_rect().size.y * TITLE_SHARE))
	title.text = MainMenu.TITLE
	title.add_theme_font_override("font", HudStyle.display_font())
	title.set_anchors_preset(Control.PRESET_FULL_RECT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	back.add_child(title)
	_view.size = VIEW_SIZE
	_view.own_world_3d = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.msaa_3d = get_viewport().msaa_3d
	add_child(_view)


func _show_all(main: Node) -> void:
	for i in SHOW_FIRST:
		await get_tree().process_frame
	_light(main)
	# All in one frame: the engine then prepares them side by side on every core, which
	# takes a third of the time that one after the other does.
	for thing in _things() + more_things():
		_place(thing.call() as Node3D)
	await _until_quiet()
	if _mobile():
		# It has programs of their own for what no lamp reaches. What is over by now shows again.
		_spark.visible = false
		var again: Array[Callable] = [_broken, _smoke, _inside_smoke, _blast, _hit]
		for thing in again + more_things():
			_place(thing.call() as Node3D)
		await _until_quiet()
	for node: Node in _view.find_children("*", "GeometryInstance3D", true, false):
		_keep(node as GeometryInstance3D)


# The game's own sky, haze and sun, or the programs would be for something else.
func _light(main: Node) -> void:
	for title: String in ["WorldEnvironment", "Sun", "Fill", "HandSun"]:
		_view.add_child(main.get_node(title).duplicate())
	_spark.position = Vector3(0.0, 1.0, -NEAREST)
	_spark.omni_range = 20.0
	_view.add_child(_spark)
	var camera := Camera3D.new()
	camera.fov = 100.0
	_view.add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 2.2, 0.0), Vector3(0.0, 0.0, -NEAREST - SPACING))
	camera.current = true
	var outside := Camera3D.new()  # the real scenery, drawn behind this screen
	add_child(outside)
	outside.look_at_from_position(Vector3(-1.5, 1.6, 3.2), Vector3(6.0, -1.0, 0.0))
	outside.current = true
	_hand_view(camera)


# The hand is drawn by a camera of its own, over the picture (player.tscn), and what it
# holds needs programs of its own there.
func _hand_view(like: Camera3D) -> void:
	var view := SubViewport.new()
	view.size = VIEW_SIZE
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.msaa_3d = _view.msaa_3d
	view.world_3d = _view.find_world_3d()
	add_child(view)
	var camera := Camera3D.new()
	camera.fov = like.fov
	camera.cull_mask = HAND_LAYER
	camera.environment = Graphics.hand_environment()
	view.add_child(camera)
	camera.global_transform = like.global_transform
	camera.current = true


func _place(thing: Node3D) -> void:
	if thing == null:
		return
	var column := _placed % PER_ROW - (PER_ROW >> 1)
	var row := _placed / float(PER_ROW)
	thing.position = Vector3(column, 0.0, -floorf(row)) * SPACING + Vector3.FORWARD * NEAREST
	_placed += 1
	if thing.get_parent() == null:
		_view.add_child(thing)


# What shows up in the 3D world, each made the way the game makes it.
func _things() -> Array[Callable]:
	var things: Array[Callable] = [_flat, _floor, _ramp, _damaged, _broken, _mint, _flag.bind(false), _flag.bind(true)]
	for kind in TeleportPiece.KINDS:
		things.append(_teleporter.bind(kind, 1.0))
		things.append(_teleporter.bind(kind, PREVIEW))
		things.append(_model.bind(TeleportModel.scene(kind), HAND_LAYER))
	things.append(_beam.bind(1.0))
	things.append(_beam.bind(PREVIEW))
	things.append(_outline)
	things.append(_ban_mark)
	things.append(_smoke)
	things.append(_inside_smoke)
	things.append(_blast)
	things.append(_hit)
	things.append(_carrier)
	for scene: PackedScene in [
		HeldItems.BAT_SCENE, HeldItems.BUILD_TOOL_SCENE, HeldItems.SMOKE_SCENE, HeldItems.IMPULSE_SCENE
	]:
		things.append(_model.bind(scene, HAND_LAYER))
		things.append(_model.bind(scene, WORLD_LAYER))
	return things


## What the scripts in loading/warm/ add. ResourceLoader lists them under their own
## names in an exported game too, where the files are renamed.
static func more_things() -> Array[Callable]:
	var things: Array[Callable] = []
	for file in ResourceLoader.list_directory(MORE_THINGS):
		if file.ends_with(".gd"):
			var script := load(MORE_THINGS + file) as GDScript
			things.append_array(script.call("things") as Array)
	return things


func _floor() -> Node3D:
	var piece := BuildWorld.FLOOR_SCENE.instantiate() as Node3D
	_view.add_child(piece)
	BuildFx.pop_in(piece)
	return piece


func _ramp() -> Node3D:
	return BuildWorld.RAMP_SCENE.instantiate() as Node3D


func _damaged() -> Node3D:
	var piece := _ramp()
	BuildFx.mark_damaged(piece)
	return piece


func _broken() -> Node3D:
	return TileDebris.make(Transform3D.IDENTITY, BuildFx.CLAY)


func _mint() -> Node3D:
	var piece := BuildWorld.FLOOR_SCENE.instantiate() as Floor
	piece.mark_spawn()
	_view.add_child(piece)
	var fx := MintTileFx.dress(piece)
	fx.set_owner_color(HudStyle.ACCENT)
	fx.pulse()
	return piece


func _flag(dropped: bool) -> Node3D:
	var stand := FlagStand.new()
	_view.add_child(stand)
	stand.set_color(HudStyle.DANGER)
	if dropped:
		stand.show_dropped(Vector3.ZERO)
	else:
		stand.show_home(Vector3.ZERO)
	return stand


func _teleporter(kind: String, strength: float) -> Node3D:
	var marker := TeleportMarker.make(kind, HudStyle.ACCENT)
	marker.set_look(true, strength)
	return marker


func _beam(strength: float) -> Node3D:
	return TeleportBeam.make(Vector3.ZERO, Vector3(1.0, 0.0, 0.5), HudStyle.ACCENT, strength)


func _outline() -> Node3D:
	var outline := BuildPreview.new()
	_view.add_child(outline)
	outline.show_piece(PlacementRules.FLOOR, Vector3.ZERO, 0.0)
	return outline


func _ban_mark() -> Node3D:
	var marks := SpawnBanMarks.new()
	marks.show_at([Vector3.ZERO])
	return marks


func _smoke() -> Node3D:
	var cloud := SmokeCloud.new()
	_view.add_child(cloud)
	cloud.pop(Vector3.ZERO)
	return cloud


# What a camera in the cloud sees. The cloud itself shows it only then.
func _inside_smoke() -> Node3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = SmokeCloud.MESH
	mesh.material_override = SmokeCloud.shared_material()
	return mesh


func _blast() -> Node3D:
	var blast := ImpulseBlast.new()
	_view.add_child(blast)
	blast.go_off(Vector3.ZERO)
	return blast


func _hit() -> Node3D:
	return PlayerBuildNet.HIT_SCENE.instantiate() as Node3D


# A player with the flag: the body, the flag on its back and the marks seen through walls.
func _carrier() -> Node3D:
	var body := (load("res://PlayerVisuals.tscn") as PackedScene).instantiate() as Node3D
	body.scale = Vector3.ONE * 0.3
	_view.add_child(body)
	var marker := CarrierMarker.new()
	_view.add_child(marker)
	marker.attach(body, HudStyle.DANGER, HudStyle.ACCENT)
	return body


func _model(scene: PackedScene, layers: int) -> Node3D:
	var model := scene.instantiate() as Node3D
	for found: Node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := found as MeshInstance3D
		mesh.layers = layers
		if layers == WORLD_LAYER:
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return model


# The HUD's own materials (null: plain drawing), all but clear, in a corner. A
# program is for one material and one kind of shape, hence all the kinds.
func _flat() -> Node3D:
	for material: ShaderMaterial in [
		HudStyle.glass_material(),
		HudStyle.glass_material(true),
		HudStyle.icon_material(),
		BuyCard.icon_material(),
		Minimap.glow_material(),
		Minimap.tile_material(),
		MinimapSigns.material(),
		null,
	]:
		var patch := Control.new()
		patch.material = material
		patch.draw.connect(_draw_shapes.bind(patch))
		patch.modulate.a = 0.01
		add_child(patch)
	# A knockout's diamond. A Polygon2D is one more kind of shape.
	var diamond := Polygon2D.new()
	diamond.material = HudStyle.glass_material()
	diamond.polygon = PackedVector2Array([Vector2.ZERO, Vector2(8, 0), Vector2(8, 8)])
	diamond.modulate.a = 0.01
	add_child(diamond)
	_big_letters()
	return null


# Letters this big take a while to draw the first time, so the winner's banner is
# written once here, both ways. On the HUD's own page, because letters are kept by size.
func _big_letters() -> void:
	var page := HudScale.new()
	page.modulate.a = 0.01
	add_child(page)
	page.tree_exiting.connect(_keep_letters.bind(get_viewport()))
	for winner in 2:
		var banner := WinBanner.new()
		page.add_child(banner)
		banner.update(winner, 0)


# The engine throws letters away when no view is left that enlarges them this much. The
# menu doesn't, so a tiny view that draws nothing does until the match starts.
static func _keep_letters(window: Viewport) -> void:
	var keeper := SubViewport.new()
	keeper.name = "KeepLetters"
	keeper.size = Vector2i(2, 2)
	keeper.render_target_update_mode = SubViewport.UPDATE_DISABLED
	keeper.oversampling_override = window.oversampling_override
	window.add_child.call_deferred(keeper)
	window.oversampling_override = 0.0


func _draw_shapes(patch: Control) -> void:
	var corners := PackedVector2Array([Vector2.ZERO, Vector2(8, 0), Vector2(8, 8), Vector2(0, 8)])
	var colors := PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
	patch.draw_rect(Rect2(0, 0, 8, 8), Color.WHITE)
	patch.draw_polygon(corners, colors, corners)
	patch.draw_colored_polygon(corners, Color.WHITE)
	patch.draw_polyline(corners, Color.WHITE, 1.0)
	patch.draw_polyline(corners, Color.WHITE, 1.0, true)
	patch.draw_line(Vector2.ZERO, Vector2(8, 8), Color.WHITE)
	patch.draw_style_box(HudStyle.panel_box(), Rect2(0, 0, 8, 8))


static func _mobile() -> bool:
	return RenderingServer.get_current_rendering_method() == "mobile"


func _until_quiet() -> void:
	var quiet := 0
	var before := -1
	var since := Time.get_ticks_msec()
	var most := since + MOST_MS
	var rest := QUIET_MS_MOBILE if _mobile() else QUIET_MS
	while Time.get_ticks_msec() < most:
		await get_tree().process_frame
		var now := programs_made()
		quiet = quiet + 1 if now == before else 0
		if quiet == 0:
			since = Time.get_ticks_msec()
		before = now
		if quiet >= QUIET_FRAMES and Time.get_ticks_msec() - since >= rest:
			return


## How many programs the graphics card has been given so far (HitchTest counts them too).
static func programs_made() -> int:
	var made := 0
	for info: RenderingServer.RenderingInfo in [
		RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS,
		RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH,
		RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE,
		RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
		RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION,
	]:
		made += RenderingServer.get_rendering_info(info)
	return made


static func _keep(part: GeometryInstance3D) -> void:
	var found: Array[Material] = [part.material_override, part.material_overlay]
	var instance := part as MeshInstance3D
	if instance and instance.mesh:
		for i in instance.mesh.get_surface_count():
			found.append(instance.get_active_material(i))
	var particles := part as GPUParticles3D
	if particles:
		found.append(particles.process_material)
	for material in found:
		if material:
			_kept[material] = true
