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
GO_SPAWN = GOTO + GOTO_N
GO_OPP = GO_SPAWN + 1
ATTACK = GO_OPP + 1
BREAK = ATTACK + 3
BUILD = BREAK + 3
SUICIDE = BUILD + 8
COUNT = SUICIDE + 1
EXTRA = COUNT - GOTO_N  # the options that aren't a grid spot
CATEGORIES = (WAIT, NUDGE, GOTO, GO_SPAWN, GO_OPP, ATTACK, BREAK, BUILD, SUICIDE)
DIRS = ((1, 0), (-1, 0), (0, 1), (0, -1))  # mirrored +x, -x, +z, -z (config.AXES order)
BREAK_SEARCH = 3  # cells ahead the "bridge floor ahead" break looks
OPP_NEAR = 2.5  # m: close enough to attack without a path


def category(option: torch.Tensor) -> torch.Tensor:
    edges = torch.tensor(CATEGORIES[1:], device=option.device)
    return torch.bucketize(option, edges, right=True)
