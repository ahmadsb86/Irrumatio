"""MacroEnv (menv.py) on the compiled sim: the planner, pilot, walk graph and
observation run in C++ (sim/cpp/rl/), one match per CPU thread, so a whole
decision (plan + 18 ticks of pilot and match steps) is one call.

    env = NativeMacroEnv(4096, out_device="cuda", seed=0, rewards=...)
    obs = env.observe()                                   # (E, 2, mobs.SIZE)
    obs, reward, done, info = env.step(option, macro_rows, low_kinds=kinds)

Same interface as MacroEnv, plus `low_kinds` (E, 2): rows playing a scripted
old-style bot (rl/bots.py kind, -1 = none) run in C++. A `low()` callback (an
old-style network such as night1) still works: the decision then runs in
chunks of spaces.REPEAT ticks. A recorder (rl/viz) runs it tick by tick.
The match (env.m, a NativeMatch) and env.info hold CPU tensors sharing memory
with the C++ side (info is overwritten by the next observe); obs, reward,
done and the step's info dict go to `out_device`. Rewards, round ends and
curriculum starts are env.Env's, applied to the NativeMatch.
"""

import ctypes

import numpy as np
import torch

from sim import config as C
from sim import native

from . import macro as M
from . import mobs
from . import spaces as S
from .env import Env, Rewards

CPU = torch.device("cpu")


def _lib(path):
    lib = native.load(path)
    if not getattr(lib, "_nrl", False):
        P, I, D, L = ctypes.c_void_p, ctypes.c_int, ctypes.c_double, ctypes.c_int64
        lib.nrl_fields.restype = ctypes.c_char_p
        lib.nrl_sizes.restype = ctypes.c_char_p
        lib.nrl_new.restype = P
        for name, args in {
            "nrl_free": [P], "nrl_bind": [P, P], "nrl_observe": [P, P, D, I, P, P, P], "nrl_begin": [P, P, P],
            "nrl_pilot_tick": [P, P, I], "nrl_ticks": [P, P, I, I, P, P, P, P, P, P, L], "nrl_set_threads": [I],
            "nrl_stood_on": [P, P, P, P, L, P],
        }.items():
            getattr(lib, name).argtypes = args
            getattr(lib, name).restype = None
        sizes = [int(v) for v in lib.nrl_sizes().decode().split(",")]
        assert sizes[0] == mobs.SIZE and sizes[1] == M.COUNT, f"C++ sizes {sizes} != mobs.SIZE / macro.COUNT"
        lib._nrl = True
    return lib


def _p(t: torch.Tensor):
    return ctypes.c_void_p(t.data_ptr()) if t is not None else None


def native_match(envs: int, slots: int = 128, threads: int = 0, lib_path=native.OUT) -> native.NativeMatch:
    """A NativeMatch whose 0/1 byte fields read as bool tensors (like Match's)."""
    m = native.NativeMatch(envs, slots=slots, threads=threads, lib_path=lib_path, line=True)  # the macro bot's old line
    m.set_bhop(False)  # which knew no bunny hops
    arrays = m.arrays()
    for name, a in list(arrays.items()):
        if a.dtype == np.uint8:
            arrays[name] = a.view(np.bool_)
    return m


class NativeRL:
    """The planner / pilot buffers (sim/cpp/rl/rl.h RL_FIELDS), (E, 2, ...) each."""

    def __init__(self, lib, envs: int):
        self.lib = lib
        self.arrays = {}
        for item in lib.nrl_fields().decode().strip(";").split(";"):
            name, dt, shape = item.split(":")
            dims = [int(s) for s in shape.split(",")] if shape else []
            self.arrays[name] = np.zeros((envs, 2, *dims), dtype=np.bool_ if dt == "b1" else np.dtype(dt))
        self.h = lib.nrl_new()
        self._ptrs = (ctypes.c_void_p * len(self.arrays))(*[a.ctypes.data for a in self.arrays.values()])
        lib.nrl_bind(self.h, self._ptrs)

    def __getattr__(self, name):
        arrays = self.__dict__.get("arrays", {})
        if name in arrays:
            return torch.from_numpy(arrays[name])
        raise AttributeError(name)

    def __del__(self):
        try:
            self.lib.nrl_free(self.h)
        except Exception:
            pass


