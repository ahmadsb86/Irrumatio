"""The free bot's training env on the compiled sim (sim/cpp/fb/): no macro
options, no bridge. Both players of every match act through the same heads;
the whole decision (pilot, 18 match ticks, reward terms, game end and reset)
runs in C++, one match per CPU thread.

    env = FreeEnv(4096, seed=0)
    env.configure(target_points=1, max_seconds=30.0, random_start=0.3)
    obs = env.observe()                  # dict of (E * 2, ...) tensors on `device`
    terms, result, winner = env.step(actions)   # actions (E * 2, N_HEADS) int

Rows are e * 2 + p. Observation buffers are pinned so the copy to the GPU
can overlap; the grids stay uint8 until the network scales them.
"""

import ctypes

import numpy as np
import torch

from sim import native

HEADS = ("move", "dx", "dz", "dy", "yaw", "pitch", "act", "build")
MOVE_GOTO, ACT_BUILD = 2, 3
ACTS = ("none", "light", "heavy", "build", "bat throw", "smoke throw", "smoke drop", "impulse throw", "release")
TERMS = ("advance", "push", "built_used", "utility", "smoke_sight", "hit", "stun", "ko", "suicide", "bat_hit",
         "point", "win", "builds", "ramps", "breaks", "abs_z", "height")
SLOTS = 512  # builds are limited by bricks only: about 200 in the first minute, then slower


def _sizes(lib):
    v = [int(x) for x in lib.fb_sizes().decode().split(",")]
    flat, local, arena, mask = v[:4]
    heads = v[4:4 + len(HEADS)]
    n_terms, reward_terms = v[4 + len(HEADS):]
    return flat, local, arena, mask, heads, n_terms, reward_terms


class FreeEnv:
    def __init__(self, envs: int, seed: int = 0, threads: int = 0, device="cuda"):
        self.E, self.N = envs, envs * 2
        self.device = torch.device(device)
        self.m = native.NativeMatch(envs, slots=SLOTS, threads=threads, line=False)
        lib = self.lib = self.m.lib
        P, I, D, U = ctypes.c_void_p, ctypes.c_int, ctypes.c_double, ctypes.c_uint64
        lib.fb_sizes.restype = ctypes.c_char_p
        lib.fb_new.restype, lib.fb_new.argtypes = P, [I, U]
        for name, args in {"fb_free": [P], "fb_config": [P, I, D, D], "fb_reset": [P, P, P], "fb_stagger": [P, P],
                           "fb_observe": [P, P, P, P, P, P], "fb_step": [P, P, P, P, P, P]}.items():
            getattr(lib, name).argtypes = args
            getattr(lib, name).restype = None
        self.FLAT, self.LOCAL, self.ARENA, self.MASK, self.HEAD_N, self.NT, self.RT = _sizes(lib)
        self.fb = lib.fb_new(envs, seed)
        pin = self.device.type == "cuda"
        z = lambda *s, dt: torch.zeros(*s, dtype=dt, pin_memory=pin)  # noqa: E731
        self.flat = z(self.N, self.FLAT, dt=torch.float32)
        self.local = z(self.N, self.LOCAL, dt=torch.uint8)
        self.arena = z(self.N, self.ARENA, dt=torch.uint8)
        self.mask = z(self.N, self.MASK, dt=torch.uint8)
        self.actions = z(self.N, len(HEADS), dt=torch.int32)
        self.terms = z(self.N, self.NT, dt=torch.float32)
        self.result = z(self.E, dt=torch.int32)
        self.winner = z(self.E, dt=torch.int32)
        self.configure()
        self.reset()

    def __del__(self):
        try:
            self.lib.fb_free(self.fb)
        except Exception:
            pass

    @staticmethod
    def _p(t: torch.Tensor):
        return ctypes.c_void_p(t.data_ptr())

    def configure(self, target_points: int = 1, max_seconds: float = 30.0, random_start: float = 0.3) -> None:
        """Applies from now on (a game in progress ends at the new target)."""
        self.lib.fb_config(self.fb, int(target_points), float(max_seconds), float(random_start))

    def reset(self) -> None:
        self.lib.fb_reset(self.m.h, self.fb, None)

    def stagger(self) -> None:
        """Random clocks for the games in progress, so they don't all end together."""
        self.lib.fb_stagger(self.m.h, self.fb)

    def observe(self) -> dict:
        self.lib.fb_observe(self.m.h, self.fb, *map(self._p, (self.flat, self.local, self.arena, self.mask)))
        dev = self.device
        return {"flat": self.flat.to(dev, non_blocking=True), "local": self.local.to(dev, non_blocking=True),
                "arena": self.arena.to(dev, non_blocking=True), "mask": self.mask.to(dev, non_blocking=True).bool()}

    def step(self, actions: torch.Tensor):
        """actions (N, N_HEADS). Returns terms (N, NT), result (E,), winner (E,) on device."""
        self.actions.copy_(actions.to(torch.int32))
        self.lib.fb_step(self.m.h, self.fb, *map(self._p, (self.actions, self.terms, self.result, self.winner)))
        dev = self.device
        return (self.terms.to(dev, non_blocking=True), self.result.to(dev, non_blocking=True),
                self.winner.to(dev, non_blocking=True))
