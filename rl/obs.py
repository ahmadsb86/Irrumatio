"""What each player sees, in its own mirrored frame (see spaces.py).

Groups, in order: itself, the opponent, the round clock, a grid of the
pieces around its feet, the whole bridge, and its last action. Everything is
scaled to roughly -1..1 by hand. Opponent values are measured in the player's
own turned frame, so they don't change under the mirror.
"""

import math

import torch

from sim import config as C

from . import spaces as S

GRID_X, GRID_Y, GRID_Z = 9, 5, 5
GRID_X0, GRID_Y0, GRID_Z0 = -3, -2, -2  # the grid runs 3 cells back, 5 ahead
GRID_CH = 5  # floor, then a ramp rising toward each of config.AXES (mirrored)
GRID_SIZE = GRID_CH * GRID_X * GRID_Y * GRID_Z
SELF_SIZE = 22
OPP_SIZE = 20
CLOCK_SIZE = 1
BRIDGE_SIZE = 2 * C.LINE_LENGTH
LAST_SIZE = sum(S.HEADS)
FLAT_SIZE = SELF_SIZE + OPP_SIZE + CLOCK_SIZE + BRIDGE_SIZE + LAST_SIZE
SIZE = FLAT_SIZE + GRID_SIZE  # the grid comes last, so the network can split it off
FEET_DROP = 0.5  # from the body origin down to the cell of the piece it stands on


def base_cell(pos: torch.Tensor) -> torch.Tensor:
    """The cell under the feet (E, 3) long."""
    return (pos - torch.tensor([0.0, FEET_DROP, 0.0], device=pos.device)).round().long()


def _self(m, p: int) -> torch.Tensor:
    s = S.sign(p)
    pos, vel = m.pos[:, p], m.vel[:, p]
    yaw = S.mirror_yaw(m.yaw[:, p], p)
    frac = pos - base_cell(pos).float()
    f = lambda t: t.float()  # noqa: E731
    return torch.stack(
        [
            S.mirror_x(pos[:, 0], p) / S.LAST_X, (pos[:, 1] - C.LINE_Y) / 5.0, s * pos[:, 2] / 3.0,
            s * vel[:, 0] / 5.0, vel[:, 1] / 10.0, s * vel[:, 2] / 5.0,
            torch.sin(yaw), torch.cos(yaw), m.pitch[:, p] / (math.pi / 2),
            f(m.on_floor[:, p]), f(m.grounded[:, p] >= C.GROUND_TIME_TO_BUILD),
            m.health[:, p] / C.MAX_HEALTH, f(m.world.quota[:, p]) / C.PLAYER_SHARE,
            f(m.can_attack[:, p]), f(m.build_equipped[:, p]), f(m.last_build[:, p] == C.RAMP),
            f(m.kb_timer[:, p]) / C.KNOCKBACK_TIME, f(m.respawn_left[:, p]) / C.RESPAWN_DELAY, f(m.pending[:, p]),
            s * frac[:, 0], frac[:, 1], s * frac[:, 2],
        ],
        -1,
    )


def _frame(yaw: torch.Tensor):
    """Forward and right unit vectors (x, z) of a yaw (Godot: forward is -z at yaw 0)."""
    s, c = torch.sin(yaw), torch.cos(yaw)
    return (-s, -c), (c, -s)


