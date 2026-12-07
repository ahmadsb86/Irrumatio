extends CharacterBody3D

# Movement Constants
const GRAVITY = 15
const SPEED = 2.8
const SLIDE_SPEED = 10.0
const JUMP_VELOCITY = 4
const SERVER_REACH = 4.5

# Building Tracker
var building_registry = {} # Stores Vector3: String (type)


var can_attack = true

# Held items (local only)
const ITEM_BAT = "bat"
const ITEM_BUILD = "build"
var equipped: String = ITEM_BAT
var last_build: String = "floor" # piece the build tool previews and builds
var build_preview: BuildPreview
var bat_item: Node3D
var build_tool_item: Node3D
var bat_item_scene = preload("res://Items/BatItem.tscn")
var build_tool_item_scene = preload("res://Items/BuildToolItem.tscn")
var fps_label: Label
var speed_label: Label
var bhop_label: Label
var fps_frame_counter = 0
var frame_times: Array = []
const FRAME_BUFFER_SIZE = 1000

# Settings
var sens = 0.1
var particle_scene = preload("res://HitParticles.tscn")
var floor_scene = preload("res://floor.tscn")
var ramp_scene = preload("res://Ramp.tscn")

# Sliding State
var is_sliding = false
var slide_timer = 0.0
var slide_max_time = 0.5
var slide_vector = Vector3.ZERO

# Bunny-hop State
const BHOP_BOOST_PER_HOP = 0.08        # extra speed per consecutive hop (normal)
const BHOP_DRIFT_BOOST_PER_HOP = 0.25  # extra speed per consecutive hop (drifting)
const BHOP_MAX_HOPS = 10               # cap so speed can't grow forever
const BHOP_GROUND_WINDOW = 0.12        # max time on ground to still count as a quick hop
var bhop_count = 0
var time_on_ground = 0.0
var prev_h_speed = 0.0

# Drift State
const DRIFT_TURN_RATE = 4.0   # how fast drift_dir tracks the camera direction (rad/s equivalent)
const FOV_NORMAL = 90.0
const FOV_MAX    = 150.0
const FOV_LERP_SPEED = 8.0
var is_drifting = false
var drift_dir = Vector3.ZERO  # the actual direction used for movement while drifting
var drift_zoom_t = 0.0        # time accumulated in drift, drives the zoom curve

# Networking Variables (Synced via MultiplayerSynchronizer)
@export var sync_position: Vector3
@export var sync_velocity: Vector3
@export var sync_rotation: float

@onready var camera = $Camera3D
@onready var bodyMesh = $Dummy
@onready var synchronizer = $MultiplayerSynchronizer
@onready var build_ray = $Camera3D/BuildRayCast
@onready var hud = $HUD
@onready var ground_cast = $GroundCast



# Add these for animation control
@onready var anim_tree = $Dummy/AnimationTree
# Use the full path through the BlendTree to the StateMachine
@onready var playback = $Dummy/AnimationTree.get("parameters/StateMachine/playback")
@onready var hand_cam_anim_tree = $Dummy/AnimationTree
@onready var hand_cam_playback = $HUD/SubViewportContainer/SubViewport/HandCam/AnimationTree.get("parameters/StateMachine/playback")

# Variable to sync animation state across network
@export var playback_path : String


