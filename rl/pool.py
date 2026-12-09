"""Who each training round is played against, and how the learner does against them.

Per env: `opp` is SELF (the latest policy on both sides, both learning), a
scripted bot (bots.IDLE..BREAKER) or a snapshot (SNAP + index). `side` is the
learner's player index (random each round). Snapshots the learner loses to
are drawn more often (prioritised fictitious self-play).
"""

import copy

import torch

from . import bots as B
from .net import Policy

SELF = -1
SNAP = 100
SHARES = (0.50, 0.35, 0.15)  # self, snapshots, scripted bots
MAX_SNAPSHOTS = 50
EMA = 0.02  # how fast win rates follow new results


class Pool:
    def __init__(self, envs: int, device: torch.device, seed: int = 1):
        self.E, self.device = envs, device
        self.g = torch.Generator(device=device).manual_seed(seed)
        self.opp = torch.full((envs,), SELF, dtype=torch.long, device=device)
        self.side = torch.zeros(envs, dtype=torch.long, device=device)
        self.snapshots: list[Policy] = []
        self.snap_ids: list[int] = []  # id of each kept snapshot (its update number)
        # Learner score vs each opponent key (win = 1, draw = 0.5, loss = 0), as a running average.
        self.score: dict[int, float] = {}
        self.rounds: dict[int, int] = {}

    def add_snapshot(self, policy: Policy, update: int) -> None:
        snap = copy.deepcopy(policy).eval()
        for p in snap.parameters():
            p.requires_grad_(False)
        self.snapshots.append(snap)
        self.snap_ids.append(update)
        if len(self.snapshots) > MAX_SNAPSHOTS:
            gone = SNAP + 0
            self.snapshots.pop(0)
            self.snap_ids.pop(0)
            # Envs on a dropped snapshot keep their slot index shifted down; rounds on index 0 move to self.
            self.opp = torch.where(self.opp == gone, SELF, torch.where(self.opp > gone, self.opp - 1, self.opp))
            self.score = {k - 1 if k > SNAP else k: v for k, v in self.score.items() if k != SNAP}

    def _snapshot_weights(self) -> torch.Tensor:
        w = [(1.0 - self.score.get(SNAP + i, 0.5)) ** 2 + 0.05 for i in range(len(self.snapshots))]
        return torch.tensor(w, device=self.device)

    def assign(self, mask: torch.Tensor) -> None:
        n = self.E
        u = torch.rand(n, generator=self.g, device=self.device)
        bot = torch.randint(0, len(B.NAMES), (n,), generator=self.g, device=self.device)
        opp = torch.where(u < SHARES[0] + (SHARES[1] if not self.snapshots else 0.0), SELF, bot)
        if self.snapshots:
            pick = torch.multinomial(self._snapshot_weights(), n, replacement=True, generator=self.g)
            snap = (u >= SHARES[0]) & (u < SHARES[0] + SHARES[1])
            opp = torch.where(snap, SNAP + pick, opp)
        side = torch.randint(0, 2, (n,), generator=self.g, device=self.device)
        self.opp = torch.where(mask, opp, self.opp)
        self.side = torch.where(mask, side, self.side)

    def learner_mask(self) -> torch.Tensor:
        """(E, 2) which player slots the learner controls (both in self-play)."""
        both = (self.opp == SELF)[:, None]
        one = torch.arange(2, device=self.device)[None, :] == self.side[:, None]
        return both | one

    @torch.no_grad()
    def opponent_actions(self, m, obs: torch.Tensor, actions: torch.Tensor) -> torch.Tensor:
        """Writes the non-learner players' actions into `actions` (E, 2, 5)."""
        other = 1 - self.side
        for kind in range(len(B.NAMES)):
            envs = self.opp == kind
            if not bool(envs.any()):
                continue
            for p in (0, 1):
                sel = envs & (other == p)
                if bool(sel.any()):
                    actions[sel, p] = B.act(kind, m, p)[sel]
        for i, snap in enumerate(self.snapshots):
            envs = torch.nonzero(self.opp == SNAP + i).squeeze(1)
            if envs.numel() == 0:
                continue
            p = other[envs]
            a, _, _ = snap.act(obs[envs, p])
            actions[envs, p] = a
        return actions

    def record(self, done: torch.Tensor, winner: torch.Tensor) -> dict:
        """Updates the win rates from finished rounds (not self-play). Returns
        per-opponent (wins, draws, losses) for this step's rounds."""
        out = {}
        if not bool(done.any()):
            return out
        envs = torch.nonzero(done & (self.opp != SELF)).squeeze(1)
        if envs.numel() == 0:
            return out
        opp = self.opp[envs].tolist()
        res = torch.where(winner[envs] == self.side[envs], 1.0, torch.where(winner[envs] < 0, 0.5, 0.0)).tolist()
        for k, r in zip(opp, res):
            self.score[k] = self.score.get(k, 0.5) * (1 - EMA) + r * EMA
            self.rounds[k] = self.rounds.get(k, 0) + 1
            w, d, l = out.get(k, (0, 0, 0))
            out[k] = (w + (r == 1.0), d + (r == 0.5), l + (r == 0.0))
        return out

    def name(self, key: int) -> str:
        if key == SELF:
            return "self"
        if key < SNAP:
            return B.NAMES[key]
        return f"snap{self.snap_ids[key - SNAP]}"
