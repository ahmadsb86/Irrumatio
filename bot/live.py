"""One bot playing one match at a time, a choice every 1/15 s: the real game's (Game) or the sim's (bot.show)."""

import ctypes
from pathlib import Path

import numpy as np
import torch

from . import net as N
from .env import BotEnv, ptr

BRAIN = Path(__file__).parent / "brains" / "win1.pt"
LATEST = Path(__file__).parents[1] / "runs" / "bot" / "latest.pt"  # a training run puts its brain of now here
OBS = ("vec", "near", "far", "mask")
MINTS = ((9, -5), (31, 5), (16, 6), (24, -6), (20, 0))  # as sim/cpp/world.cpp lists them
AXES = ((1, 0), (-1, 0), (0, 1), (0, -1))
NEITHER = -1
KEYS = 11  # ticks a choice lasts


def load(path: Path | None = None) -> N.Actor:
    """The brain at `path`, else the newest there is."""
    path = path or (LATEST if LATEST.exists() else BRAIN)
    d = torch.load(path, map_location="cpu", weights_only=False)
    print(f"the brain of {d['run']} after {d['hour']:.1f} hours" if "run" in d else f"the brain {path.stem}", flush=True)
    a = N.Actor(d["size"]).eval()
    a.load_state_dict({k: v.float() for k, v in d["actor"].items()})
    return a


class Mind:
    """The bot's memory in a match and how it came to its last choice."""

    def __init__(self, actor: N.Actor):
        self.actor = actor
        self.forget()

    def forget(self) -> None:
        self.h = torch.zeros(1, 1, N.MEMORY)

    @torch.no_grad()
    def choose(self, obs: dict) -> tuple[np.ndarray, dict]:
        """obs: one player's view. Returns the choice and all that led to it, for show."""
        o = {k: torch.from_numpy(np.array(obs[k]))[None] for k in OBS}
        a = self.actor
        y, self.h = a.step(o["vec"], o["near"], o["far"], self.h)
        act, chance = [], []

        def pick(logits):
            act.append(N.pick(logits))
            chance.append(logits.softmax(-1)[0].numpy())

        for logits in a.body_logits(y, o["mask"]):
            pick(logits)
        pick(a.aim_logits(y, act[3])[0])
        pick(a.aim_logits(y, act[3], act[4]))
        guess = [g.softmax(-1)[0].numpy() for g in a.guess(y).float().split([32, 24, 7], -1)]
        return np.array([int(x) for x in act], np.int32), {"chance": chance, "guess": guess, "memory": self.h[0, 0].numpy().copy()}


