"""The compiled match simulator (sim/cpp/), from Python.

    from sim.native import NativeMatch
    m = NativeMatch(4096)             # 4096 matches, one per CPU thread at a time
    m.run(bits, dyaw, dpitch)         # T whole frames: (T, E, 2) arrays

The state lives in numpy arrays shared with the C++ code (no copies). Every
field has Match's name (sim/match.py) and reads as a CPU torch tensor; a field
set with `m.pos = t` copies into the shared array. `m.world` has World's
fields (cell, kind, rdir, owner, seq, damaged) plus add / remove and `quota`.

The library builds itself with the MSYS2 UCRT g++ the first time (or when a
source changed): `python -m sim.native` builds it on its own.
"""

import ctypes
import os
import subprocess
import sys
from pathlib import Path

import numpy as np
import torch

from . import config as C

SRC = Path(__file__).resolve().parent / "cpp"
OUT = SRC / "build" / "irr.dll"
GPP = os.environ.get("IRR_GPP", r"C:\msys64\ucrt64\bin\g++.exe")
FLAGS = ["-O2", "-std=c++17", "-fopenmp", "-shared", "-ffp-contract=off", "-fno-fast-math",
         "-static", "-static-libgcc", "-static-libstdc++", "-Wall", "-Wno-unknown-pragmas"]


def sources() -> list[Path]:
    return sorted(SRC.glob("*.cpp")) + sorted(SRC.glob("rl/*.cpp")) + sorted(SRC.glob("fb/*.cpp"))


def build(out: Path = OUT, force: bool = False, defines: tuple = ()) -> Path:
    """Compiles sim/cpp into one DLL (when a source or header is newer)."""
    out = Path(out)
    deps = sources() + sorted(SRC.glob("*.h")) + sorted(SRC.glob("rl/*.h")) + sorted(SRC.glob("fb/*.h"))
    if not force and out.exists() and out.stat().st_mtime >= max(p.stat().st_mtime for p in deps):
        return out
    out.parent.mkdir(parents=True, exist_ok=True)
    cmd = [GPP, *FLAGS, *[f"-D{d}" for d in defines], "-I", str(SRC), "-o", str(out), *map(str, sources())]
    env = dict(os.environ)
    env["PATH"] = str(Path(GPP).parent) + os.pathsep + env.get("PATH", "")
    r = subprocess.run(cmd, capture_output=True, text=True, env=env)
    if r.returncode != 0:
        raise RuntimeError("g++ failed:\n" + r.stderr[-6000:])
    return out


_LIB = {}


def load(path: Path = OUT) -> ctypes.CDLL:
    path = Path(path)
    key = str(path)
    if key not in _LIB:
        if path == OUT:
            build(path)
        lib = ctypes.CDLL(key)
        P, I, D, L = ctypes.c_void_p, ctypes.c_int, ctypes.c_double, ctypes.c_int64
        lib.irr_fields.restype = ctypes.c_char_p
        lib.irr_new.restype = P
        lib.irr_new.argtypes = [I, I]
        for name, args in {
            "irr_free": [P], "irr_bind": [P, P], "irr_set_threads": [I], "irr_set_bhop": [P, I], "irr_set_line": [P, I],
            "irr_set_rules": [P, I, D, D], "irr_reindex": [P], "irr_reset": [P, P], "irr_run": [P, I, P, P, P, L],
            "irr_step_only": [P, P, P, P], "irr_run_timers": [P],
            "irr_world_add": [P, P, P, P, P, P, P], "irr_world_remove": [P, P, P, P, P],
            "irr_visible": [P, P], "irr_purse": [P, P], "irr_memory_reset": [P, P], "irr_memory_update": [P, D],
        }.items():
            getattr(lib, name).argtypes = args
            getattr(lib, name).restype = None
        _LIB[key] = lib
    return _LIB[key]


def _ptr(a: np.ndarray):
    return a.ctypes.data_as(ctypes.c_void_p)


def fields(lib) -> list[tuple[str, str, list[str]]]:
    out = []
    for item in lib.irr_fields().decode().strip(";").split(";"):
        name, dt, shape = item.split(":")
        out.append((name, dt, shape.split(",")))
    return out


class _Fields:
    """Attribute access to shared arrays as torch tensors (set = copy in)."""

    def __init__(self, arrays: dict, prefix: str = ""):
        object.__setattr__(self, "_arrays", arrays)
        object.__setattr__(self, "_prefix", prefix)

    def __getattr__(self, name):
        arrays = object.__getattribute__(self, "_arrays")
        key = object.__getattribute__(self, "_prefix") + name
        if key in arrays:
            return torch.from_numpy(arrays[key])
        raise AttributeError(name)

    def __setattr__(self, name, value):
        arrays = object.__getattribute__(self, "_arrays")
        key = object.__getattribute__(self, "_prefix") + name
        if key in arrays:
            t = torch.from_numpy(arrays[key])
            t.copy_(torch.as_tensor(value).to(t.dtype).expand_as(t))
        else:
            object.__setattr__(self, name, value)