func _ready():
	add_to_group("players")
	build_ray.add_exception(self) # Ignore own body
	
	# Set authority based on node name (assigned in Main.gd)
	synchronizer.set_multiplayer_authority(str(name).to_int())
	camera.current = synchronizer.is_multiplayer_authority()
	if synchronizer.is_multiplayer_authority():
		build_preview = BuildPreview.new()
		add_child(build_preview)
		_setup_held_items()

	
	#building_registry[Vector3(1,-1,0)] = "floor" # Registry Update	
	#building_registry[Vector3(-1,-1,0)] = "floor" # Registry Update	
	#building_registry[Vector3(0,-1,-1)] = "floor" # Registry Update	
	#building_registry[Vector3(0,-1,1)] = "floor" # Registry Update	
	#building_registry[Vector3(0,-1,0)] = "floor" # Registry Update	
	#
	
	building_registry[Vector3(1, -1, 0)] = "floor"
	building_registry[Vector3(0, -1, 0)] = "floor"
	building_registry[Vector3(-1, -1, 0)] = "floor"
	building_registry[Vector3(0, -1, 1)] = "floor"
	building_registry[Vector3(0, -1, -1)] = "floor"
	building_registry[Vector3(2, 0, 0)] = "ramp:1,0,0"
	building_registry[Vector3(-1, -1, -1)] = "floor"
	building_registry[Vector3(-1, -1, -2)] = "floor"
	building_registry[Vector3(-2, -1, -1)] = "floor"
	building_registry[Vector3(-2, -1, -2)] = "floor"
	building_registry[Vector3(-3, -1, -2)] = "floor"
	building_registry[Vector3(-2, -1, -3)] = "floor"
	building_registry[Vector3(-3, -1, -3)] = "floor"
	building_registry[Vector3(-4, -1, -3)] = "floor"
	building_registry[Vector3(-3, -1, -4)] = "floor"
	building_registry[Vector3(-4, -1, -4)] = "floor"
	building_registry[Vector3(-5, -1, -4)] = "floor"
	building_registry[Vector3(-4, -1, -5)] = "floor"
	building_registry[Vector3(-5, -1, -5)] = "floor"
	building_registry[Vector3(-5, -1, -6)] = "floor"
	building_registry[Vector3(-6, -1, -5)] = "floor"
	building_registry[Vector3(-6, -1, -6)] = "floor"
	building_registry[Vector3(-6, -1, -7)] = "floor"
	building_registry[Vector3(-7, -1, -6)] = "floor"
	building_registry[Vector3(-7, -1, -7)] = "floor"
	building_registry[Vector3(-7, -1, -8)] = "floor"
	building_registry[Vector3(-8, -1, -7)] = "floor"
	building_registry[Vector3(-8, -1, -8)] = "floor"
	building_registry[Vector3(-1, 0, -3)] = "ramp:0,0,-1"
	building_registry[Vector3(-1, 0, -4)] = "floor"
	building_registry[Vector3(-2, 1, -4)] = "ramp:-1,0,0"
	building_registry[Vector3(-1, 1, -5)] = "ramp:0,0,-1"
	building_registry[Vector3(-1, 1, -6)] = "floor"
	building_registry[Vector3(-2, 1, -6)] = "floor"
	building_registry[Vector3(-1, 1, -7)] = "floor"
	building_registry[Vector3(-1, 1, -8)] = "floor"
	building_registry[Vector3(-1, 1, -9)] = "floor"
	building_registry[Vector3(-2, 1, -10)] = "floor"
	building_registry[Vector3(-3, 1, -11)] = "floor"
	building_registry[Vector3(-4, 1, -12)] = "floor"
	building_registry[Vector3(-5, 1, -12)] = "floor"
	building_registry[Vector3(-6, 1, -12)] = "floor"
	building_registry[Vector3(-3, 1, -6)] = "floor"
	building_registry[Vector3(-6, 0, -8)] = "ramp:1,0,0"
	building_registry[Vector3(-5, 0, -8)] = "floor"
	building_registry[Vector3(-5, 0, -7)] = "floor"
	building_registry[Vector3(-4, 1, -8)] = "ramp:1,0,0"
	building_registry[Vector3(-3, 1, -8)] = "floor"
	building_registry[Vector3(-4, 1, -9)] = "ramp:0,0,-1"
	building_registry[Vector3(-5, 1, -9)] = "ramp:0,0,-1"
	building_registry[Vector3(-3, -1, -5)] = "floor"
	building_registry[Vector3(-3, 0, -4)] = "ramp:0,0,-1"
	building_registry[Vector3(-3, 0, -5)] = "floor"
	building_registry[Vector3(-4, 0, -5)] = "floor"
	building_registry[Vector3(-3, 0, -6)] = "floor"
	building_registry[Vector3(-5, 0, -3)] = "ramp:-1,0,0"
	building_registry[Vector3(-6, 0, -3)] = "floor"
	building_registry[Vector3(-6, 0, -4)] = "floor"
	building_registry[Vector3(-7, 0, -4)] = "floor"
	building_registry[Vector3(-7, 0, -5)] = "ramp:0,0,1"
	building_registry[Vector3(-7, 1, -3)] = "ramp:0,0,1"
	building_registry[Vector3(-5, -1, -7)] = "floor"
	building_registry[Vector3(-4, -1, -7)] = "floor"
	building_registry[Vector3(-4, -1, -6)] = "floor"
	building_registry[Vector3(-3, -1, -7)] = "floor"
	building_registry[Vector3(-3, -1, -6)] = "floor"
	building_registry[Vector3(-2, -1, -5)] = "floor"
	building_registry[Vector3(-2, -1, -6)] = "floor"
	building_registry[Vector3(-2, -1, -4)] = "floor"
	building_registry[Vector3(-5, 0, -5)] = "ramp:0,0,-1"
	building_registry[Vector3(-6, 1, -6)] = "floor"
	building_registry[Vector3(-6, 1, -5)] = "ramp:0,0,-1"
	building_registry[Vector3(-5, 1, -5)] = "ramp:-1,0,0"
	building_registry[Vector3(-2, 0, -7)] = "ramp:1,0,0"
	building_registry[Vector3(-2, 0, -6)] = "ramp:1,0,0"
	building_registry[Vector3(-1, 0, -6)] = "floor"
	building_registry[Vector3(-1, 0, -7)] = "floor"
	building_registry[Vector3(0, 0, -7)] = "floor"
	building_registry[Vector3(0, 0, -6)] = "floor"
	building_registry[Vector3(0, 0, -5)] = "floor"
	building_registry[Vector3(0, 0, -4)] = "floor"
	building_registry[Vector3(-2, 0, -5)] = "ramp:-1,0,0"
	building_registry[Vector3(-9, -1, -8)] = "floor"
	building_registry[Vector3(-8, -1, -9)] = "floor"
	building_registry[Vector3(-9, -1, -9)] = "floor"
	building_registry[Vector3(-9, -1, -10)] = "floor"
	building_registry[Vector3(-10, -1, -9)] = "floor"
	building_registry[Vector3(-10, -1, -10)] = "floor"
	building_registry[Vector3(-5, 1, -6)] = "ramp:0,0,1"
	building_registry[Vector3(-4, 1, -10)] = "floor"
	building_registry[Vector3(-3, 1, -10)] = "floor"
	building_registry[Vector3(-3, 0, -7)] = "floor"



	if synchronizer.is_multiplayer_authority():
		for pos in building_registry:
			var data = building_registry[pos].split(":")
			var type = data[0]
			
			if type == "floor":
				spawn_floor.rpc(pos)
			elif type == "ramp":
				# Convert the "1,0,0" string back into a Vector3
				var dir_parts = data[1].split(",")
				var dir_vec = Vector3(float(dir_parts[0]), float(dir_parts[1]), float(dir_parts[2]))
				spawn_ramp.rpc(pos, dir_vec)


	if synchronizer.is_multiplayer_authority():
		bodyMesh.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		hud.show()
		fps_label = Label.new()
		fps_label.position = Vector2(10, 10)
		fps_label.add_theme_font_size_override("font_size", 16)
		fps_label.add_theme_color_override("font_color", Color.WHITE)
		fps_label.add_theme_color_override("font_shadow_color", Color.BLACK)
		fps_label.add_theme_constant_override("shadow_offset_x", 1)
		fps_label.add_theme_constant_override("shadow_offset_y", 1)
		hud.add_child(fps_label)

		speed_label = Label.new()
		speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		speed_label.anchor_left = 0.5
		speed_label.anchor_right = 0.5
		speed_label.anchor_top = 0.5
		speed_label.anchor_bottom = 0.5
		speed_label.offset_left = -100
		speed_label.offset_right = 100
		speed_label.offset_top = 22
		speed_label.offset_bottom = 52
		speed_label.add_theme_font_size_override("font_size", 16)
		speed_label.add_theme_color_override("font_color", Color.GREEN)
		speed_label.add_theme_color_override("font_shadow_color", Color.BLACK)
		speed_label.add_theme_constant_override("shadow_offset_x", 1)
		speed_label.add_theme_constant_override("shadow_offset_y", 1)
		hud.add_child(speed_label)
		bhop_label = Label.new()
		bhop_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bhop_label.anchor_left = 0.5
		bhop_label.anchor_right = 0.5
		bhop_label.anchor_top = 0.5
		bhop_label.anchor_bottom = 0.5
		bhop_label.offset_left = -100
		bhop_label.offset_right = 100
		bhop_label.offset_top = 46
		bhop_label.offset_bottom = 76
		bhop_label.add_theme_font_size_override("font_size", 14)
		bhop_label.add_theme_color_override("font_color", Color.CYAN)
		bhop_label.add_theme_color_override("font_shadow_color", Color.BLACK)
		bhop_label.add_theme_constant_override("shadow_offset_x", 1)
		bhop_label.add_theme_constant_override("shadow_offset_y", 1)
		hud.add_child(bhop_label)
	else:
		hud.hide()