class NativeMemory:
    """sim/sight.py Memory over the match's mem_* fields (updated in C++)."""

    def __init__(self, m):
        self.m = m

    pos = property(lambda self: self.m.mem_pos)
    vel = property(lambda self: self.m.mem_vel)
    yaw = property(lambda self: self.m.mem_yaw)
    age = property(lambda self: self.m.mem_age)
    seen = property(lambda self: self.m.mem_seen)

    def reset(self, m, mask: torch.Tensor) -> None:
        mk = np.ascontiguousarray(torch.as_tensor(mask).cpu().numpy().astype(np.uint8))
        m.lib.irr_memory_reset(m.h, mk.ctypes.data_as(ctypes.c_void_p))

    def update(self, m, seconds: float) -> None:
        m.lib.irr_memory_update(m.h, float(seconds))


class NativeMacroEnv(Env):
    def __init__(self, envs: int, device=None, round_seconds: float = 20.0, seed: int = 0, rewards: Rewards | None = None,
                 out_device=None, slots: int = 128, threads: int = 0, lib_path=native.OUT):
        # env.Env.__init__ with a NativeMatch (the sim and its tensors live on the CPU).
        self.E = envs
        self.device = CPU
        self.out_device = torch.device(out_device or device or "cpu")
        self.lib = _lib(lib_path)
        self.m = native_match(envs, slots, threads, lib_path)
        self.lib.nrl_set_threads(threads)
        self.rl = NativeRL(self.lib, envs)
        self.r = rewards or Rewards()
        self.dec = S.Decoder(CPU)
        self.g = torch.Generator(device=CPU).manual_seed(seed)
        self.round_ticks = int(round_seconds * C.TICKS_PER_SECOND)
        self.ticks = torch.zeros(envs, dtype=torch.long)
        self.clock = 0
        self.last_hit = torch.full((envs, 2), -(10**9), dtype=torch.long)
        slots_n = self.m.world.kind.shape[1]
        self.stood = torch.zeros(envs, slots_n, dtype=torch.bool)
        self.seen_seq = self.m.world.seq.clone()
        self.build_bonus = torch.zeros(envs, 2, dtype=torch.long)
        self.last_action = torch.zeros(envs, 2, 5, dtype=torch.long)
        self.start_kind = torch.zeros(envs, dtype=torch.long)
        self.shaping = 1.0
        self.suicide = self.r.suicide_early
        self.late = 0.0
        self.start_probs = None
        self.last_option = torch.zeros(envs, 2, dtype=torch.long)
        self.info = None
        self.recorder = None
        pin = torch.cuda.is_available() and self.out_device.type == "cuda"
        self._obs = [torch.empty(envs, 2, mobs.SIZE, pin_memory=pin) for _ in range(2)]
        self._flip = 0
        self.start_round(torch.ones(envs, dtype=torch.bool))
        self.memory = NativeMemory(self.m)
        self.memory.reset(self.m, torch.ones(envs, dtype=torch.bool))

    def start_round(self, mask: torch.Tensor) -> None:
        mask = mask.to(CPU)
        super().start_round(mask)
        if hasattr(self, "memory"):
            self.memory.reset(self.m, mask)

    # --- observation ----------------------------------------------------------------

    def _info(self) -> dict:
        rl, B = self.rl, self.E * 2
        f = lambda t, *s: t.reshape(B, *s)  # noqa: E731
        return dict(
            mask=rl.mask, reach=rl.reach, node=f(rl.node, 3), on=f(rl.on), live=f(rl.live),
            from_me=f(rl.from_me, 13, 7, 7), origin=f(rl.origin, 3), sides=torch.arange(2).repeat(self.E),
            opp_pos=f(rl.opp_pos, 3), opp_yaw=f(rl.opp_yaw), opp_seen=f(rl.opp_seen), opp_node=f(rl.opp_node, 3),
            opp_on=f(rl.opp_on), chase_attack=f(rl.chase_attack), edge_dir=f(rl.edge_dir, 3),
            throw_hold=f(rl.throw_hold), throw_pitch=f(rl.throw_pitch), throw_at=f(rl.throw_at, 3),
        )

    def observe_cpu(self, seconds: float = 0.0, obs: bool = True) -> torch.Tensor:
        """The observation on the CPU (one of two alternating buffers)."""
        out = self._obs[self._flip]
        self._flip ^= 1
        frac = (self.ticks.float() / self.round_ticks).contiguous()
        lo = self.last_option.contiguous()
        self.lib.nrl_observe(self.m.h, self.rl.h, float(seconds), 1, _p(frac), _p(lo), _p(out) if obs else None)
        self.info = self._info()
        return out

    def observe(self, seconds: float = 0.0) -> torch.Tensor:
        """(E, 2, mobs.SIZE) on out_device; the memory ages by `seconds`."""
        return self.observe_cpu(seconds).to(self.out_device)

    def observe_low(self) -> torch.Tensor:
        return Env.observe(self).to(self.out_device)

    # --- a decision ------------------------------------------------------------------

    def step(self, option: torch.Tensor, macro_rows: torch.Tensor, low=None, low_kinds=None):
        """option (E, 2) for macro rows; rows with low_kinds >= 0 play that scripted
        bot (rl/bots.py) in C++; other non-macro rows take `low()`'s (E, 2, 5)
        actions every spaces.REPEAT ticks (or follow a WAIT plan without `low`).
        Returns (obs, reward (E, 2), done (E,), info) on out_device."""
        m, lib = self.m, self.lib
        option, macro_rows = option.to(CPU), macro_rows.to(CPU).bool()
        before = {k: getattr(m, k).clone() for k in ("points", "hits", "slams", "deaths", "falls")}
        before_seq = m.world.seq.max(1).values
        before_x = torch.stack([S.mirror_x(m.pos[:, p, 0], p) for p in (0, 1)], 1)
        was_pending = m.pending.clone()
        opt = torch.where(macro_rows, option, M.WAIT).long().contiguous()
        lib.nrl_begin(m.h, self.rl.h, _p(opt))
        kinds = None if low_kinds is None else low_kinds.to(CPU).long().contiguous()
        py_rows = ~macro_rows if kinds is None else (~macro_rows & (kinds < 0))
        need_py = low is not None and bool(py_rows.any())
        chunk = 1 if self.recorder is not None else (S.REPEAT if need_py else M.DECISION_TICKS)
        mr = macro_rows.to(torch.uint8).contiguous()
        act = None
        for k0 in range(0, M.DECISION_TICKS, chunk):
            if need_py and k0 % S.REPEAT == 0:
                act = low().to(CPU).long().contiguous()
            lib.nrl_ticks(m.h, self.rl.h, k0, k0 + chunk, _p(mr), _p(kinds), _p(act), _p(self.last_action),
                          _p(self.last_hit), _p(self.ticks), self.clock)
            self.clock += chunk
            if self.recorder is not None:
                self.recorder.tick(m, self.memory)
        object.__setattr__(m, "tick", m.tick + M.DECISION_TICKS)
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
        obs = self.observe(M.DECISION_TICKS * C.DT)
        dev = self.out_device
        info = {k: (v.to(dev) if torch.is_tensor(v) else v) for k, v in info.items()}
        return obs, reward.to(dev), done.to(dev), info

    def _builds_stood_on(self) -> torch.Tensor:
        """env.Env._builds_stood_on in C++ (same result)."""
        got = torch.zeros(self.E, 2, dtype=torch.bool)
        self.seen_seq = self.seen_seq.contiguous()
        self.lib.nrl_stood_on(self.m.h, _p(self.stood), _p(self.seen_seq), _p(self.build_bonus), int(self.r.build_cap), _p(got))
        return got

    # --- for tests ---------------------------------------------------------------------

    def begin(self, option: torch.Tensor) -> None:
        """Plans (E, 2) options and starts the pilot (no ticks)."""
        self.lib.nrl_begin(self.m.h, self.rl.h, _p(option.to(CPU).long().contiguous()))

    def pilot_tick(self, k: int):
        """The pilot's (bits, dyaw, dpitch) (E, 2) for tick k, without stepping."""
        self.lib.nrl_pilot_tick(self.m.h, self.rl.h, k)
        return self.rl.t_bits.clone(), self.rl.t_dyaw.clone(), self.rl.t_dpitch.clone()
