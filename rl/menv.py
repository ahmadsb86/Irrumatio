"""Training rounds with macro options (macro.py): one decision every
macro.DECISION_TICKS ticks, carried out by pilot.Pilot.

Either player can instead be an old-style player (5-part actions, spaces.py:
scripted bots, or a night1-style policy): `low` is called every spaces.REPEAT
ticks for those rows, so they decide exactly as often as they were trained to.
Rewards, round ends and curriculum starts are env.Env's.
"""

import torch

from sim import config as C
from sim import sight

from . import macro as M
from . import mobs
from . import spaces as S
from .env import Env
from .pilot import Pilot


class MacroEnv(Env):
    def __init__(self, envs: int, device="cuda", round_seconds: float = 20.0, seed: int = 0, rewards=None):
        super().__init__(envs, device, round_seconds, seed, rewards)
        self.planner = M.Planner(self.device)
        self.pilot = Pilot(self.device)
        self.last_option = torch.zeros(envs, 2, dtype=torch.long, device=self.device)
        self.info = None
        self.memory = sight.Memory(self.m)  # where each player last saw the other
        self.recorder = None  # rl/viz/record.py Recorder, set late in a training run

    def start_round(self, mask: torch.Tensor) -> None:
        super().start_round(mask)
        if hasattr(self, "memory"):
            self.memory.reset(self.m, mask)

    def observe(self, seconds: float = 0.0) -> torch.Tensor:
        """(E, 2, mobs.SIZE), with the option mask as the last COUNT values.
        `seconds` since the last decision (the memory ages by that)."""
        self.memory.update(self.m, seconds)
        self.info = self.planner.observe(self.m, self.memory)
        return mobs.observe(self.m, self.ticks.float() / self.round_ticks, self.last_option, self.info, self.memory)

    def observe_low(self) -> torch.Tensor:
        """The old observation (obs.py), for old-style players."""
        return Env.observe(self)

    def step(self, option: torch.Tensor, macro_rows: torch.Tensor, low=None):
        """option (E, 2) long for rows where macro_rows (E, 2) is True; `low()`
        returns (E, 2, 5) old-style actions for the other rows (or None if all are
        macro). Returns (obs, reward (E, 2), done (E,), info)."""
        m = self.m
        before = {k: getattr(m, k).clone() for k in ("points", "hits", "slams", "deaths", "falls")}
        before_seq = m.world.seq.max(1).values
        before_x = torch.stack([S.mirror_x(m.pos[:, p, 0], p) for p in (0, 1)], 1)
        was_pending = m.pending.clone()
        plan = self.planner.plan(m, self.info, torch.where(macro_rows, option, M.WAIT))
        self.pilot.start(plan, self.info)
        any_low = low is not None and not bool(macro_rows.all())
        for k in range(M.DECISION_TICKS):
            bits, dyaw, dpitch = self.pilot.tick(m)
            if any_low:
                if k % S.REPEAT == 0:
                    a = low()
                    self.last_action = torch.where(macro_rows[..., None], self.last_action, a)
                    held, press = self.dec.held(a), self.dec.pressed(a)
                    ldy, ldp = self.dec.look(a)
                lb = held | press if k % S.REPEAT == 0 else held
                bits = torch.where(macro_rows, bits, lb)
                dyaw = torch.where(macro_rows, dyaw, ldy)
                dpitch = torch.where(macro_rows, dpitch, ldp)
            hits = m.hits.clone()
            m.full_step(bits, dyaw, dpitch)
            if self.recorder is not None:
                self.recorder.tick(m, self.memory)
            self.clock += 1
            landed = m.hits > hits
            self.last_hit = torch.where(landed.flip(1), self.clock, self.last_hit)
            self.ticks += 1
        self.last_option = torch.where(macro_rows, option, self.last_option)
        d = {k: getattr(m, k) - v for k, v in before.items()}
        reward, info = self._rewards(d, before_x, was_pending)
        scored = d["points"].sum(1) > 0
        done = scored | (self.ticks >= self.round_ticks)
        info["done"] = done
        info["winner"] = torch.where(d["points"][:, 0] > 0, 0, torch.where(d["points"][:, 1] > 0, 1, -1))
        info["start_kind"] = self.start_kind.clone()
        info["builds"] = m.world.seq.max(1).values - before_seq
        if self.recorder is not None:
            self.recorder.end_rounds(done, info["winner"])
        if bool(done.any()):
            self.start_round(done)
            self.last_option[done] = M.WAIT
        return self.observe(M.DECISION_TICKS * C.DT), reward, done, info
