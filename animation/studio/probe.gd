extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var p := (load("res://player.tscn") as PackedScene).instantiate() as Player
	p.name = "1"
	root.add_child(p)
	p.held_items.set_has_bat(true)
	for i in 60:
		await process_frame
	var sk := p.get_node("HUD/SubViewportContainer/SubViewport/HandCam/Rig_Medium/Skeleton3D") as Skeleton3D
	var cam := sk.get_viewport().get_camera_3d()
	print("cam fov ", cam.fov, " near ", cam.near, " keep ", cam.keep_aspect)
	for b: String in ["chest", "upperarm.r", "lowerarm.r", "wrist.r", "hand.r", "handslot.r"]:
		var t := cam.global_transform.affine_inverse() * sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b))
		print(b, " pos ", t.origin, " x ", t.basis.x.normalized(), " y ", t.basis.y.normalized(), " z ", t.basis.z.normalized(), " s ", t.basis.x.length())
	for item: String in ["Bat", "BuildTool"]:
		var m := load("res://models/%s.obj" % {"Bat": "bat", "BuildTool": "build_tool"}[item]) as Mesh
		print(item, m.get_aabb())
	print((load("res://models/player_arm.res") as Mesh).get_aabb())
	quit()
