"""Constant tensors, made once per device.

Building a tensor from Python values copies it to the GPU, which a CUDA
graph capture refuses, so every constant used inside a step comes from here
(the first call happens during warm-up, before capture).
"""

import torch

_CACHE: dict = {}

# False while a step runs under a CUDA graph: skips the shortcuts that read a
# GPU value on the CPU (if nothing is moving, stop early). Results are equal.
EARLY_EXIT = True


def const(values, device, dtype=torch.float32) -> torch.Tensor:
    key = (repr(values), str(device), dtype)
    t = _CACHE.get(key)
    if t is None:
        t = torch.tensor(values, dtype=dtype, device=device)
        _CACHE[key] = t
    return t


def any_true(x: torch.Tensor) -> bool:
    """x.any() as a Python bool, or True (do the work) under a CUDA graph."""
    return True if not EARLY_EXIT else bool(x.any())