class Game:
    """The real game's state (bot_player/bot_senses.gd sends it) as the sim holds it, so the bot sees
    through the very code it was trained with."""

    def __init__(self):
        self.env = BotEnv(1, threads=1, slots=1024, bank=0)
        self.a = self.env.match.arrays()
        self.prev = 0
        lib, P, D, I = self.env.lib, ctypes.c_void_p, ctypes.c_double, ctypes.c_int
        lib.bot_look.argtypes, lib.bot_look.restype = [P, D, I, P, P, P, P, P], None
        lib.bot_press.argtypes, lib.bot_press.restype = [P, I, P, I, P, P, P], None

    def look(self, s: dict, first: bool) -> None:
        """Takes in one state. first: a new match."""
        self.p = p = int(s["p"])
        for who, body in ((p, s["me"]), (1 - p, s["you"])):
            self._body(who, body)
        self._match(s["match"])
        self._teleports(s)
        if s.get("pieces") is not None:
            self._pieces(s["pieces"])
        a = self.a
        a["cloud_on"][0] = 0
        for i, (x, y, z, age) in enumerate(s["clouds"][:16]):
            a["cloud_on"][0, i], a["cloud_base"][0, i], a["cloud_age"][0, i] = 1, (x, y, z), age
        if first:
            self.prev = 0
        e = self.env
        e.lib.bot_look(e.h, float(s["seconds"]), int(first), *(ptr(e.obs[k]) for k in (*OBS, "aux")))

    def _body(self, w: int, b: dict) -> None:
        a = self.a
        for name in ("pos", "vel"):
            a[name][0, w] = b[name]
        for name in ("yaw", "pitch", "item", "has_bat", "stun_left", "stun_heavy", "points", "respawn_left", "on_floor", "health", "can_attack",
                     "cooldown", "kb_timer", "owns_bat", "credits", "bricks", "slide_left", "slide_cd", "slide_on", "impulse_left", "smoke_left",
                     "charge_time", "charge_item", "bhop_count", "time_on_ground", "mom_on", "wall_on", "wall_spent", "protect", "pending",
                     "buy"):
            if name in b:
                a[name][0, w] = b[name]
        a["cap_on"][0, w], a["cap_time"][0, w] = b["cap"][0], b["cap"][1]
        for name, flying in (("bat", b["bat"]), (0, b["smoke"]), (1, b["impulse"])):
            fly, at, vel = (("bat_fly", (0, w)), ("bat_pos", (0, w)), ("bat_vel", (0, w))) if name == "bat" else (
                ("gren_fly", (0, w, name)), ("gren_pos", (0, w, name)), ("gren_vel", (0, w, name)))
            a[fly[0]][fly[1]] = bool(flying)
            if flying:
                a[at[0]][at[1]], a[vel[0]][vel[1]] = flying[:3], flying[3:]

    def _match(self, m: dict) -> None:
        a = self.a
        a["match_time"][0] = m["time"]
        a["flag_state"][0], a["flag_left"][0] = m["flag_state"], m["flag_left"]
        a["flag_carrier"][0] = m["flag_carrier"]
        a["flag_pos"][0] = np.array(m["flag_pos"]).reshape(-1)
        a["mint_owner"][0] = NEITHER
        for x, z, team in m["mints"]:
            a["mint_owner"][0, MINTS.index((int(x), int(z)))] = team

    def _teleports(self, s: dict) -> None:
        a, p = self.a, self.p
        a["tp_state"][0] = 0
        stock, owned = [0] * 3, [0] * 3
        rows = [(2, kind, who, (x, y, z)) for x, y, z, kind, who in s["teleports"]]
        rows += [(1, kind, p + 1, (0, 0, 0)) for kind in s["stock"]]
        for i, (state, kind, who, cell) in enumerate(rows[:24]):
            a["tp_state"][0, i], a["tp_kind"][0, i], a["tp_owner"][0, i] = state, kind, who
            a["tp_id"][0, i] = a["tp_seq"][0, i] = i + 1
            a["tp_cell"][0, i * 3 : i * 3 + 3] = cell
            if who == p + 1:
                stock[int(kind)] += state == 1
                owned[int(kind)] += 1
        a["tp_seen_stock"][0, p], a["tp_seen_owned"][0, p] = stock, owned

    def _pieces(self, rows: list) -> None:
        a = self.a
        n = min(len(rows), a["w_kind"].shape[1])
        a["w_kind"][0] = 0
        for i, (x, y, z, kind, rdir, owner, damaged) in enumerate(rows[:n]):
            a["w_cell"][0, i] = x, y, z
            a["w_kind"][0, i], a["w_rdir"][0, i], a["w_owner"][0, i], a["w_damaged"][0, i] = kind, rdir, owner, damaged
            a["w_seq"][0, i] = i + 1
        self.env.match.world.reindex()

    def seen(self, w: int | None = None) -> dict:
        w = self.p if w is None else w
        return {k: self.env.obs[k][0, w] for k in OBS}

    def keys(self, act: np.ndarray) -> list:
        """The choice as [bits, yaw, pitch] for each of the next ticks (ReplayClip's action)."""
        bits, dy, dp = np.zeros(KEYS, np.int64), np.zeros(KEYS), np.zeros(KEYS)
        self.env.lib.bot_press(self.env.h, self.p, ptr(act), self.prev, ptr(bits), ptr(dy), ptr(dp))
        self.prev = int(act[3])
        return [[int(b), float(y), float(x)] for b, y, x in zip(bits, dy, dp)]


def links(rows: list) -> list:
    """TeleportRules.links: pairs of (x, y, z, kind, who) of one team where one reaches the other."""

    def reaches(a, b):
        x, z = abs(a[0] - b[0]), abs(a[2] - b[2])
        if x == 0 and z == 0:
            return False
        return (x == z, x == 0 or z == 0, max(x, z) <= 1)[int(a[3])]

    return [[i, j] for i in range(len(rows)) for j in range(i + 1, len(rows))
            if rows[i][4] == rows[j][4] and (reaches(rows[i], rows[j]) or reaches(rows[j], rows[i]))]


def board(a: dict, e: int = 0) -> list:
    """Every piece of a match: x, y, z, kind (1 floor, 2 ramp), ramp direction, owner, damaged."""
    on = np.nonzero(a["w_kind"][e])[0]
    on = on[np.argsort(a["w_seq"][e][on], kind="stable")]
    return np.column_stack([a["w_cell"][e][on], a["w_kind"][e][on], a["w_rdir"][e][on], a["w_owner"][e][on], a["w_damaged"][e][on]]).tolist()


def teleports(a: dict, e: int = 0) -> list:
    return [[*a["tp_cell"][e, i * 3 : i * 3 + 3].tolist(), int(a["tp_kind"][e, i]), int(a["tp_owner"][e, i])]
            for i in np.nonzero(a["tp_state"][e] == 2)[0]]
