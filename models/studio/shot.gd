extends SceneTree

## Dev only: takes pictures of models in the game's own light, to check looks fast.
##   Summer.exe --path . --script res://models/studio/shot.gd -- MODE key=value ...
## MODE  item    what=res://Items/BatItem.tscn (or an .obj, or a comma list side by side)
##               four sides on one sheet
##       arena   a built-up arena with flags, mints, teleports and players
##               from=x,y,z to=x,y,z   the camera; fov=75
##       play    hosts a real game and looks through the player's eyes
##               hold=bat|build|cross|ortho|zone|impulse|smoke  yaw=deg pitch=deg
##       menu    the main menu, wait=frames into its flight
## fps=1 also prints the frame time and what was drawn (arena, play)
## out=path.png  size=1280x720

const MAIN := "res://Main.tscn"
## Each run hosts on its own port, so several can run at once.
const FIRST_PORT := 20000
const PORTS := 20000

var _args: Dictionary[String, String] = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var given := OS.get_cmdline_user_args()
	for arg in given:
		var cut := arg.find("=")
		if cut > 0:
			_args[arg.left(cut)] = arg.substr(cut + 1)
	var size := _value("size", "1280x720").split("x")
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(size[0].to_int(), size[1].to_int())
	# The level the game would pick for this card (a started game keeps what it has).
	Graphics.level = Graphics.level_for(RenderingServer.get_video_adapter_type())
	Graphics.apply(root)
	match given[0]:
		"item":
			await _item()
		"arena":
			await _arena()
		"play":
			await _play()
		"menu":
			root.add_child((load(MAIN) as PackedScene).instantiate())
			await _wait(_value("wait", "200").to_int())
	if _args.has("fps"):
		await _measure()
	var out := _value("out", "shot.png")
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()


func _value(key: String, otherwise: String) -> String:
	return _args.get(key, otherwise)


func _vector(key: String, otherwise: Vector3) -> Vector3:
	if not _args.has(key):
		return otherwise
	var p := _args[key].split_floats(",")
	return Vector3(p[0], p[1], p[2])


func _wait(frames: int) -> void:
	for i in frames:
		await process_frame


func _measure() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	await _wait(60)
	var frames := 600
	var from := Time.get_ticks_usec()
	await _wait(frames)
	print("measured: %.2f ms a frame" % ((Time.get_ticks_usec() - from) / 1000.0 / frames))
	for info: int in [
		RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME,
		RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME
	]:
		print("measured: drawn ", RenderingServer.get_rendering_info(info as RenderingServer.RenderingInfo))


# Everything in Main.tscn but its script: sky, lights and scenery.
func _world(into: Node) -> void:
	var main := (load(MAIN) as PackedScene).instantiate()
	for child in main.get_children():
		if child is Node3D or child is WorldEnvironment:
			if child is MultiplayerSpawner:
				continue
			main.remove_child(child)
			child.owner = null
			into.add_child(child)
	main.free()


func _item() -> void:
	_world(root)
	var row := Node3D.new()
	row.position.y = 40.0
	root.add_child(row)
	var x := 0.0
	for path in _value("what", "").split(","):
		var thing := load(path) as Resource
		var node: Node3D
		if thing is Mesh:
			var part := MeshInstance3D.new()
			part.mesh = thing as Mesh
			part.material_override = load("res://models/clay%s.tres" % ("_glow" if "_glow" in path else ""))
			node = part
		else:
			node = (thing as PackedScene).instantiate() as Node3D
		row.add_child(node)
		var box := _bounds(node)
		node.position.x = x - box.position.x
		x += box.size.x * 1.15
		for found in node.find_children("*", "VisualInstance3D", true, false) + ([node] as Array[Node]):
			if found is VisualInstance3D:
				(found as VisualInstance3D).layers = 1
	await _wait(3)
	var all := _bounds(row)
	var middle := row.to_global(all.get_center())
	var reach := all.size.length() * 0.5
	var grid := GridContainer.new()
	grid.columns = 2
	root.add_child(grid)
	for angle: Vector2 in [Vector2(20, -15), Vector2(110, -15), Vector2(200, -35), Vector2(-60, 25)]:
		var holder := SubViewportContainer.new()
		var view := SubViewport.new()
		view.size = root.size / 2
		view.msaa_3d = Viewport.MSAA_4X
		holder.add_child(view)
		grid.add_child(holder)
		var camera := Camera3D.new()
		camera.fov = 30.0
		camera.near = 0.01
		view.add_child(camera)
		var turn := Basis.from_euler(Vector3(deg_to_rad(angle.y), deg_to_rad(angle.x), 0.0))
		camera.position = middle + turn * Vector3.BACK * reach / sin(deg_to_rad(15.0)) * 0.95
		camera.look_at(middle)
	await _wait(20)