func _process(delta: float) -> void:
	if not fps_label:
		return
	frame_times.append(delta)
	fps_frame_counter += 1
	if fps_frame_counter < 30:
		return
	fps_frame_counter = 0
	if frame_times.size() > FRAME_BUFFER_SIZE:
		frame_times = frame_times.slice(frame_times.size() - FRAME_BUFFER_SIZE)
	var sorted = frame_times.duplicate()
	sorted.sort()
	sorted.reverse()
	var count_1pct = max(1, int(sorted.size() * 0.01))
	var sum_1pct = 0.0
	for i in range(count_1pct):
		sum_1pct += sorted[i]
	var count_001pct = max(1, int(sorted.size() * 0.0001))
	var sum_001pct = 0.0
	for i in range(count_001pct):
		sum_001pct += sorted[i]
	fps_label.text = "FPS: %d\n1%% Low: %d\n0.01%% Low: %d" % [
		roundi(1.0 / delta),
		roundi(count_1pct / sum_1pct),
		roundi(count_001pct / sum_001pct)
	]

	if speed_label:
		var h_speed = Vector2(velocity.x, velocity.z).length()
		var speed_color: Color
		if h_speed < 3.5:
			speed_color = Color.GREEN
		elif h_speed < 7.0:
			speed_color = Color.YELLOW
		else:
			speed_color = Color.RED
		speed_label.add_theme_color_override("font_color", speed_color)
		speed_label.text = "%.1f m/s" % h_speed
	if bhop_label:
		bhop_label.text = "bhop x%d" % bhop_count if bhop_count > 0 else ""

