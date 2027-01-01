"""The turn-based bot as an adviser in the real game's sim: it sees the match as a board of its own
game (sim/cpp/bot/bot_turns.cpp), says who is likely to capture next and what it would do, and
its move is turned into the keys that do it here. bot/turns is an unchanged copy of its files."""

import ctypes
from pathlib import Path

import numpy as np
import torch

from .env import BotEnv, ptr
from .turns import game as G
from .turns import net as TN

BRAIN = Path(__file__).parent / "turns" / "three.pt"


class Teacher:
    def __init__(self, env: BotEnv, looks: int = 0, brain: Path = BRAIN):
        self.e, self.looks = env, looks
        lib = env.lib
        P = ctypes.c_void_p
        lib.turns_boards.argtypes, lib.turns_boards.restype = [P, P, P], None
        lib.turns_keys.argtypes, lib.turns_keys.restype = [P, P, P, P, P], None
        assert lib.turns_size() == G.SIZE, (lib.turns_size(), G.SIZE)
        self.net = TN.fast(TN.load(brain)[0])
        self.boards = np.zeros((env.E, 2, G.SIZE), np.uint8)
        self.ok = np.zeros((env.E, 2), np.uint8)
        self.search = {}

    def see(self) -> torch.Tensor:
        self.e.lib.turns_boards(self.e.match.h, ptr(self.boards), ptr(self.ok))
        return torch.from_numpy(self.boards).to(G.dev).view(-1, G.SIZE)

    @torch.no_grad()
    def ask(self, s: torch.Tensor):
        """Logits of its moves, impossible ones out, and how likely the one to move captures next (-1..1)."""
        lo, v = [], []
        for c in s.split(8192):
            c = c.contiguous()
            x, y = self.net(G.encode(c))
            lo.append(x.float().masked_fill(~G.legal(c), -1e9)), v.append(y.float())
        return torch.cat(lo), torch.cat(v)

    @torch.no_grad()
    def moves(self, s: torch.Tensor, cold: float = 0.3) -> torch.Tensor:
        """What it would do: by the net alone, or after looking `looks` moves ahead."""
        if not self.looks:
            lo = self.ask(s)[0] / cold
            return torch.multinomial(torch.softmax(lo, 1), 1)[:, 0].int()
        out = []
        for c in s.split(4096):
            if len(c) not in self.search:
                self.search[len(c)] = G.Search(len(c), self.looks)
            out.append(self.search[len(c)](self.net, c.contiguous(), noise=0.0)[1])
        return torch.cat(out)

    def keys(self, act: torch.Tensor) -> tuple[np.ndarray, np.ndarray]:
        """The choices that carry its moves out in the real game, (E, 2, 6), and where there are any."""
        a = act.view(self.e.E, 2).int().cpu().numpy().copy()
        out, ok = np.zeros((self.e.E, 2, self.e.size["HEADS"]), np.int32), self.ok.copy()
        self.e.lib.turns_keys(self.e.match.h, ptr(self.boards), ptr(a), ptr(out), ptr(ok))
        return out, ok

    @staticmethod
    def edge(v: torch.Tensor) -> torch.Tensor:
        """Both players' values, each as if to move, to one number for player 1: how far ahead it is."""
        v = v.view(-1, 2)
        return (v[:, 0] - v[:, 1]) / 2
