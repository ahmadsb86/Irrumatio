"""The macro option list: where each kind of option starts in the one masked
choice (see macro.py for what each does). Shared by macro.py and macro_goals.py.
"""

import torch

from . import obs as O

DECISION_TICKS = 18  # about 0.11 s; a multiple of spaces.REPEAT so old-style players fit in
WAIT = 0
NUDGE = 1
GOTO = NUDGE + 18
CELLS = O.GRID_X * O.GRID_Y * O.GRID_Z
SPOTS = 5  # per cell: the centre, then SPOT_OFF toward mirrored +x, -x, +z, -z
SPOT_OFF = 0.3
GOTO_N = CELLS * SPOTS
PUSH = GOTO + GOTO_N  # toward their spawn, breaking walls and bridging gaps on the way
CHASE = PUSH + 1  # at the opponent: attack them, or head their way like PUSH
RETREAT = CHASE + 1  # back toward my own spawn, like PUSH
AROUND = RETREAT + 1  # like PUSH, but along a side lane (z = +-1), building it past whoever holds the bridge
ATTACK = AROUND + 1
BREAK = ATTACK + 3
BUILD = BREAK + 3
SUICIDE = BUILD + 8
COUNT = SUICIDE + 1
EXTRA = COUNT - GOTO_N  # the options that aren't a grid spot
ADVANCE = (PUSH, CHASE, RETREAT, AROUND)
CATEGORIES = (WAIT, NUDGE, GOTO, PUSH, CHASE, RETREAT, AROUND, ATTACK, BREAK, BUILD, SUICIDE)
CAT_WAIT, CAT_NUDGE, CAT_GOTO, CAT_PUSH, CAT_CHASE, CAT_RETREAT, CAT_AROUND, CAT_ATTACK, CAT_BREAK, CAT_BUILD, CAT_SUICIDE = range(11)
DIRS = ((1, 0), (-1, 0), (0, 1), (0, -1))  # mirrored +x, -x, +z, -z (config.AXES order)
BREAK_SEARCH = 3  # cells ahead the "piece in the way ahead" break looks
OPP_NEAR = 2.5  # m: close enough to attack without a path


def category(option: torch.Tensor) -> torch.Tensor:
    edges = torch.tensor(CATEGORIES[1:], device=option.device)
    return torch.bucketize(option, edges, right=True)
