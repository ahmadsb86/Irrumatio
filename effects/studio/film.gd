extends SceneTree

## Dev only: films an effect in the game's own light, frame by frame at 60 a second,
## so its timing can be judged. Use film.sh, which makes the video and a contact sheet:
##   sh effects/studio/film.sh NAME [seconds=1.0] [size=1280x720] [from=x,y,z] [to=x,y,z] [fov=60]
## NAME is a function below, called _film_NAME: it stages the scene, waits with
## _roll() until the camera runs, then sets the effect off.
## measure.gd, built on this, times a busy moment instead.

const MAIN := "res://Main.tscn"
const FIRST_PORT := 20000
const PORTS := 20000
const FPS := 60.0
## Frames filmed before the effect starts.
const LEAD := 6
const ENEMY := 2

var me: Player
var world: BuildWorld
var camera := Camera3D.new()

var _args: Dictionary[String, String] = {}
var _frame := 0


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
	await _host()
	await call("_film_" + given[0])
	print("filmed ", _frame, " frames")
	quit()


func _host() -> void:
	GameSession.launched = true  # no menu
	PlayerShopNet.free_items = true
	var main := (load(MAIN) as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	(main.get("session") as GameSession).port = FIRST_PORT + OS.get_process_id() % PORTS
	(main.get("session") as GameSession).host()
	await wait(30)
	me = main.get_node("1") as Player
	world = BuildWorld.of(self)
	for x in range(1, 12):
		world.add_piece(Vector3(x, -1, 0), PlacementRules.FLOOR, 1)
	for x in range(2, 8):
		for z: int in [-1, 1, 2]:
			world.add_piece(Vector3(x, -1, z), PlacementRules.FLOOR, 1)
	root.add_child(camera)
	(me.get_node("HUD") as CanvasLayer).visible = false


func wait(frames: int) -> void:
	for i in frames:
		await process_frame


## Points the camera (unless the command line did) and films until the effect starts.
func roll(from: Vector3, to: Vector3, fov := 60.0) -> void:
	camera.fov = _value("fov", str(fov)).to_float()
	camera.position = _vector("from", from)
	camera.look_at(_vector("to", to))
	camera.current = true
	await wait(60)
	await film(LEAD / FPS)


## Films this many seconds, one picture a frame.
func film(seconds: float) -> void:
	for i in roundi(seconds * FPS):
		(me.get_node("HUD") as CanvasLayer).visible = false
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_jpg("%s/%04d.jpg" % [_value("out", "."), _frame], 0.92)
		_frame += 1
		await process_frame


func length(otherwise: float) -> float:
	return _value("seconds", str(otherwise)).to_float()


func enemy(at: Vector3) -> Player:
	root.get_node("Main").call("add_player_character", ENEMY)
	var other := root.get_node("Main/" + str(ENEMY)) as Player
	other.sync_position = at
	other.global_position = at
	return other


func _value(key: String, otherwise: String) -> String:
	return _args.get(key, otherwise)


func _vector(key: String, otherwise: Vector3) -> Vector3:
	if not _args.has(key):
		return otherwise
	var p := _args[key].split_floats(",")
	return Vector3(p[0], p[1], p[2])


func _film_break() -> void:
	world.add_piece(Vector3(5, 0, 0), PlacementRules.FLOOR, 1)
	me.global_position = Vector3(3.6, -0.6, 0.6)
	await roll(Vector3(3.0, 1.0, 1.9), Vector3(5, -0.2, 0))
	me.delete_piece(Vector3(5, 0, 0))
	await film(length(0.8))


func _film_break_ramp() -> void:
	world.add_piece(Vector3(5, 0, 0), BuildWorld.ramp_type(Vector3.RIGHT), 1)
	await roll(Vector3(3.6, 1.2, 2.4), Vector3(5, -0.4, 0))
	me.delete_piece(Vector3(5, 0, 0))
	await film(length(0.8))


func _film_build() -> void:
	await roll(Vector3(3.0, 1.0, 1.9), Vector3(5, -0.2, 0))
	me.spawn_floor(Vector3(5, 0, 0))
	await film(0.35)
	me.spawn_ramp(Vector3(6, 1, 0), Vector3.RIGHT)
	await film(0.4)


func _film_damage() -> void:
	world.add_piece(Vector3(5, 0, 0), PlacementRules.FLOOR, 1)
	await roll(Vector3(3.8, 1.0, 1.4), Vector3(5, 0, 0))
	me.damage_piece(Vector3(5, 0, 0))
	await film(length(0.5))


func _film_hit() -> void:
	var other := enemy(Vector3(5, -0.6, 0))
	await roll(Vector3(3.9, -0.3, 0.3), Vector3(5, -0.55, 0))
	me.play_hit_effects(other.global_position)
	await film(length(0.5))


func _film_blast() -> void:
	await roll(Vector3(2.4, 0.6, 2.2), Vector3(5, -0.7, 0))
	me.impulse_blast(Vector3(5, -1, 0))
	await film(length(0.8))


func _film_smoke() -> void:
	await roll(Vector3(1.6, 0.7, 2.8), Vector3(5, -0.4, 0))
	me.drop_smoke(Vector3(5, -1, 0))
	await film(length(0.8))


func _film_smoke_end() -> void:
	await roll(Vector3(1.6, 0.7, 2.8), Vector3(5, -0.4, 0))
	var cloud := SmokeCloud.new()
	me.add_child(cloud)
	cloud.pop(Vector3(5, -1, 0), 1.4)
	await wait(35)
	await film(length(1.3))


func _film_throws() -> void:
	await roll(Vector3(4.5, 0.6, 3.2), Vector3(4.5, -0.3, 0))
	me.spawn_thrown_smoke(Vector3(2, -0.2, 0), Vector3(5, 3, 0))
	await film(length(1.4))
	me.spawn_thrown_impulse(Vector3(2, -0.2, 0), Vector3(5, 3, 0))
	await film(length(1.4))
