"""Game constants the simulator copies from the GDScript sources.

Each value names the script it mirrors. When a value changes in the game,
change it here too, or round trips (sim/roundtrip.py) will start failing.
"""

import math

# project.godot
TICKS_PER_SECOND = 165
DT = 1.0 / TICKS_PER_SECOND

# player.tscn: CharacterBody3D + CylinderShape3D
RADIUS = 0.2
HALF_HEIGHT = 0.3
# The collision shape's offset from the body origin, in the body's own frame
# (it turns with the body's yaw).
SHAPE_OFFSET = (0.0, -0.0760095, -0.04222749)
CAMERA_OFFSET = (0.0, 0.112952545, -0.13091096)
FLOOR_MAX_ANGLE = 0.87266463  # 50 degrees
FLOOR_ANGLE_THRESHOLD = 0.01  # Godot's CharacterBody3D
FLOOR_SNAP_LENGTH = 0.1  # Godot default
SAFE_MARGIN = 0.001  # Godot default
MAX_SLIDES = 6  # Godot 4.7 default
WALL_MIN_SLIDE_ANGLE = 0.2617994  # 15 degrees, Godot default
CAMERA_START_FOV = 100.0

# Godot's GodotSpace3D::test_body_motion
TEST_MOTION_MIN_CONTACT_DEPTH_FACTOR = 0.05
RECOVER_ATTEMPTS = 4
RECOVER_FACTOR = 0.4
CAST_STEPS = 8
CMP_EPSILON = 0.00001

# player/player_movement.gd (bunny-hop, slide and drift are left out)
GRAVITY = 15.0
SPEED = 2.8
JUMP_VELOCITY = 4.0
RESPAWN_Y = -10.0
AIR_WEIGHT = 25.0
GROUND_WEIGHT = 100.0
KNOCKBACK_TIME = 0.35
KNOCKBACK_CONTROL = 0.05
FOV_NORMAL = 90.0
FOV_MAX = 150.0
FOV_LERP_SPEED = 8.0
SLIDE_SPEED = 10.0  # only used by the FOV curve

# player/player_input.gd
PITCH_LIMIT = math.radians(89.9)
ATTACK_COOLDOWN = 0.5

# player/melee_hit_area.gd
HIT_BOX_SIZE = (0.44, 0.28)  # fraction of screen height (width, height)
HIT_RAY_GRID = (11, 7)
HIT_RANGE = 1.5
KNOCKBACK_STRENGTH = 7.0
KNOCKBACK_LIFT = 0.5
SERVER_MAX_HIT_ANGLE = math.radians(75.0)
SERVER_POINT_BLANK = 0.5
BREAK_RANGE = 1.8

# player/player_health.gd
MAX_HEALTH = 100.0
RESPAWN_DELAY = 3.0
HIT_DAMAGE = 20.0
KNOCKBACK_MAX_MULTIPLIER = 2.0

# player/slam_rule.gd (the game copies combat.slams exactly)
SLAM_DAMAGE = 20.0

# player.gd
FALL_SLACK = 2.0
FALL_REPORT_INTERVAL = 0.25
RESPAWN_SYNC_GRACE = 0.5

# player_build_net.gd
SERVER_REACH = 4.5
BUILD_REACH_SLACK = 2.0

# player/player_score.gd
STAND_MIN = 0.2
STAND_MAX = 0.7
MAX_VERTICAL_SPEED = 0.5

# building/
BUILD_REACH = 1.5
GROUND_TIME_TO_BUILD = 0.15
BUILD_POOL = 90  # BuildWorld.BUILD_POOL: build points in the game
PLAYER_SHARE = BUILD_POOL // 2  # BuildWorld.player_share(), each player's start
LAYERS_PER_COST = 2  # BuildWorld.LAYERS_PER_COST
SNAP_DISTANCE = 0.6
NEAR_T = 0.5
TIE = 0.02
SIGHT_INSET = 0.05
PLACE_EPS = 0.001
FLOOR_THICKNESS = 0.1

# building/seed_layout.gd
LINE_LENGTH = 24
LINE_Y = -1
SPAWN_HEIGHT = 2.0
SPAWN_YAW = (-math.pi / 2, math.pi / 2)  # host (player 0), other (player 1)

# Piece kinds in the simulator's tables.
EMPTY = 0
FLOOR = 1
RAMP = 2
# Ramp directions (index -> grid axis the high end points to), as in
# PlacementRules.AXES.
AXES = ((1, 0), (-1, 0), (0, 1), (0, -1))

# Building only looks at pieces near the camera: candidates within
# BUILD_REACH + 2 (building.find_placement), their neighbours and the view
# ray, all inside NEAR_RADIUS. The k nearest are used; Match.near_overflow
# counts the (rare) builds where more pieces than that were in range.
NEAR_K = 32
NEAR_RADIUS = 6.0

# Physics looks at the NEAR_PHYSICS pieces nearest each body. Any piece the
# body can touch in one tick has its centre within NEAR_PHYSICS_REACH m of the
# body; Match.near_overflow also counts ticks with more pieces than that.
NEAR_PHYSICS = 8
NEAR_PHYSICS_REACH = 1.6