class NativeWorld(_Fields):
    def __init__(self, owner: "NativeMatch"):
        super().__init__(owner._arrays, "w_")
        object.__setattr__(self, "_m", owner)

    def _np(self, t, dtype):
        return np.ascontiguousarray(torch.as_tensor(t).cpu().numpy().astype(dtype))

    def add(self, mask, cells, kind, rdir, owner) -> torch.Tensor:
        m = object.__getattribute__(self, "_m")
        ok = np.zeros(m.E, dtype=np.uint8)
        a = [self._np(mask, np.uint8), self._np(cells, np.int64), self._np(kind, np.int64), self._np(rdir, np.int64),
             self._np(owner, np.int64)]
        m.lib.irr_world_add(m.h, *map(_ptr, a), _ptr(ok))
        return torch.from_numpy(ok.astype(bool))

    def remove(self, mask, cells, breaker) -> torch.Tensor:
        m = object.__getattribute__(self, "_m")
        ok = np.zeros(m.E, dtype=np.uint8)
        a = [self._np(mask, np.uint8), self._np(cells, np.int64), self._np(breaker, np.int64)]
        m.lib.irr_world_remove(m.h, *map(_ptr, a), _ptr(ok))
        return torch.from_numpy(ok.astype(bool))

    def centers(self) -> torch.Tensor:
        c = self.cell.float()
        drop = torch.where(self.kind == C.RAMP, 0.55, 0.05)
        return c - torch.stack([torch.zeros_like(drop), drop, torch.zeros_like(drop)], -1)

    @property
    def quota(self) -> torch.Tensor:
        """(E, 2) builds each player can pay for now, at most C.PLAYER_SHARE (what the bots read)."""
        m = object.__getattribute__(self, "_m")
        out = np.zeros((m.E, 2), dtype=np.int64)
        m.lib.irr_purse(m.h, _ptr(out))
        return torch.from_numpy(out)

    def reindex(self) -> None:
        """After writing slots directly (cell / kind / ...): rebuild the lookups."""
        m = object.__getattribute__(self, "_m")
        m.lib.irr_reindex(m.h)


