"""The free bot's network: dense layers only (the game runs it in GDScript,
where the big first layers are sums over the few filled grid cells), one
masked categorical per head and one value per reward group.

Heads that don't matter for a choice are left out of its log-probability and
entropy: dx / dz / dy only count when move = go to, build only when act = build.
"""

import torch
from torch import nn

from .fenv import ACT_BUILD, HEADS, MOVE_GOTO

MASKED = -1e9
LOCAL_SCALE = 1.0
ARENA_HEIGHT_SCALE = 1.0 / 128.0


def _layer(n_in: int, n_out: int, gain: float = 2 ** 0.5) -> nn.Linear:
    lin = nn.Linear(n_in, n_out)
    nn.init.orthogonal_(lin.weight, gain)
    nn.init.zeros_(lin.bias)
    return lin


class FreePolicy(nn.Module):
    def __init__(self, sizes: dict, groups: int = 4, hidden: int = 512):
        super().__init__()
        self.head_n = list(sizes["heads"])
        self.acells = sizes["arena"] // 6
        self.flat = _layer(sizes["flat"], 128)
        self.local = _layer(sizes["local"], 256)
        self.arena = _layer(sizes["arena"], 128)
        self.body = nn.Sequential(_layer(512, hidden), nn.ReLU(), _layer(hidden, 256), nn.ReLU())
        self.heads = _layer(256, sum(self.head_n), 0.01)
        self.value = _layer(256, groups, 1.0)
        scale = torch.ones(sizes["arena"])
        scale[: 2 * self.acells] = ARENA_HEIGHT_SCALE  # the two height channels (0..255)
        self.register_buffer("arena_scale", scale)

    def forward(self, obs: dict):
        """Masked logits (N, sum heads) and values (N, groups)."""
        local = obs["local"].float() * LOCAL_SCALE
        arena = obs["arena"].float() * self.arena_scale
        h = torch.cat([torch.relu(self.flat(obs["flat"])), torch.relu(self.local(local)),
                       torch.relu(self.arena(arena))], 1)
        h = self.body(h)
        logits = self.heads(h).masked_fill(~obs["mask"], MASKED)
        return logits, self.value(h)

    def _split(self, logits: torch.Tensor):
        return torch.split(logits, self.head_n, 1)

    @staticmethod
    def relevant(actions: torch.Tensor) -> torch.Tensor:
        """(N, heads) float: which heads a choice used."""
        rel = torch.ones_like(actions, dtype=torch.float32)
        goto = (actions[:, 0] == MOVE_GOTO).float()
        rel[:, 1] = goto
        rel[:, 2] = goto
        rel[:, 3] = goto
        rel[:, 7] = (actions[:, 6] == ACT_BUILD).float()
        return rel

    def dist(self, logits: torch.Tensor):
        """Per-head log-softmax list."""
        return [torch.log_softmax(x, 1) for x in self._split(logits)]

    @torch.no_grad()
    def act(self, obs: dict, greedy: bool = False):
        """(N, heads) actions, (N,) log-probability, (N, groups) values."""
        logits, value = self(obs)
        lps = self.dist(logits)
        acts = []
        for lp in lps:
            a = lp.argmax(1) if greedy else torch.multinomial(lp.exp(), 1)[:, 0]
            acts.append(a)
        actions = torch.stack(acts, 1)
        return actions, self._logp(lps, actions), value

    def _logp(self, lps, actions):
        per = torch.stack([lp.gather(1, actions[:, i:i + 1])[:, 0] for i, lp in enumerate(lps)], 1)
        return (per * self.relevant(actions)).sum(1)

    def evaluate(self, obs: dict, actions: torch.Tensor):
        """log-probability (N,), per-head entropy (N, heads) and values (N, groups)."""
        logits, value = self(obs)
        lps = self.dist(logits)
        ent = torch.stack([-(lp.exp() * lp.clamp(min=-30)).sum(1) for lp in lps], 1)
        return self._logp(lps, actions), ent, value


assert len(HEADS) == 8
