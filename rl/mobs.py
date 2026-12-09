"""What a macro player sees: obs.py's groups (itself, the opponent, the clock,
the bridge, the piece grid) with the last option's kind in place of the old
last action, then the option mask (macro.COUNT values, 1 = allowed). The
grid-spot part of the mask doubles as a "can walk there" grid channel.

Layout: [FLAT_SIZE | GRID_SIZE | COUNT].
"""

import torch

from . import macro as M
from . import obs as O

LAST_SIZE = len(M.CATEGORIES)
FLAT_SIZE = O.SELF_SIZE + O.OPP_SIZE + O.CLOCK_SIZE + O.BRIDGE_SIZE + LAST_SIZE
GRID_SIZE = O.GRID_SIZE
SIZE = FLAT_SIZE + GRID_SIZE + M.COUNT


def observe(m, round_frac: torch.Tensor, last_option: torch.Tensor, info: dict) -> torch.Tensor:
    rows = []
    mask = info["mask"].float()
    for p in (0, 1):
        last = torch.nn.functional.one_hot(M.category(last_option[:, p]), LAST_SIZE).float()
        rows.append(
            torch.cat(
                [O._self(m, p), O._opponent(m, p), round_frac[:, None], O._bridge(m, p), last, O._grid(m, p), mask[:, p]],
                1,
            )
        )
    return torch.stack(rows, 1)


def split(x: torch.Tensor):
    """(flat + the non-grid-spot mask, grid + the grid-spot mask channel, mask bool)."""
    flat = x[:, :FLAT_SIZE]
    grid = x[:, FLAT_SIZE : FLAT_SIZE + GRID_SIZE]
    mask = x[:, FLAT_SIZE + GRID_SIZE :]
    spots = mask[:, M.GOTO : M.GOTO + M.GOTO_N : M.SPOTS]  # one per cell: can walk there
    extra = torch.cat([mask[:, : M.GOTO], mask[:, M.GOTO + M.GOTO_N :]], 1)
    return torch.cat([flat, extra], 1), torch.cat([grid, spots], 1), mask > 0.5
