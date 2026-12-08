extends Node3D

var multiplayer_peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()

@onready var menu: Control = $Menu


# Dev launch flags (after "--" on the command line), used by tools/run_host_client.ps1:
#   --host / --join      press HOST / JOIN automatically
#   --port=NNNN          port to use instead of the menu's default
#   --smoke-seconds=N    after N seconds print how many players this peer sees, then quit
#   --smoke-build        host and client each build and break a piece through the
#                        normal requests; the smoke run then compares both worlds
#   --smoke-hit          the host swings the bat at the client's player, and the
#                        client reports whether the knockback and damage reached it
# Normal play (no flags) is unchanged.
func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for arg: String in args:
		if arg.begins_with("--port="):
			$Menu/Port.text = arg.trim_prefix("--port=")
	if "--host" in args:
		multiplayer.peer_connected.connect(func(id: int) -> void: print("[net] peer connected: ", id))
		_on_host_pressed.call_deferred()
	elif "--join" in args:
		multiplayer.connected_to_server.connect(func() -> void: print("[net] connected to server"))
		multiplayer.connection_failed.connect(func() -> void: print("[net] connection failed"))
		_on_join_pressed.call_deferred()
	if "--smoke-build" in args:
		_smoke_build.call_deferred("--host" in args)
	if "--smoke-hit" in args:
		_smoke_hit.call_deferred("--host" in args)
	for arg: String in args:
		if arg.begins_with("--smoke-seconds="):
			_finish_smoke_run(arg.trim_prefix("--smoke-seconds=").to_float())


func _finish_smoke_run(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
	var role := "host" if multiplayer.is_server() else "client"
	print("[net] %s sees %d players" % [role, get_tree().get_nodes_in_group("players").size()])
	var cells: Array[String] = []
	for cell: Vector3 in BuildWorld.of(get_tree()).registry:
		cells.append("%s=%s" % [cell, BuildWorld.of(get_tree()).registry[cell]])
	cells.sort()
	print("[net] %s world: %d pieces, hash %d" % [role, cells.size(), "|".join(cells).hash()])
	var world := BuildWorld.of(get_tree())
	var built := world.has_piece(Vector3(-1, -1, 1)) and world.has_piece(Vector3(0, -1, 2))
	var broken := not world.has_piece(Vector3(0, -1, -1)) and not world.has_piece(Vector3(1, -1, 0))
	print("[net] %s smoke pieces: built %s, broken %s" % [role, built, broken])
	get_tree().quit()


# The host builds and breaks before the client joins (so the client must get the
# changes from the join snapshot); the client builds and breaks after joining.
func _smoke_build(is_host: bool) -> void:
	await get_tree().create_timer(1.0 if is_host else 2.0).timeout
	var me := get_node_or_null(str(multiplayer.get_unique_id())) as Player
	if me == null:
		print("[net] smoke build: no local player")
		return
	if is_host:
		me.request_floor.rpc_id(1, Vector3(-1, -1, 1))
		me.request_deletion.rpc_id(1, Vector3(0, -1, -1))
	else:
		me.request_floor.rpc_id(1, Vector3(0, -1, 2))
		me.request_deletion.rpc_id(1, Vector3(1, -1, 0))


# Both players spawn on the same spot, so the host's swing always has the
# client's player in its hit area.
func _smoke_hit(is_host: bool) -> void:
	await get_tree().create_timer(4.0 if is_host else 2.0).timeout
	var me := get_node_or_null(str(multiplayer.get_unique_id())) as Player
	if me == null:
		return
	if is_host:
		var target := MeleeHitArea.find_target(me)
		print("[net] host swings at %s" % (target.name if target else "nobody"))
		me.perform_attack_attempt()
		return
	for i in 600:
		await get_tree().physics_frame
		if me.movement.knockback_timer > 0.0:
			print("[net] client was knocked back")
			await get_tree().create_timer(0.5).timeout  # the server's set_health follows the knockback
			print("[net] client health after the hit: %d" % me.health.current)
			return


func _on_join_pressed() -> void:
	var port: int = str($Menu/Port.text).to_int()
	multiplayer_peer.create_client("localhost", port)
	multiplayer.multiplayer_peer = multiplayer_peer
	menu.visible = false


func _on_host_pressed() -> void:
	var port: int = str($Menu/Port.text).to_int()
	multiplayer_peer.create_server(port)
	multiplayer.multiplayer_peer = multiplayer_peer
	multiplayer_peer.peer_connected.connect(func(id: int) -> void: add_player_character(id))
	menu.visible = false
	add_player_character()
	#  Start the debug loop
	#start_debug_knockback_timer()


func start_debug_knockback_timer() -> void:
	while true:
		await get_tree().create_timer(2.0).timeout
		# Loop through all nodes in the 'players' group
		for player: Player in get_tree().get_nodes_in_group("players"):
			# Target the specific peer that owns this player
			var knockback := Vector3(0, 3, 20)  # 10 strength in Z
			player.receive_knockback_rpc.rpc_id(player.get_multiplayer_authority(), knockback)


func add_player_character(id: int = 1) -> void:
	var character: Node = preload("res://player.tscn").instantiate()
	character.name = str(id)
	#var spawn_node = $SpawnPoints/Spawn1
	#if spawn_node.is_inside_tree():
	#character.global_position = spawn_node.global_position
	#else:
	## Fallback if tree isn't ready
	#character.global_position = Vector3(0, 5, 0)
	add_child(character, true)
