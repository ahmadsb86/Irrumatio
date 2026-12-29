extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var v := (load("res://PlayerVisuals.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(v)
	_tree(v, 0)
	var sk := v.find_child("Skeleton3D", true, false) as Skeleton3D
	for i: int in sk.get_bone_count():
		var g := sk.get_bone_global_rest(i)
		print(i, " ", sk.get_bone_name(i), " p=", sk.get_bone_parent(i), " at ", g.origin.snapped(Vector3.ONE * 0.001), " x ", g.basis.x.snapped(Vector3.ONE * 0.01), " y ", g.basis.y.snapped(Vector3.ONE * 0.01), " z ", g.basis.z.snapped(Vector3.ONE * 0.01))
	var ap := v.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for n: String in ["Melee_Unarmed_Idle", "Running_A", "Running_B", "Running_Strafe_Left", "Walking_Backwards", "Jump_Idle", "Jump_Start", "Jump_Land", "Melee_1H_Attack_Slice_Diagonal"]:
		var a := ap.get_animation("Player/" + n)
		print(n, " len ", a.length, " tracks ", a.get_track_count(), " first ", a.track_get_path(0), " ", a.track_get_type(0))
	var a := ap.get_animation("Player/Running_A")
	for t: int in a.get_track_count():
		print(a.track_get_path(t), " type ", a.track_get_type(t), " keys ", a.track_get_key_count(t))
	quit()
func _tree(n: Node, d: int) -> void:
	print("  ".repeat(d), n.name, " ", n.get_class(), " ", (n as Node3D).transform if n is Node3D else "")
	for c: Node in n.get_children():
		_tree(c, d + 1)
