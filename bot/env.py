"""Practice matches for the learning bot (sim/cpp/bot), stepped a choice at a time."""

import ctypes
from pathlib import Path

import numpy as np

from sim import native

OUT = Path(native.SRC) / "build" / "irr_bot.dll"
RESPAWN_DELAY = 2.0  # PlayerHealth.RESPAWN_DELAY
FLAGS = ["-O3", "-march=native"]  # checked against the plain build by bot.check
SIZES = ("HEADS", "VEC", "GRID", "FAR", "MASK", "AUX", "REWARDS", "STYLES", "MOVES", "JUMPS", "USES", "YAWS", "PITCHES", "DECISION", "CODES")


def build(out: Path = OUT, extra=FLAGS) -> Path:
    """The sim and the bot's side of it in one library of their own."""
    src = sorted(native.SRC.glob("*.cpp")) + sorted((native.SRC / "bot").glob("*.cpp"))
    deps = src + sorted(native.SRC.glob("*.h")) + sorted((native.SRC / "bot").glob("*.h"))
    if out.exists() and out.stat().st_mtime >= max(p.stat().st_mtime for p in deps):
        return out
    old_sources, old_flags = native.sources, native.FLAGS
    defines = ("BOT_CAPTURE",) if "X(cap_time" in (native.SRC / "irr.h").read_text() else ()
    try:
        native.sources, native.FLAGS = (lambda: src), [*old_flags, *extra]
        return native.build(out, force=True, defines=defines)
    finally:
        native.sources, native.FLAGS = old_sources, old_flags


def ptr(a: np.ndarray):
    return a.ctypes.data_as(ctypes.c_void_p)


class BotEnv:
    """E matches. `obs` holds what both players see (E, 2, ...), overwritten by every step."""

    def __init__(self, envs: int, threads: int = 8, slots: int = 384, bank: int = 1024, seed: int = 0, lib_path: Path | None = None):
        path = build() if lib_path is None else lib_path
        self.match = native.NativeMatch(envs, slots=slots, threads=threads, lib_path=path, respawn_delay=RESPAWN_DELAY)
        lib = self.lib = self.match.lib
        P, I, U = ctypes.c_void_p, ctypes.c_int, ctypes.c_uint64
        lib.bot_new.restype, lib.bot_new.argtypes = P, [P, U, I]
        for name, n in (("bot_free", 1), ("bot_settings", 2), ("bot_reset", 7), ("bot_step", 12), ("bot_lesson", 2)):
            getattr(lib, name).argtypes, getattr(lib, name).restype = [P] * n, None
        lib.bot_teach.argtypes, lib.bot_teach.restype = [P, P, ctypes.c_double], None
        lib.bot_vec_used.argtypes = [P]
        size = np.zeros(32, np.int32)
        lib.bot_sizes(ptr(size))
        self.size = dict(zip(SIZES, size.tolist()))
        s = self.size
        self.vec_used = lib.bot_vec_used(self.match.h)
        assert self.vec_used <= s["VEC"], f"{self.vec_used} numbers don't fit in {s['VEC']}"
        self.E = envs
        self.h = lib.bot_new(self.match.h, seed, bank)
        self.obs = {
            "vec": np.zeros((envs, 2, s["VEC"]), np.float32), "near": np.zeros((envs, 2, s["GRID"]), np.uint8),
            "far": np.zeros((envs, 2, s["FAR"]), np.uint8), "mask": np.zeros((envs, 2, s["MASK"]), np.uint8),
            "aux": np.zeros((envs, 2, s["AUX"]), np.int32),
        }
        self.rew = np.zeros((envs, 2, s["REWARDS"]), np.float32)
        self.done = np.zeros(envs, np.uint8)
        self.info = np.zeros((envs, 2), np.int32)
        self.did = np.zeros((envs, 2), np.int32)
        self.style = np.zeros(envs, np.int32)

    def settings(self, practice=0.7, near_home=0.4, from_bank=0.3, delays=0.4, gamma=0.999, match_steps=10800, practice_steps=2700):
        v = np.array([practice, near_home, from_bank, delays, gamma, match_steps, practice_steps], np.float64)
        self.lib.bot_settings(self.h, ptr(v))

    def teach(self, style: np.ndarray | None, slips: float = 0.0) -> None:
        """Scripts play both sides, style (E, 2); lesson() is what they chose. None ends it."""
        self.lib.bot_teach(self.h, None if style is None else ptr(style), slips)

    def lesson(self) -> np.ndarray:
        out = np.zeros((self.E, 2, self.size["HEADS"]), np.int32)
        self.lib.bot_lesson(self.h, ptr(out))
        return out

    def threads(self, n: int) -> None:
        self.lib.irr_set_threads(n)

    def reset(self) -> None:
        o = self.obs
        self.lib.bot_reset(self.h, ptr(self.style), *(ptr(o[k]) for k in ("vec", "near", "far", "mask", "aux")))

    def step(self, act: np.ndarray) -> None:
        assert act.shape == (self.E, 2, self.size["HEADS"]) and act.dtype == np.int32 and act.flags.c_contiguous
        o = self.obs
        self.lib.bot_step(self.h, ptr(act), ptr(self.style), *(ptr(o[k]) for k in ("vec", "near", "far", "mask", "aux")),
                          ptr(self.rew), ptr(self.done), ptr(self.info), ptr(self.did))

    def __del__(self):
        if getattr(self, "h", None):
            self.lib.bot_free(self.h)
            self.h = None
