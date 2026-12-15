"""Records a few sim matches, frame by frame, for the top-down viewer.

A Recorder watches some environments of a Match while training runs: every
`every` ticks it stores both players, their memory of each other (what the
bot sees, sim/sight.py), smoke clouds, grenades in the air and, when they
change, the pieces. A round ends when the env's round ends; finished rounds
are written to runs/<run>/replays/*.json, which python -m rl.viz opens.
Recording starts mid-round (training rounds are slow in wall time); flush()
writes the rounds still going when training stops.
"""

import json
from pathlib import Path

import torch

from sim import config as C
from sim import items

KIND = {C.FLOOR: 1, C.RAMP: 2}


def _r(v, n: int = 3):
    return [round(float(x), n) for x in v]


def pieces_of(m, e: int) -> list:
    w = m.world
    kind = w.kind[e].tolist()
    cell, rdir, dmg, owner = w.cell[e].tolist(), w.rdir[e].tolist(), w.damaged[e].tolist(), w.owner[e].tolist()
    out = [[*cell[j], KIND[k], rdir[j], int(dmg[j]), owner[j]] for j, k in enumerate(kind) if k != C.EMPTY]
    out.sort()
    return out


def frame_of(m, e: int, t: float, memory=None, options=None, bot=None) -> dict:
    """One viewer frame of env e (pieces included)."""
    players = []
    for p in (0, 1):
        d = {
            "pos": _r(m.pos[e, p]), "yaw": round(float(m.yaw[e, p]), 3), "hp": round(float(m.health[e, p]), 1),
            "pending": bool(m.pending[e, p]), "item": int(m.item[e, p]),
            "stun": round(float(m.stun_left[e, p]), 3), "heavy": bool(m.stun_heavy[e, p]),
            "smoke": int(m.smoke_left[e, p]), "impulse": int(m.impulse_left[e, p]),
        }
        if memory is not None:
            d["seen"] = bool(memory.seen[e, p])
            d["mem"] = {"pos": _r(memory.pos[e, p]), "age": round(float(memory.age[e, p]), 2)}
        players.append(d)
    clouds = [[*m.cloud_base[e, k].tolist(), round(float(m.cloud_age[e, k]), 2)] for k in range(items.CLOUDS) if bool(m.cloud_on[e, k])]
    gren = []
    for p in (0, 1):
        for g in (items.SMOKE_G, items.IMPULSE_G):
            if bool(m.gren_fly[e, p, g]):
                gren.append([*_r(m.gren_pos[e, p, g]), g])
    f = {"t": round(t, 3), "players": players, "clouds": clouds, "grenades": gren, "pieces": pieces_of(m, e),
         "score": [int(m.points[e, 0]), int(m.points[e, 1])]}
    if options is not None:
        f["options"] = options
    if bot is not None:
        f["bot"] = bot
    return f


class Recorder:
    def __init__(self, out_dir: Path, envs: list, every: int = 3, max_matches: int = 6, label: str = ""):
        self.dir, self.envs, self.every, self.max = Path(out_dir), list(envs), every, max_matches
        self.label = label
        self.dir.mkdir(parents=True, exist_ok=True)
        self.frames = {e: [] for e in self.envs}
        self.last_pieces = {e: None for e in self.envs}
        self.ticks = {e: 0 for e in self.envs}
        self.titles = {e: "" for e in self.envs}
        self.saved = 0
        self.options = {e: None for e in self.envs}
        self.armed = {e: True for e in self.envs}
        self.joined = {e: True for e in self.envs}  # this env's round began before recording did

    @property
    def done(self) -> bool:
        return self.saved >= self.max

    def set_title(self, e: int, title: str) -> None:
        self.titles[e] = title

    def set_options(self, e: int, names: list) -> None:
        self.options[e] = names

    def tick(self, m, memory=None) -> None:
        """Call after every physics tick."""
        if self.done:
            return
        for e in self.envs:
            if not self.armed[e]:
                continue
            n = self.ticks[e]
            self.ticks[e] = n + 1
            if n % self.every:
                continue
            f = frame_of(m, e, n * C.DT, memory, self.options[e])
            if f["pieces"] == self.last_pieces[e]:
                f["pieces"] = None
            else:
                self.last_pieces[e] = f["pieces"]
            self.frames[e].append(f)

    def end_rounds(self, done: torch.Tensor, winner: torch.Tensor | None = None) -> None:
        """Call when rounds end (done (E,) bool): saves the watched ones that ended."""
        if self.done:
            return
        for e in self.envs:
            if not bool(done[e]):
                continue
            if self.frames[e]:
                w = int(winner[e]) if winner is not None else -1
                self._save(e, "a draw" if w < 0 else f"P{w + 1} scored")
            self.frames[e], self.last_pieces[e], self.ticks[e] = [], None, 0
            self.joined[e] = False

    def flush(self) -> None:
        """Training stops: save the rounds still being played."""
        for e in self.envs:
            if self.frames[e] and not self.done:
                self._save(e, "training stopped")
            self.frames[e] = []

    def _save(self, e: int, result: str) -> None:
        if self.done:
            return
        start = "from mid-round, " if self.joined[e] else ""
        length = self.frames[e][-1]["t"] - self.frames[e][0]["t"]
        title = f"{self.label} round {self.saved + 1}: {self.titles[e]} ({start}{result}, {length:.1f} s)".strip()
        data = {"title": title, "dt": self.every * C.DT, "frames": self.frames[e]}
        (self.dir / f"match_{self.saved:02d}.json").write_text(json.dumps(data, separators=(",", ":")))
        self.saved += 1