static func _bounds(of: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for found in of.find_children("*", "MeshInstance3D", true, false) + ([of] as Array[Node]):
		var part := found as MeshInstance3D
		if part == null or part.mesh == null:
			continue
		var its := of.global_transform.affine_inverse() * part.global_transform * part.get_aabb()
		box = its if first else box.merge(its)
		first = false
	return box


func _arena() -> void:
	_world(root)
	root.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	var world := BuildWorld.of(self)
	_fill(world)
	var teams: Array[Color] = [HudStyle.ACCENT, HudStyle.DANGER]
	for team in 2:
		var stand := FlagStand.new()
		root.add_child(stand)
		stand.set_color(teams[team])
		stand.show_home(SeedLayout.team_spawn_cell(team))
	for cell: Vector3 in SeedLayout.mint_cells():
		var fx := MintTileFx.dress(world.piece_at(cell) as Floor)
		fx.set_owner_color(teams[0] if cell.x < 6.0 else null)
	_teleport("cross", Vector3(5, -1, 0), Vector3(8, -1, 3), teams[0])
	_teleport("ortho", Vector3(3, -1, 0), Vector3(3, -1, 4), teams[0])
	_teleport("zone", Vector3(10, 0, 0), Vector3(11, 0, 1), teams[1])
	for spot: Vector3 in [Vector3(6.2, -1, 0.1), Vector3(4.2, -1, 1.8)]:
		var body := (load("res://PlayerVisuals.tscn") as PackedScene).instantiate() as Node3D
		body.scale = Vector3.ONE * 0.3
		body.position = spot
		body.rotation.y = spot.x * 2.0
		root.add_child(body)
	var camera := Camera3D.new()
	camera.fov = _value("fov", "75").to_float()
	root.add_child(camera)
	camera.position = _vector("from", Vector3(-1.5, 1.6, 3.2))
	camera.look_at(_vector("to", Vector3(6, -1, 0)))
	camera.current = true
	await _wait(90)


# A match some minutes in: a bridge, a way up, side paths to the mints.
func _fill(world: BuildWorld) -> void:
	for x in range(1, 12):
		if x not in [8, 9, 10]:
			world.add_piece(Vector3(x, -1, 0), PlacementRules.FLOOR, 1)
	world.add_piece(Vector3(8, 0, 0), BuildWorld.ramp_type(Vector3.RIGHT), 1)
	for cell: Vector3 in [Vector3(9, 0, 0), Vector3(10, 0, 0), Vector3(11, 0, 0), Vector3(11, 0, 1)]:
		world.add_piece(cell, PlacementRules.FLOOR, 1)
	world.add_piece(Vector3(12, 1, 1), BuildWorld.ramp_type(Vector3.RIGHT), 2)
	for x in range(13, 17):
		world.add_piece(Vector3(x, 1, 1), PlacementRules.FLOOR, 2)
	for z in range(1, 5):
		world.add_piece(Vector3(3, -1, z), PlacementRules.FLOOR, 1)
		world.add_piece(Vector3(5, -1, -z), PlacementRules.FLOOR, 1)
		world.add_piece(Vector3(8, -1, z), PlacementRules.FLOOR, 1)
	world.add_piece(Vector3(4, -1, 2), PlacementRules.FLOOR, 1)
	world.add_piece(Vector3(4, 0, 4), BuildWorld.ramp_type(Vector3.RIGHT), 1)
	for cell: Vector3 in [Vector3(5, 0, 4), Vector3(5, 0, 5)]:
		world.add_piece(cell, PlacementRules.FLOOR, 1)
	world.mark_damaged(Vector3(4, -1, 2))
	# many=N: a crowd of floors on top, to see what lots of builds cost.
	for i in _value("many", "0").to_int():
		world.add_piece(Vector3(i % 20 + 2, 2.0, i / 20.0 - 5.0).floor(), PlacementRules.FLOOR, 1)


func _teleport(kind: String, a: Vector3, b: Vector3, color: Color) -> void:
	for cell: Vector3 in [a, b]:
		var marker := TeleportMarker.make(kind, color)
		marker.position = cell
		root.add_child(marker)
		marker.set_look(true)
	root.add_child(TeleportBeam.make(TeleportMarker.tip_of(a), TeleportMarker.tip_of(b), color))


func _play() -> void:
	GameSession.launched = true  # no menu
	PlayerShopNet.free_items = true
	var main := (load(MAIN) as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	(main.get("session") as GameSession).port = FIRST_PORT + OS.get_process_id() % PORTS
	(main.get("session") as GameSession).host()
	await _wait(30)
	_fill(BuildWorld.of(self))
	var me := main.get_node("1") as Player
	var hold := _value("hold", "bat")
	me._server_stock_teleports({"cross": 2, "ortho": 2, "zone": 2})
	for frame in 400:
		await process_frame
		me.rotation.y = deg_to_rad(_value("yaw", "-90").to_float())
		me.camera.rotation.x = deg_to_rad(_value("pitch", "-8").to_float())
	me.held_items.equip(hold)
	await _wait(120)
	PauseMenu.of(self).visible = false  # a key pressed meanwhile may have opened it
	await _wait(5)