class NativeMatch(_Fields):
    def __init__(self, envs: int, slots: int = 512, threads: int = 0, lib_path: Path = OUT, line: bool = False,
                 free_items: bool | None = None, respawn_delay: float = 0.0, buy_time: float = 0.0):
        lib = load(lib_path)
        arrays = {}
        for name, dt, shape in fields(lib):
            dims = [slots if s == "P" else int(s) for s in shape]
            arrays[name] = np.zeros((envs, *dims), dtype=np.dtype(dt))
        super().__init__(arrays)
        object.__setattr__(self, "lib", lib)
        object.__setattr__(self, "E", envs)
        object.__setattr__(self, "device", torch.device("cpu"))
        h = lib.irr_new(envs, slots)
        if not h:
            raise ValueError(f"too many slots ({slots})")
        object.__setattr__(self, "h", h)
        names = [f[0] for f in fields(lib)]
        object.__setattr__(self, "_ptrs", (ctypes.c_void_p * len(names))(*[arrays[n].ctypes.data for n in names]))
        lib.irr_bind(h, self._ptrs)
        lib.irr_set_threads(threads)
        lib.irr_set_line(h, int(line))  # False: only the spawn floors (the game); True: the old line
        # None: the full loadout and free builds on the old line only, like the game's dev runs.
        lib.irr_set_rules(h, int(line if free_items is None else free_items), respawn_delay, buy_time)
        object.__setattr__(self, "world", NativeWorld(self))
        object.__setattr__(self, "tick", 0)
        self.reset()

    def __del__(self):
        try:
            self.lib.irr_free(self.h)
        except Exception:
            pass

    def arrays(self) -> dict:
        """The shared numpy arrays by field name."""
        return self._arrays

    def set_bhop(self, on: bool) -> None:
        self.lib.irr_set_bhop(self.h, int(on))

    def reset(self, mask=None) -> None:
        if mask is None:
            self.lib.irr_reset(self.h, None)
        else:
            mk = np.ascontiguousarray(torch.as_tensor(mask).cpu().numpy().astype(np.uint8))
            self.lib.irr_reset(self.h, _ptr(mk))

    @property
    def build_equipped(self) -> torch.Tensor:
        return self.item == C.BUILD

    def spawn_pos(self) -> torch.Tensor:
        p = torch.tensor([[0.0, C.LINE_Y + C.SPAWN_HEIGHT, 0.0], [C.LINE_LENGTH - 1.0, C.LINE_Y + C.SPAWN_HEIGHT, 0.0]])
        return p[None].expand(self.E, 2, 3)

    def spawn_yaw(self) -> torch.Tensor:
        return torch.tensor(list(C.SPAWN_YAW))[None].expand(self.E, 2)

    def apply_start(self, env: int, starts: list, pieces: list) -> None:
        """A replay clip's start (Match.apply_start): extra pieces, then players."""
        a = self._arrays
        for x, y, z, kind in pieces:
            mask = np.zeros(self.E, dtype=np.uint8)
            mask[env] = 1
            k, r = C.FLOOR, 0
            if kind.startswith("ramp"):
                k = C.RAMP
                dx, _, dz = (int(v) for v in kind.split(":")[1].split(","))
                r = C.AXES.index((dx, dz))
            full = lambda v: np.full(self.E, v, dtype=np.int64)  # noqa: E731
            cells = np.tile(np.array([x, y, z], dtype=np.int64), (self.E, 1))
            self.lib.irr_world_add(self.h, _ptr(mask), _ptr(cells), _ptr(full(k)), _ptr(full(r)), _ptr(full(0)), None)
        for p, s in enumerate(starts):
            if s is None:
                continue
            a["pos"][env, p] = s["pos"]
            a["yaw"][env, p] = float(s["yaw"])
            a["pitch"][env, p] = float(s.get("pitch", 0.0))
            a["vel"][env, p] = 0.0
            a["grid_pos"][env, p] = a["body_pos"][env, p] = a["sync_pos"][env, p] = s["pos"]
        self.lib.irr_memory_reset(self.h, None)

    def _actions(self, bits, dyaw, dpitch):
        b = np.ascontiguousarray(np.asarray(torch.as_tensor(bits).cpu(), dtype=np.int64))
        y = np.ascontiguousarray(np.asarray(torch.as_tensor(dyaw).cpu(), dtype=np.float64))
        p = np.ascontiguousarray(np.asarray(torch.as_tensor(dpitch).cpu(), dtype=np.float64))
        return b, y, p

    def run(self, bits, dyaw, dpitch) -> None:
        """T whole frames: bits / dyaw / dpitch (T, E, 2), or (E, 2) for one."""
        b, y, p = self._actions(bits, dyaw, dpitch)
        T = 1 if b.ndim == 2 else b.shape[0]
        self.lib.irr_run(self.h, T, _ptr(b), _ptr(y), _ptr(p), self.E * 2)
        object.__setattr__(self, "tick", self.tick + T)

    def repeat(self, ticks: int, bits, dyaw, dpitch) -> None:
        """`ticks` whole frames of the same (E, 2) action."""
        b, y, p = self._actions(bits, dyaw, dpitch)
        self.lib.irr_run(self.h, ticks, _ptr(b), _ptr(y), _ptr(p), 0)
        object.__setattr__(self, "tick", self.tick + ticks)

    def full_step(self, bits, dyaw, dpitch) -> None:
        self.run(bits, dyaw, dpitch)

    def step(self, bits, dyaw, dpitch) -> None:
        b, y, p = self._actions(bits, dyaw, dpitch)
        self.lib.irr_step_only(self.h, _ptr(b), _ptr(y), _ptr(p))
        object.__setattr__(self, "tick", self.tick + 1)

    def run_timers(self) -> None:
        self.lib.irr_run_timers(self.h)

    def visible(self) -> torch.Tensor:
        out = np.zeros((self.E, 2), dtype=np.uint8)
        self.lib.irr_visible(self.h, _ptr(out))
        return torch.from_numpy(out.astype(bool))

    def rows(self) -> np.ndarray:
        """(E, 2, F) float64: the state in replay_io.FIELDS order."""
        a = self._arrays
        E = self.E
        thrown = []
        for fly, at in ((a["bat_fly"], a["bat_pos"]), (a["gren_fly"][:, :, 0], a["gren_pos"][:, :, 0]),
                        (a["gren_fly"][:, :, 1], a["gren_pos"][:, :, 1])):
            on = fly.astype(bool)
            thrown += [on, *(np.where(on, at[..., k], 0.0) for k in range(3))]
        cols = [
            *(a["pos"][..., k] for k in range(3)), *(a["vel"][..., k] for k in range(3)),
            a["yaw"], a["pitch"], a["on_floor"], a["health"], a["points"],
            a["respawn_left"], a["pending"], a["fov"], a["item"] == C.BUILD, a["kb_timer"], a["grounded"],
            a["can_attack"], a["stun_left"], a["stun_heavy"].astype(bool) & (a["stun_left"] > 0), a["item"],
            a["smoke_left"], a["impulse_left"], np.maximum(a["charge_time"], -1.0),
            a["owns_bat"], a["has_bat"], a["credits"], a["bricks"], *(a["buy"][..., k] for k in range(7)),
            a["slide_left"], a["slide_on"], a["slide_cd"], a["bhop_count"], a["time_on_ground"], a["mom_on"],
            a["wall_on"], a["wall_push"], a["protect"], a["swing_kept"], a["last_build"],
            *(a["tp_seen_stock"][..., k] for k in range(3)), *thrown,
        ]
        return np.stack([np.asarray(c, dtype=np.float64).reshape(E, 2) for c in cols], -1)

    def match_rows(self) -> np.ndarray:
        """(E, G) float64: the match in replay_io.MATCH_FIELDS order."""
        a = self._arrays
        parts = [a["flag_state"], a["flag_carrier"], a["flag_pos"], a["flag_left"], a["mint_owner"], a["mint_clock"],
                 a["match_time"], np.maximum(a["win_left"], 0.0)]
        return np.concatenate([np.asarray(c, dtype=np.float64).reshape(self.E, -1) for c in parts], -1)


if __name__ == "__main__":
    print(build(force="--force" in sys.argv))
