"""What each player can see of the other: line of sight past builds and smoke,
and a memory of where the opponent was last seen.

Line of sight: from a player's camera to any of three points on the
opponent's body axis (feet, middle, head: MeleeHitArea.CORE_BOTTOM..TOP),
the segment touches no built piece and no smoke cloud's box. Which way the
player looks doesn't matter (the bot can turn its head in a moment). A
player waiting to respawn is hidden (RemotePresence), and is known to come
back at its spawn, so its memory jumps there.

The game's bot (ai/ai_sight.gd) is an exact copy; change both together.
"""

import torch

from . import combat
from . import config as C
from . import items
from .consts import const
from .world import ordered

HEIGHTS = (C.CORE_BOTTOM, (C.CORE_BOTTOM + C.CORE_TOP) * 0.5, C.CORE_TOP)


def box_hits_segment(a: torch.Tensor, b: torch.Tensor, lo: torch.Tensor, hi: torch.Tensor) -> torch.Tensor:
    """Does segment a->b (..., 3) cross the box lo..hi (..., K, 3)? (..., K) bool."""
    d = (b - a)[..., None, :]
    o = a[..., None, :]
    inv = 1.0 / torch.where(d.abs() < 1e-9, torch.full_like(d, 1e-9), d)
    t1, t2 = (lo - o) * inv, (hi - o) * inv
    t_near = torch.minimum(t1, t2).amax(-1)
    t_far = torch.maximum(t1, t2).amin(-1)
    return (t_near <= t_far) & (t_far >= 0.0) & (t_near <= 1.0)


def visible(m) -> torch.Tensor:
    """(E, 2): player p sees player 1 - p right now."""
    envs = torch.arange(m.E, device=m.device)
    cell, kind, rdir, _ = ordered(m.world, envs)
    cellf = cell.float()
    axis = const(list(C.AXES), m.device)[rdir]
    lo, hi, on = items.cloud_boxes(m)
    out = []
    for p in (0, 1):
        q = 1 - p
        eye = combat.camera_pos(m.pos[:, p], m.yaw[:, p])
        seen = torch.zeros(m.E, dtype=torch.bool, device=m.device)
        for dy in HEIGHTS:
            point = m.pos[:, q] + const([0.0, dy, 0.0], m.device)
            clear = combat.segment_clear(eye, point, cellf, kind, axis)
            smoke = (box_hits_segment(eye, point, lo, hi) & on).any(-1)
            seen = seen | (clear & ~smoke)
        out.append(seen & ~m.pending[:, q])
    return torch.stack(out, 1)


class Memory:
    """Per player: the opponent's last seen position, velocity and yaw, and the
    seconds since (`age`). Call update() at each decision with the seconds
    that passed since the last one."""

    def __init__(self, m):
        z = lambda *s: torch.zeros(m.E, 2, *s, device=m.device)  # noqa: E731
        self.pos, self.vel, self.yaw, self.age = z(3), z(3), z(), z()
        self.seen = torch.zeros(m.E, 2, dtype=torch.bool, device=m.device)
        self.reset(m, torch.ones(m.E, dtype=torch.bool, device=m.device))

    def reset(self, m, mask: torch.Tensor) -> None:
        """A round starts: both players are where everyone saw them spawn."""
        m2 = mask[:, None].expand(m.E, 2)
        self.pos = torch.where(m2[..., None], m.pos.flip(1), self.pos)
        self.vel = torch.where(m2[..., None], m.vel.flip(1), self.vel)
        self.yaw = torch.where(m2, m.yaw.flip(1), self.yaw)
        self.age = torch.where(m2, 0.0, self.age)
        self.seen = self.seen | m2

    def update(self, m, seconds: float) -> None:
        seen = visible(m)
        self.age = self.age + seconds
        opp_pos, opp_vel, opp_yaw = m.pos.flip(1), m.vel.flip(1), m.yaw.flip(1)
        # Waiting to respawn: they come back at their own spawn, standing still.
        away = m.pending.flip(1)
        spawn = m.spawn_pos().flip(1)
        opp_pos = torch.where(away[..., None], spawn, opp_pos)
        opp_vel = torch.where(away[..., None], torch.zeros_like(opp_vel), opp_vel)
        opp_yaw = torch.where(away, m.spawn_yaw().flip(1), opp_yaw)
        know = seen | away
        self.pos = torch.where(know[..., None], opp_pos, self.pos)
        self.vel = torch.where(know[..., None], opp_vel, self.vel)
        self.yaw = torch.where(know, opp_yaw, self.yaw)
        self.age = torch.where(know, 0.0, self.age)
        self.seen = seen
