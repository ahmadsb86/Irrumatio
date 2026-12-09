"""The policy and value network (one network for both players).

The piece grid and the other observations each go through their own
128-unit layer; most grid cells are empty, so the game can add up only the
weights of filled cells. Two 256-unit layers follow, then five action heads
and a value head. Plain ReLU layers, so the game can run it in GDScript.
"""

import torch
from torch import nn
from torch.distributions import Categorical

from . import obs as O
from . import spaces as S


def _layer(i: int, o: int, gain: float = 2**0.5) -> nn.Linear:
    lin = nn.Linear(i, o)
    nn.init.orthogonal_(lin.weight, gain)
    nn.init.zeros_(lin.bias)
    return lin


class Policy(nn.Module):
    def __init__(self, hidden: int = 256, branch: int = 128):
        super().__init__()
        self.flat = _layer(O.FLAT_SIZE, branch)
        self.grid = _layer(O.GRID_SIZE, branch)
        self.body = nn.Sequential(_layer(2 * branch, hidden), nn.ReLU(), _layer(hidden, hidden), nn.ReLU())
        self.heads = nn.ModuleList(_layer(hidden, n, 0.01) for n in S.HEADS)
        self.value = _layer(hidden, 1, 1.0)

    def features(self, x: torch.Tensor) -> torch.Tensor:
        flat, grid = x[:, : O.FLAT_SIZE], x[:, O.FLAT_SIZE :]
        h = torch.cat([torch.relu(self.flat(flat)), torch.relu(self.grid(grid))], 1)
        return self.body(h)

    def forward(self, x: torch.Tensor):
        h = self.features(x)
        return [head(h) for head in self.heads], self.value(h).squeeze(-1)

    @torch.no_grad()
    def act(self, x: torch.Tensor, greedy: bool = False):
        """Sampled actions (N, 5), their log-probability (N,) and the value (N,)."""
        logits, value = self(x)
        dists = [Categorical(logits=lg) for lg in logits]
        a = torch.stack([d.probs.argmax(-1) if greedy else d.sample() for d in dists], -1)
        logp = sum(d.log_prob(a[:, i]) for i, d in enumerate(dists))
        return a, logp, value

    def evaluate(self, x: torch.Tensor, a: torch.Tensor):
        """Log-probability, entropy and value of given actions (for the PPO loss)."""
        logits, value = self(x)
        dists = [Categorical(logits=lg) for lg in logits]
        logp = sum(d.log_prob(a[:, i]) for i, d in enumerate(dists))
        entropy = sum(d.entropy() for d in dists)
        return logp, entropy, value
