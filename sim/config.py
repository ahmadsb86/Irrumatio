"""Game constants the Python side of the simulator needs (sim/native.py,
scenarios.py, roundtrip.py). The compiled sim has its own in sim/cpp/irr.h.

Each value names the script it mirrors. When a value changes in the game,
change it here too, or round trips (sim/roundtrip.py) will start failing.
"""

import math

# project.godot
TICKS_PER_SECOND = 165

# match/match_rules.gd
CAPTURES_TO_WIN = 5

# teleport/teleport_rules.gd
SPAWN_BAN = 5
CAPTURE_TIME = 3.0
CAPTURE_REACH = 1.5
TP_MAX = 24  # irr.h: pieces a match can hold, both players', placed and in stock

# building/seed_layout.gd
LINE_LENGTH = 24
LINE_Y = -1
SPAWN_HEIGHT = 2.0
SPAWN_YAW = (-math.pi / 2, math.pi / 2)  # host (player 0), other (player 1)

# Items in hand, as ReplayClip numbers them.
BAT, BUILD, SMOKE, IMPULSE = 0, 1, 2, 3

# Piece kinds in the simulator's tables.
EMPTY = 0
FLOOR = 1
RAMP = 2
# Ramp directions (index -> grid axis the high end points to), as in
# PlacementRules.AXES.
AXES = ((1, 0), (-1, 0), (0, 1), (0, -1))
