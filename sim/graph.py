"""Run Match.full_step as one CUDA graph.

A step is thousands of tiny GPU kernels, so launching them from Python costs
far more than running them. Capturing the step once and replaying it removes
that cost. Results are the same as calling full_step directly.

    g = GraphStep(match)          # match on "cuda"
    g.step(bits, dyaw, dpitch)    # same as match.full_step(...)
"""

import torch

from . import consts


def _state(obj, seen=None):
    """Every (holder, attribute) of obj that is a tensor, through the sim's
    own objects (Bodies, MoveState, World...)."""
    seen = set() if seen is None else seen
    if id(obj) in seen:
        return []
    seen.add(id(obj))
    out = []
    for name, v in vars(obj).items():
        if isinstance(v, torch.Tensor):
            out.append((obj, name))
        elif type(v).__module__.startswith("sim.") and hasattr(v, "__dict__"):
            out.extend(_state(v, seen))
    return out


class GraphStep:
    def __init__(self, match, warmup: int = 3):
        assert match.device.type == "cuda", "CUDA graphs need the match on the GPU"
        consts.EARLY_EXIT = False  # no CPU reads of GPU values inside the graph
        self.m = match
        E = match.E
        dev = match.device
        self.bits = torch.zeros(E, 2, dtype=torch.long, device=dev)
        self.dyaw = torch.zeros(E, 2, device=dev)
        self.dpitch = torch.zeros(E, 2, device=dev)
        slots = _state(match)
        saved = {(id(o), n): getattr(o, n).clone() for o, n in slots}
        tick = match.tick
        # Warm up on a side stream (makes every cached constant first).
        s = torch.cuda.Stream()
        s.wait_stream(torch.cuda.current_stream())
        with torch.cuda.stream(s):
            for _ in range(warmup):
                self._body(slots)
        torch.cuda.current_stream().wait_stream(s)
        self.graph = torch.cuda.CUDAGraph()
        with torch.cuda.graph(self.graph):
            self._body(slots)
        # Capture ran nothing for real; warm-up did, so put the state back.
        for o, n in slots:
            getattr(o, n).copy_(saved[(id(o), n)])
        match.tick = tick

    def _body(self, slots) -> None:
        before = {(id(o), n): getattr(o, n) for o, n in slots}
        self.m.full_step(self.bits, self.dyaw, self.dpitch)
        # The step may swap in new tensors; copy them back into the originals
        # so the next replay reads this step's result.
        for o, n in slots:
            new = getattr(o, n)
            old = before[(id(o), n)]
            if new is not old:
                old.copy_(new)
                setattr(o, n, old)

    def step(self, bits: torch.Tensor, dyaw: torch.Tensor, dpitch: torch.Tensor) -> None:
        self.bits.copy_(bits)
        self.dyaw.copy_(dyaw)
        self.dpitch.copy_(dpitch)
        self.graph.replay()
        self.m.tick += 1
