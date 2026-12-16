"""The free bot's league: frozen snapshots of the main agent and of its
exploiter, the main's win rate and an Elo against each, and prioritized
fictitious self-play (PFSP) picks: the snapshots the main does worst against
are picked most, so a style it has figured out keeps getting tested.

Elo: every snapshot keeps the Elo the main had when it was taken; finished
league games move the main's Elo against those fixed ratings.
"""

import copy
import random

import torch

MAX_POOL = 40
EMA = 0.05
K_ELO = 8.0


class Member:
    def __init__(self, net, name: str, elo: float):
        self.net, self.name, self.elo = net, name, elo
        self.win = 0.5  # the main's score against it (win 1, draw 0.5)
        self.games = 0


class League:
    def __init__(self, seed: int = 0):
        self.pool: list[Member] = []
        self.main_elo = 1000.0
        self.rng = random.Random(seed)

    def add(self, net, name: str) -> Member:
        frozen = copy.deepcopy(net).eval()
        for p in frozen.parameters():
            p.requires_grad_(False)
        m = Member(frozen, name, self.main_elo)
        self.pool.append(m)
        if len(self.pool) > MAX_POOL:  # drop the oldest that isn't pinned, keeping the very first
            for i, old in enumerate(self.pool[1:], 1):
                if not getattr(old, "pinned", False):
                    del self.pool[i]
                    break
        return m

    def pick(self) -> Member:
        """PFSP: weight (1 - score)^2, so hard opponents come up most."""
        w = [(1.0 - m.win) ** 2 + 0.02 for m in self.pool]
        return self.rng.choices(self.pool, weights=w)[0]

    def record(self, member: Member, score: float) -> None:
        """score: 1 main won, 0.5 draw, 0 main lost."""
        member.win += EMA * (score - member.win)
        member.games += 1
        expect = 1.0 / (1.0 + 10 ** ((member.elo - self.main_elo) / 400.0))
        self.main_elo += K_ELO * (score - expect)

    def state(self) -> dict:
        return {"main_elo": self.main_elo,
                "pool": [{"name": m.name, "elo": m.elo, "win": m.win, "games": m.games,
                          "state": m.net.state_dict()} for m in self.pool]}

    def load(self, state: dict, make_net) -> None:
        self.main_elo = state["main_elo"]
        self.pool = []
        for d in state["pool"]:
            net = make_net()
            net.load_state_dict(d["state"])
            m = self.add(net, d["name"])
            m.elo, m.win, m.games = d["elo"], d["win"], d["games"]


@torch.no_grad()
def frozen_copy(net):
    c = copy.deepcopy(net).eval()
    for p in c.parameters():
        p.requires_grad_(False)
    return c