def _opponent(m, p: int) -> torch.Tensor:
    q = 1 - p
    d = m.pos[:, q] - m.pos[:, p]
    (fx, fz), (rx, rz) = _frame(m.yaw[:, p])
    rel_f, rel_r = d[:, 0] * fx + d[:, 2] * fz, d[:, 0] * rx + d[:, 2] * rz
    horiz = torch.sqrt(rel_f * rel_f + rel_r * rel_r)
    dist = d.norm(dim=-1)
    v = m.vel[:, q]
    v_f, v_r = v[:, 0] * fx + v[:, 2] * fz, v[:, 0] * rx + v[:, 2] * rz
    aim = torch.atan2(rel_r, rel_f)  # 0 = straight ahead
    pitch_err = torch.atan2(d[:, 1], horiz.clamp(min=1e-3)) - m.pitch[:, p]
    (gx, gz), _ = _frame(m.yaw[:, q])
    their = torch.atan2(-(gx * -d[:, 2] - gz * -d[:, 0]), gx * -d[:, 0] + gz * -d[:, 2])  # 0 = they face me
    f = lambda t: t.float()  # noqa: E731
    return torch.stack(
        [
            rel_f / 10.0, rel_r / 10.0, d[:, 1] / 5.0, dist.clamp(max=20.0) / 10.0,
            v_f / 5.0, v_r / 5.0, v[:, 1] / 10.0,
            torch.sin(aim), torch.cos(aim), pitch_err / math.pi,
            torch.sin(their), torch.cos(their),
            m.health[:, q] / C.MAX_HEALTH, f(m.pending[:, q]), f(m.kb_timer[:, q]) / C.KNOCKBACK_TIME,
            f(m.world.quota[:, q]) / C.PLAYER_SHARE, f(m.can_attack[:, q]), f(m.build_equipped[:, q]),
            f(m.respawn_left[:, q]) / C.RESPAWN_DELAY, S.mirror_x(m.pos[:, q, 0], p) / S.LAST_X,
        ],
        -1,
    )


def _grid(m, p: int) -> torch.Tensor:
    w = m.world
    E = m.E
    s = int(S.sign(p))
    d = w.cell - base_cell(m.pos[:, p])[:, None, :]
    ix, iy, iz = s * d[..., 0] - GRID_X0, d[..., 1] - GRID_Y0, s * d[..., 2] - GRID_Z0
    ch = torch.where(w.kind == C.RAMP, 1 + S.mirror_rdir(w.rdir, p), 0)
    ok = (w.kind != C.EMPTY) & (ix >= 0) & (ix < GRID_X) & (iy >= 0) & (iy < GRID_Y) & (iz >= 0) & (iz < GRID_Z)
    flat = ((ch * GRID_X + ix) * GRID_Y + iy) * GRID_Z + iz
    flat = torch.where(ok, flat, GRID_SIZE)
    out = torch.zeros(E, GRID_SIZE + 1, device=m.device)
    out.scatter_(1, flat, 1.0)
    return out[:, :GRID_SIZE]


def _bridge(m, p: int) -> torch.Tensor:
    """Per line cell (in the player's attack order): is the line floor there, and
    how much else is built at that x within 2 cells of the line (in thirds, capped)."""
    w = m.world
    n = C.LINE_LENGTH
    x, y, z = w.cell[..., 0], w.cell[..., 1], w.cell[..., 2]
    used = w.kind != C.EMPTY
    on_line = used & (w.kind == C.FLOOR) & (y == C.LINE_Y) & (z == 0) & (x >= 0) & (x < n)
    other = used & ~on_line & (z.abs() <= 2) & (x >= 0) & (x < n)
    xi = x.clamp(0, n - 1)
    line = torch.zeros(m.E, n, device=m.device).scatter_add_(1, xi, on_line.float())
    extra = torch.zeros(m.E, n, device=m.device).scatter_add_(1, xi, other.float())
    out = torch.cat([line.clamp(max=1.0), (extra / 3.0).clamp(max=1.0)], 1)
    if p == 1:
        out = torch.cat([line.flip(1).clamp(max=1.0), (extra.flip(1) / 3.0).clamp(max=1.0)], 1)
    return out


def _last(last: torch.Tensor) -> torch.Tensor:
    return torch.cat([torch.nn.functional.one_hot(last[:, i], n).float() for i, n in enumerate(S.HEADS)], 1)


def observe(m, round_frac: torch.Tensor, last_action: torch.Tensor) -> torch.Tensor:
    """(E, 2, SIZE): both players' observations. last_action (E, 2, 5) long."""
    rows = []
    for p in (0, 1):
        rows.append(
            torch.cat(
                [_self(m, p), _opponent(m, p), round_frac[:, None], _bridge(m, p), _last(last_action[:, p]), _grid(m, p)],
                1,
            )
        )
    return torch.stack(rows, 1)