func _physics_process(delta: float) -> void:
	if synchronizer.is_multiplayer_authority():
		_handle_authority_physics(delta)
		_update_animations()
		_update_build_preview()
	else:
		_handle_remote_interpolation(delta)
		_sync_remote_animations()

func _handle_authority_physics(delta: float):
	# 1. Get Input
	var direction = Vector3.ZERO
	if Input.is_key_pressed(KEY_W): direction -= global_transform.basis.z
	elif Input.is_key_pressed(KEY_S): direction += global_transform.basis.z
	if Input.is_key_pressed(KEY_A): direction -= global_transform.basis.x
	elif Input.is_key_pressed(KEY_D): direction += global_transform.basis.x
	var move_dir = direction.normalized()

	# 1b. Bunny-hop tracking
	# Chain is only valid while moving forward (W, not S). Any break resets it.
	var holding_movt_key = (Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_S)or Input.is_key_pressed(KEY_A)or Input.is_key_pressed(KEY_D)) or Input.is_key_pressed(KEY_SHIFT)
	var h_speed = Vector2(velocity.x, velocity.z).length()
	if not holding_movt_key or (is_on_floor() == true and not Input.is_key_pressed(KEY_SPACE)) or (bhop_count > 0 and h_speed < prev_h_speed - 0.001):
		bhop_count = 0
	if is_on_floor():
		time_on_ground += delta
	else:
		time_on_ground = 0.0
	
	

	# 1c. Drift detection (Shift held; stays active while Shift is held even if no keys pressed)
	var drifting_this_frame = Input.is_key_pressed(KEY_SHIFT) and (move_dir != Vector3.ZERO or (is_drifting and drift_dir != Vector3.ZERO))
	# On drift exit: kill the bhop chain so drift speed doesn't carry into a normal bhop.
	if is_drifting and not drifting_this_frame:
		bhop_count = 0
	is_drifting = drifting_this_frame

	# Maintain drift_dir: while drifting, update toward held direction if any;
	# if no keys pressed, hold the last direction. Outside drift, sync to move_dir.
	var effective_move_dir: Vector3
	if is_drifting:
		if move_dir != Vector3.ZERO:
			if drift_dir == Vector3.ZERO:
				drift_dir = move_dir
			else:
				drift_dir = drift_dir.lerp(move_dir, DRIFT_TURN_RATE * delta).normalized()
		effective_move_dir = drift_dir
	else:
		drift_dir = move_dir
		effective_move_dir = move_dir

	# 2. Handle Sliding Logic
	if Input.is_key_pressed(KEY_CTRL) and is_on_floor() and not is_sliding and move_dir != Vector3.ZERO:
		is_sliding = true
		slide_timer = slide_max_time
		slide_vector = move_dir
		velocity.x = slide_vector.x * SLIDE_SPEED
		velocity.z = slide_vector.z * SLIDE_SPEED

	var boost_per_hop = BHOP_DRIFT_BOOST_PER_HOP if is_drifting else BHOP_BOOST_PER_HOP
	var current_speed = SPEED + bhop_count * boost_per_hop
	var target_vel_x = effective_move_dir.x * current_speed
	var target_vel_z = effective_move_dir.z * current_speed
	var weight = 10.0 * delta if is_drifting else 25.0 * delta

	if is_sliding:
		slide_timer -= delta
		target_vel_x = slide_vector.x * SLIDE_SPEED
		target_vel_z = slide_vector.z * SLIDE_SPEED
		weight = 8.0 * delta
		if slide_timer <= 0 or not is_on_floor():
			is_sliding = false
	elif is_on_floor():
		weight = 10.0 * delta if is_drifting else 100.0 * delta

	# 3. Apply Velocity
	velocity.x = lerp(velocity.x, target_vel_x, weight)
	velocity.z = lerp(velocity.z, target_vel_z, weight)
	
	if Input.is_action_pressed("ui_accept") and is_on_floor():
		# Count this as a bhop only if jumping right after landing while moving forward.
		if holding_movt_key and time_on_ground <= BHOP_GROUND_WINDOW:
			bhop_count = min(bhop_count + 1, BHOP_MAX_HOPS)
		else:
			bhop_count = 0
		velocity.y = JUMP_VELOCITY
		time_on_ground = 0.0
		is_sliding = false
	
	if not is_on_floor():
		velocity.y -= GRAVITY * delta

	prev_h_speed = Vector2(velocity.x, velocity.z).length()
	move_and_slide()
	

	if global_position.y < -10.0:
		global_position = Vector3(0, 1, 0)
		velocity = Vector3.ZERO
		is_sliding = false

	# 4. Visual feedback (FOV driven by horizontal speed + streak lines)
	var speed_t = clampf((h_speed - SPEED) / (SLIDE_SPEED - SPEED), 0.0, 1.0)
	var target_fov = lerp(FOV_NORMAL, FOV_MAX, speed_t)
	camera.fov = lerp(camera.fov, target_fov, FOV_LERP_SPEED * delta)
	var streak = hud.get_node_or_null("SpeedLines")
	if streak:
		if is_drifting:
			drift_zoom_t += delta
			# Asymptotic curve: starts at 2.0 (200%), approaches 3.5 (350%), eases forever.
			# k=0.25 means it reaches ~85% of the remaining range after ~8 s.
			var drift_scale = 1.0 + 1.5 * (1.0 - exp(-0.25 * drift_zoom_t))
			streak.pivot_offset = streak.size / 2.0
			streak.scale = Vector2(drift_scale, drift_scale)
			streak.visible = true
		else:
			drift_zoom_t = 0.0
			streak.visible = false

	# 5. Update Sync Vars for others
	sync_position = global_position
	sync_velocity = velocity
	sync_rotation = rotation.y

