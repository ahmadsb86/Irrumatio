"""The free bot's reward schedule (approved by Haiqa, 2026-12-16): three
phases, each weight fading linearly between them.

    A  shaping      one-point games, 30 s; advance, push back, hits, KOs, tries
    B  scoring      first to 3, 90 s; points and wins, a little combat left
    C  winning      first to 7, 200 s; wins (and a little for points) only

A -> B when the main scores in 40% of its league games for 20 updates in a
row, or after 90 min; then a 60 min fade. B -> C when the main wins 60% of
first-to-3 games against its own snapshot from the start of B, or after 3 h;
then a 90 min fade. Slam damage is gone from the game, so its row is too.
"""

from dataclasses import dataclass

import torch

from .fenv import TERMS

# Per reward term: (A, B, C) weight and its value group.
WEIGHTS = {
    "advance": ((3.0, 0.0, 0.0), 0),
    "push": ((1.5, 0.5, 0.0), 0),
    "built_used": ((0.1, 0.0, 0.0), 0),
    "utility": ((0.1, 0.0, 0.0), 0),
    "smoke_sight": ((0.2, 0.0, 0.0), 0),
    "hit": ((1.0, 0.5, 0.0), 1),
    "stun": ((0.3, 0.1, 0.0), 1),
    "ko": ((3.0, 2.0, 0.0), 1),
    "suicide": ((-2.0, -1.0, 0.0), 1),
    "bat_hit": ((0.5, 0.0, 0.0), 1),
    "point": ((10.0, 10.0, 1.0), 2),
    "win": ((0.0, 20.0, 30.0), 3),
}
GROUPS = ("shaping", "combat", "score", "win")
SCALE = 0.1  # rewards are scaled down for the critics; the policy only sees advantages
GAMES = {"A": (1, 30.0), "B": (3, 90.0), "C": (7, 200.0)}  # target points, seconds before a draw
GAMMA = {"A": 0.99, "B": 0.995, "C": 0.997}
A_CAP, AB_FADE, B_CAP, BC_FADE = 90.0, 60.0, 180.0, 90.0  # minutes
A_GATE, A_GATE_UPDATES, B_GATE, B_GATE_GAMES = 0.4, 20, 0.6, 200


@dataclass
class State:
    phase: str = "A"  # A, AB (fading), B, BC, C
    since: float = 0.0  # minutes at which this phase began
    a_streak: int = 0


class Schedule:
    def __init__(self, device):
        self.s = State()
        self.dev = device
        self.idx = [TERMS.index(name) for name in WEIGHTS]
        w = torch.tensor([v[0] for v in WEIGHTS.values()], device=device)  # (terms, 3)
        self.table = w
        self.group = torch.tensor([v[1] for v in WEIGHTS.values()], device=device)

    def blend(self, minutes: float) -> torch.Tensor:
        """(terms,) weights now."""
        s, t = self.s, self.table
        if s.phase == "A":
            return t[:, 0]
        if s.phase == "AB":
            f = min(1.0, (minutes - s.since) / AB_FADE)
            return t[:, 0] * (1 - f) + t[:, 1] * f
        if s.phase == "B":
            return t[:, 1]
        if s.phase == "BC":
            f = min(1.0, (minutes - s.since) / BC_FADE)
            return t[:, 1] * (1 - f) + t[:, 2] * f
        return t[:, 2]

    def game(self) -> tuple:
        return GAMES["A" if self.s.phase == "A" else ("B" if self.s.phase in ("AB", "B") else "C")]

    def gamma(self) -> float:
        return GAMMA["A" if self.s.phase == "A" else ("B" if self.s.phase in ("AB", "B") else "C")]

    def rewards(self, terms: torch.Tensor, minutes: float) -> torch.Tensor:
        """terms (N, NT) -> (N, groups) scaled rewards."""
        w = self.blend(minutes)
        r = terms[:, self.idx] * w * SCALE
        out = torch.zeros(terms.shape[0], len(GROUPS), device=terms.device)
        return out.index_add_(1, self.group, r)

    def advance(self, minutes: float, score_rate: float | None, b_win: float | None, b_games: int) -> bool:
        """Moves the phase on; True when it changed (the game length may change)."""
        s = self.s
        old = s.phase
        if s.phase == "A":
            s.a_streak = s.a_streak + 1 if score_rate is not None and score_rate >= A_GATE else 0
            if s.a_streak >= A_GATE_UPDATES or minutes - s.since >= A_CAP:
                s.phase, s.since = "AB", minutes
        elif s.phase == "AB" and minutes - s.since >= AB_FADE:
            s.phase, s.since = "B", minutes
        elif s.phase == "B":
            gate = b_win is not None and b_games >= B_GATE_GAMES and b_win >= B_GATE
            if gate or minutes - s.since >= B_CAP:
                s.phase, s.since = "BC", minutes
        elif s.phase == "BC" and minutes - s.since >= BC_FADE:
            s.phase, s.since = "C", minutes
        return s.phase != old
