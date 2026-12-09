"""Optional kernel fusion for the GPU (needs Triton: pip install "triton-windows<3.8").

    from sim import fast
    fast.enable()   # before stepping; the first steps compile (about a minute)

Compiles only the hottest pure-tensor functions (the contact test and the
swept overlap). Compiling the whole step takes too long and recompiles, so
this stays targeted. Results equal the uncompiled sim to float rounding.
"""

import torch

from . import collide, sat

_ON = False


def enable() -> None:
    global _ON
    if _ON:
        return
    sat.box_cylinder = torch.compile(sat.box_cylinder, dynamic=True)
    collide.overlap_times = torch.compile(collide.overlap_times, dynamic=True)
    _ON = True