func _update_animations():
	# 1. Determine the movement state
	var local_dir = velocity.rotated(Vector3.UP, -rotation.y)
	
	if not is_on_floor():
		if velocity.y > 0:
			playback.travel("jump_start")
		else:
			playback.travel("jump_idle")
	elif is_sliding:
		playback.travel("slice") # Matching your 'slice' node in screenshot
	elif velocity.length() > 0.1:
		# Directional movement logic based on local velocity
		if abs(local_dir.x) > abs(local_dir.z):
			playback.travel("right" if local_dir.x > 0 else "left")
		else:
			playback.travel("back" if local_dir.z > 0 else "forward")
	else:
		playback.travel("idle")
	
	# 2. Update the sync variable for other clients
	playback_path = playback.get_current_node()


func _sync_remote_animations():
	# Non-owners use the synced path to play animations locally
	if playback.get_current_node() != playback_path:
		playback.travel(playback_path)
		
		
func _handle_remote_interpolation(delta: float):
	# Dead Reckoning: Keep moving in last known velocity
	global_position += sync_velocity * delta
	# Interpolate to actual server position
	global_position = global_position.lerp(sync_position, 15.0 * delta)
	rotation.y = lerp_angle(rotation.y, sync_rotation, 15.0 * delta)

func _input(event):
	if not synchronizer.is_multiplayer_authority(): return

	if event is InputEventKey and event.is_pressed() and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE else Input.MOUSE_MODE_VISIBLE
	
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-deg_to_rad(event.relative.x) * sens)
		var change = -deg_to_rad(event.relative.y) * sens
		camera.rotation.x = clamp(camera.rotation.x + change, deg_to_rad(-89.9), deg_to_rad(89.9))

	if event is InputEventKey and event.is_pressed() and event.keycode == KEY_P:
		print_building_registry()

	# Item switching: 1 = bat, 2 = build tool, mouse wheel toggles.
	if event is InputEventKey and event.is_pressed() and not event.echo:
		if event.keycode == KEY_1:
			equip(ITEM_BAT)
		elif event.keycode == KEY_2:
			equip(ITEM_BUILD)
	if event is InputEventMouseButton and event.pressed and \
			(event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		equip(ITEM_BUILD if equipped == ITEM_BAT else ITEM_BAT)

	# Floor / ramp buttons: switch to the build tool and build right away.
	if event.is_action_pressed("floor"):
		_build_now("floor")
	elif event.is_action_pressed("ramp"):
		_build_now("ramp")
	elif event.is_action_pressed("attack"):
		if equipped == ITEM_BUILD:
			_build_now(last_build) # primary click with the build tool builds the selected piece
		elif can_attack:
			hand_cam_playback.travel("slice")
			can_attack = false # "Lock" the attack
			perform_attack_attempt()
			# Wait for 0.5 seconds then "Unlock"
			await get_tree().create_timer(0.5).timeout
			can_attack = true

# --- Items ----------------------------------------------------------------------

func equip(item: String) -> void:
	equipped = item
	if bat_item:
		bat_item.visible = item == ITEM_BAT
	if build_tool_item:
		build_tool_item.visible = item == ITEM_BUILD
	if item != ITEM_BUILD and build_preview:
		build_preview.hide_all()

# Puts the bat and build tool in the first-person hand (the HUD arm rig).
func _setup_held_items() -> void:
	var skeleton: Skeleton3D = $HUD/SubViewportContainer/SubViewport/HandCam/Rig_Medium/Skeleton3D
	var slot := BoneAttachment3D.new()
	slot.name = "HandSlot"
	slot.bone_name = "handslot.r"
	skeleton.add_child(slot)
	bat_item = bat_item_scene.instantiate()
	build_tool_item = build_tool_item_scene.instantiate()
	slot.add_child(bat_item)
	slot.add_child(build_tool_item)
	equip(equipped)

# --- Building -----------------------------------------------------------------
# Crosshair grid building. The world is a grid of 1 x 1 x 1 cells; cell (x, j, z)
# spans x-0.5..x+0.5, z-0.5..z+0.5 and heights j..j+1.
#   floor in cell (x, j, z)  -> registry key (x, j, z)      (its top surface is at height j)
#   ramp in cell  (x, j, z)  -> registry key (x, j + 1, z)  (rises from j to j + 1)
# The cell under the crosshair is picked first. If a piece already fills it, the
# target steps ahead one cell in the look direction (following a ramp's slope up
# or down), so aiming at something you built places the next piece beyond it.
# A target is only buildable when it is within BUILD_REACH of where you stand and
# matches the original connection rules (_connections_from).

const BUILD_RANGE = 2.6        # how far the aim ray looks for pieces
const BUILD_REACH = 1.9        # max horizontal distance from you to the new piece's cell centre
const BUILD_AIR_DIST = 1.3     # aim distance used when the ray hits nothing
const FEET_OFFSET = 0.375      # player origin to feet (GroundCast offset)
const MAX_STEP_AHEAD = 3

func _update_build_preview() -> void:
	if not build_preview:
		return
	if equipped != ITEM_BUILD:
		build_preview.hide_all()
		return
	var p := compute_placement(last_build)
	if p.is_empty():
		build_preview.hide_all()
		return
	var yaw: float = ramp_yaw(p.dir) if last_build == "ramp" else 0.0
	build_preview.show_piece(last_build, p.pos, yaw, p.valid)

func _build_now(kind: String) -> void:
	last_build = kind
	if equipped != ITEM_BUILD:
		equip(ITEM_BUILD)
	var p := compute_placement(kind)
	if p.is_empty() or not p.valid:
		return
	if kind == "floor":
		request_floor.rpc_id(1, p.pos)
	else:
		request_ramp.rpc_id(1, p.pos, p.dir)

## Returns { pos: Vector3 (registry key), dir: Vector3 (ramp high-end direction),
## valid: bool }, or {} when there is nothing sensible to show.
func compute_placement(kind: String) -> Dictionary:
	var eye: Vector3 = camera.global_position
	var fwd: Vector3 = -camera.global_transform.basis.z
	var look := _snap_axis(fwd)
	if look == Vector3.ZERO:
		look = _snap_axis(-global_transform.basis.z)
	var feet_level := floori(global_position.y - FEET_OFFSET + 0.05)

	# Aim point: where the crosshair meets a piece, else a point in front of you.
	var aim: Vector3
	var hit_piece := false
	var query := PhysicsRayQueryParameters3D.create(eye, eye + fwd * BUILD_RANGE, 8, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var side_hit := false
	if hit:
		# Nudge into the surface so a hit exactly on a cell boundary picks the
		# piece that was hit, not its neighbour.
		aim = hit.position - hit.normal * 0.05
		side_hit = abs(hit.normal.y) < 0.5
		hit_piece = true
	else:
		aim = eye + fwd * BUILD_AIR_DIST

	# Hitting the thin edge of a floor slab counts as that floor's level.
	var level := roundi(aim.y) if side_hit else floori(aim.y + 0.1)
	var cell := Vector3i(roundi(aim.x), level, roundi(aim.z))
	var dir := look
	if not hit_piece:
		# Looking out into empty space: build at your level or above.
		cell.y = max(cell.y, feet_level)

	# Step ahead past cells that are already built.
	var steps := 0
	while _cell_blocked(kind, cell) and steps < MAX_STEP_AHEAD:
		var ramp_dir = _ramp_dir_in_cell(cell)
		cell += Vector3i(look)
		if ramp_dir != null:
			# Follow the existing ramp: up its slope, or down when walking off its low end.
			var along: float = Vector3(ramp_dir).dot(look)
			if along > 0.5:
				cell.y += 1
				if kind == "ramp":
					dir = ramp_dir
			elif along < -0.5:
				cell.y -= 1
				if kind == "ramp":
					dir = ramp_dir
		steps += 1

	var pos := Vector3(cell.x, cell.y + (1 if kind == "ramp" else 0), cell.z)
	var reach := Vector2(pos.x - global_position.x, pos.z - global_position.z).length()
	var valid := not _cell_blocked(kind, cell) and reach <= BUILD_REACH
	if valid:
		var allowed := _allowed_dirs(kind, pos)
		if allowed.is_empty():
			valid = false
		elif kind == "ramp" and not allowed.has(dir):
			# Same spot is allowed, but facing another way: pick the allowed
			# direction closest to where you're looking.
			var best: Vector3 = allowed[0]
			for d in allowed:
				if d.dot(look) > best.dot(look):
					best = d
			dir = best
	return {"pos": pos, "dir": dir, "valid": valid}

# Is something already in this cell for the given piece type?
func _cell_blocked(kind: String, cell: Vector3i) -> bool:
	var floor_key := Vector3(cell.x, cell.y, cell.z)
	var ramp_key := Vector3(cell.x, cell.y + 1, cell.z)
	if kind == "floor":
		# A floor can't share a cell with a ramp, or a key with anything.
		return is_buildable_at_location(floor_key) or _is_ramp_at(ramp_key)
	return is_buildable_at_location(ramp_key)

# Pointing direction of a ramp occupying this cell, or null.
func _ramp_dir_in_cell(cell: Vector3i):
	var key := Vector3(cell.x, cell.y + 1, cell.z)
	for existing in building_registry.keys():
		if existing.distance_to(key) < 0.1:
			var t: String = building_registry[existing]
			if t.begins_with("ramp:"):
				var parts := t.substr(5).split(",")
				return Vector3(int(parts[0]), int(parts[1]), int(parts[2]))
	return null

func _is_ramp_at(key: Vector3) -> bool:
	for existing in building_registry.keys():
		if existing.distance_to(key) < 0.1:
			return String(building_registry[existing]).begins_with("ramp:")
	return false

const GRID_AXES = [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]

# Every placement the original build code (attempt_floor / attempt_ramp, before
# the crosshair rework) could produce off one existing piece. Each entry is
# [kind, pos, dir]; dir is Vector3.ZERO for floors.
func _connections_from(src: Vector3, src_type: String) -> Array:
	var out := []
	if src_type == "floor":
		for d in GRID_AXES:
			# Floor aimed at / stood on: next floor along the grid.
			out.append(["floor", src + d, Vector3.ZERO])
			# Ramp aimed at a floor: sits over that floor, high end away from the aimed edge.
			out.append(["ramp", src + Vector3(0, 1, 0), -d])
			# Ramp while standing on a floor: next cell over, rising the way you look.
			out.append(["ramp", src + Vector3(0, 1, 0) + d, d])
	else:
		var parts := src_type.substr(5).split(",")
		var p := Vector3(int(parts[0]), int(parts[1]), int(parts[2]))
		# Floor off a ramp: past its top, or below its bottom.
		out.append(["floor", src + p, Vector3.ZERO])
		out.append(["floor", src - p + Vector3(0, -1, 0), Vector3.ZERO])
		# Ramp off a ramp: continue up, or continue down.
		out.append(["ramp", src + p + Vector3(0, 1, 0), p])
		out.append(["ramp", src - p + Vector3(0, -1, 0), p])
	return out

# Directions the given piece may have at pos under the original rules
# (floors return [Vector3.ZERO] when allowed). Empty = not allowed here.
func _allowed_dirs(kind: String, pos: Vector3) -> Array:
	var dirs := []
	for src in building_registry.keys():
		if src.distance_to(pos) > 2.5:
			continue
		for c in _connections_from(src, building_registry[src]):
			if c[0] == kind and c[1].distance_to(pos) < 0.1 and not dirs.has(c[2]):
				dirs.append(c[2])
	return dirs

# Snap a horizontal direction to the nearest grid axis.
func _snap_axis(v: Vector3) -> Vector3:
	v.y = 0
	if v.length() < 0.001:
		return Vector3.ZERO
	if abs(v.x) > abs(v.z):
		v.z = 0
	else:
		v.x = 0
	return v.normalized()

# rotation.y a ramp gets for a pointing direction (inverse of Ramp.get_pointing()).
func ramp_yaw(dir: Vector3) -> float:
	if dir.x > 0:
		return deg_to_rad(180)
	if dir.z > 0:
		return deg_to_rad(90)
	if dir.z < 0:
		return deg_to_rad(270)
	return 0.0

func is_buildable_at_location(target_pos: Vector3) -> bool:
	# Check registry for any building at the snapped coordinate
	for existing_pos in building_registry.keys():
		if existing_pos.distance_to(target_pos) < 0.1:
			return true
	return false

func perform_attack_attempt():
	if build_ray.is_colliding():
		
		var target = build_ray.get_collider()
		if target.is_in_group("buildable"):
			request_deletion.rpc_id(1, target.get_path())
			return
		if target is CharacterBody3D and target.has_method("receive_knockback_rpc"):
			var knockback_strength = 20
			var dir = (target.global_position - global_position).normalized()
			var knockback_vector = (dir + Vector3(0, 0.5, 0)).normalized() * knockback_strength
			handle_hit.rpc_id(1, target.get_path(), knockback_vector)

@rpc("any_peer", "call_local")
func handle_hit(target_path, knockback_vector):
	if not multiplayer.is_server(): return
	var target_node = get_node(target_path)
	if target_node and global_position.distance_to(target_node.global_position) <= SERVER_REACH:
		target_node.receive_knockback_rpc.rpc_id(target_node.get_multiplayer_authority(), knockback_vector)
		play_hit_effects.rpc(target_node.global_position)

@rpc("authority", "call_local", "reliable")
func receive_knockback_rpc(strength_vector: Vector3):
	velocity += strength_vector

@rpc("authority", "call_local", "unreliable")
func play_hit_effects(pos: Vector3):
	var p = particle_scene.instantiate()
	get_tree().root.add_child(p)
	p.global_position = pos

@rpc("any_peer", "call_local")
func request_floor(pos: Vector3):
	if not multiplayer.is_server(): return
	var dist = global_position.distance_to(pos)
	if dist <= SERVER_REACH + 2.0:
		spawn_floor.rpc(pos)
			
			
@rpc("any_peer", "call_local")
func request_ramp(pos: Vector3, dir:Vector3):
	if not multiplayer.is_server(): return
	var dist = global_position.distance_to(pos)
	if dist <= SERVER_REACH + 2.0:
		spawn_ramp.rpc(pos, dir)

@rpc("authority", "call_local", "reliable")
func spawn_floor(pos: Vector3):
	var f = floor_scene.instantiate()
	get_tree().root.add_child(f)
	f.global_position = pos
	f.add_to_group("buildable")
	building_registry[pos] = "floor" # Registry Update

@rpc("authority", "call_local", "reliable")
func spawn_ramp(pos: Vector3, dir: Vector3):
	var f = ramp_scene.instantiate()
	get_tree().root.add_child(f)
	f.global_position = pos
	if dir.x > 0:
		f.rotation.y = deg_to_rad(180)
	if dir.x < 0:
		f.rotation.y = deg_to_rad(0)
	if dir.z > 0:
		f.rotation.y = deg_to_rad(90)
	if dir.z < 0:
		f.rotation.y = deg_to_rad(270)
	
	f.add_to_group("buildable")
	building_registry[pos] = "ramp:%d,%d,%d" % [dir.x, dir.y, dir.z]

@rpc("any_peer", "call_local")
func request_deletion(target_path: NodePath):
	if not multiplayer.is_server(): return
	var target_node = get_node_or_null(target_path)
	if target_node and global_position.distance_to(target_node.global_position) <= SERVER_REACH + 2.0:
		delete_node.rpc(target_path)

@rpc("authority", "call_local", "reliable")
func delete_node(target_path: NodePath):
	var target_node = get_node_or_null(target_path)
	if target_node:
		# Remove from registry before deletion
		building_registry.erase(target_node.global_position)
		play_hit_effects(target_node.global_position)
		target_node.queue_free()

func print_building_registry():
	print("\n--- COPY START ---")
	for pos in building_registry:
		var type = building_registry[pos]
		# Formats the Vector3 and String into copy-pasteable code
		print("building_registry[Vector3(%d, %d, %d)] = \"%s\"" % [pos.x, pos.y, pos.z, type])
	print("--- COPY END ---\n")
