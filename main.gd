extends Node3D

var multiplayer_peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()

@onready var menu: Control = $Menu


# Dev launch flags (after "--" on the command line), used by tools/run_host_client.ps1:
#   --host / --join      press HOST / JOIN automatically
#   --port=NNNN          port to use instead of the menu's default
#   --smoke-seconds=N    after N seconds print how many players this peer sees, then quit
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
	for arg: String in args:
		if arg.begins_with("--smoke-seconds="):
			_finish_smoke_run(arg.trim_prefix("--smoke-seconds=").to_float())


func _finish_smoke_run(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
	var role := "host" if multiplayer.is_server() else "client"
	print("[net] %s sees %d players" % [role, get_tree().get_nodes_in_group("players").size()])
	get_tree().quit()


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
