"""The macro policy: like net.Policy (a flat branch, a grid branch, an arena
branch, two 256-unit layers, plain ReLU so the game can run it), with one
masked choice over macro.COUNT options. Options the mask hides get no probability.

The choice is two-level: first a kind of option (macro.CATEGORIES), then one
option of that kind. Otherwise the 1,125 grid spots would drown out "head for
their spawn" (one option) at the start of training.
"""

import torch
from torch import nn
from torch.distributions import Categorical

from . import macro as M
from . import mobs
from .net import _layer

HIDDEN_MASKED = -1e9


def combine(logits: torch.Tensor, cat_logits: torch.Tensor, mask: torch.Tensor) -> torch.Tensor:
    """Log-probabilities (N, COUNT) of the two-level choice: log p(kind) + log p(option | kind).
    Kinds are contiguous ranges of options (macro.CATEGORIES)."""
    bounds = list(M.CATEGORIES) + [M.COUNT]
    lse, valid, cat_of = [], [], []
    for c in range(len(M.CATEGORIES)):
        lo, hi = bounds[c], bounds[c + 1]
        lse.append(torch.logsumexp(logits[:, lo:hi], 1))
        valid.append(mask[:, lo:hi].any(1))
        cat_of += [c] * (hi - lo)
    lse, valid = torch.stack(lse, 1), torch.stack(valid, 1)
    cat_lp = torch.log_softmax(cat_logits.masked_fill(~valid, HIDDEN_MASKED), 1)
    idx = torch.tensor(cat_of, device=logits.device)
    return cat_lp[:, idx] + logits - lse[:, idx]


class MacroPolicy(nn.Module):
    def __init__(self, hidden: int = 256, branch: int = 128):
        super().__init__()
        self.flat = _layer(mobs.FLAT_SIZE + M.EXTRA, branch)
        self.grid = _layer(mobs.GRID_SIZE + M.CELLS, branch)
        self.arena = _layer(mobs.ARENA_SIZE, branch)
        self.body = nn.Sequential(_layer(3 * branch, hidden), nn.ReLU(), _layer(hidden, hidden), nn.ReLU())
        self.head = _layer(hidden, M.COUNT, 0.01)
        self.head_cat = _layer(hidden, len(M.CATEGORIES), 0.01)
        self.value = _layer(hidden, 1, 1.0)

    def forward(self, x: torch.Tensor):
        flat, grid, arena, mask = mobs.split(x)
        h = torch.cat([torch.relu(self.flat(flat)), torch.relu(self.grid(grid)), torch.relu(self.arena(arena))], 1)
        h = self.body(h)
        logits = self.head(h).masked_fill(~mask, HIDDEN_MASKED)
        return combine(logits, self.head_cat(h), mask), self.value(h).squeeze(-1)

    @torch.no_grad()
    def act(self, x: torch.Tensor, greedy: bool = False):
        """(N, 1) option, (N,) log-probability, (N,) value."""
        logits, value = self(x)
        d = Categorical(logits=logits)
        a = d.probs.argmax(-1) if greedy else d.sample()
        return a[:, None], d.log_prob(a), value

    def evaluate(self, x: torch.Tensor, a: torch.Tensor):
        logits, value = self(x)
        d = Categorical(logits=logits)
        return d.log_prob(a[:, 0]), d.entropy(), value
