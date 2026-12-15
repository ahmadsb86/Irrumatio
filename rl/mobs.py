"""What a macro player sees, in its own mirrored frame (spaces.py).

Builds are always known in full; the opponent only as far as the player can
see it (sim/sight.py): its position, velocity and facing are where it was
last seen, with how long ago, and whether it is in sight right now.

Layout: [FLAT_SIZE | GRID_SIZE | ARENA_SIZE | COUNT]:
  flat:  itself (obs.py's 22 values + held item, stun, grenades, charging),
         the opponent as last seen, the round clock, the bridge, the last
         option's kind;
  grid:  the 9 x 5 x 5 cells around its feet, 7 channels: floor, a ramp per
         (mirrored) direction, damaged (one light hit), smoke;
  arena: every cell of the arena box (ARENA_X x ARENA_Z x ARENA_Y, any piece),
         then each arena column's smoke;
  mask:  the option mask (macro.COUNT values, 1 = allowed); its grid-spot part
         doubles as a "can walk there" grid channel.
The game's bot builds the same from its own senses (ai/ai_macro_obs.gd).
"""

import math

import torch

from sim import config as C

from . import macro as M
from . import obs as O
from . import spaces as S

SELF_EXTRA = 9  # item one-hot (4), stun, heavy stun, smoke left, impulse left, charging
OPP_SIZE = 21  # no held item or grenade counts: a client can't see those of another player
LAST_SIZE = len(M.CATEGORIES)
FLAT_SIZE = O.SELF_SIZE + SELF_EXTRA + OPP_SIZE + O.CLOCK_SIZE + O.BRIDGE_SIZE + LAST_SIZE
GRID_CH = 7
GRID_N = O.GRID_X * O.GRID_Y * O.GRID_Z
GRID_SIZE = GRID_CH * GRID_N
ARENA_X0, ARENA_X = -2, 28  # mirrored x -2..25
ARENA_Z0, ARENA_Z = -4, 9  # mirrored z -4..4
ARENA_Y0, ARENA_Y = -3, 8  # y -3..4
ARENA_CELLS = ARENA_X * ARENA_Z * ARENA_Y
ARENA_SIZE = ARENA_CELLS + ARENA_X * ARENA_Z
SIZE = FLAT_SIZE + GRID_SIZE + ARENA_SIZE + M.COUNT
AGE_SCALE = 6.0  # seconds: "seen this long ago" reads 1 from here on


def _self_extra(m, p: int) -> torch.Tensor:
    f = lambda t: t.float()  # noqa: E731
    item = torch.nn.functional.one_hot(m.item[:, p].clamp(0, 3), 4).float()
    rest = torch.stack(
        [
            f(m.stun_left[:, p]) / C.STUN_TIME, f((m.stun_left[:, p] > 0) & m.stun_heavy[:, p]),
            f(m.smoke_left[:, p]) / C.SMOKE_PER_LIFE, f(m.impulse_left[:, p]) / C.IMPULSE_PER_LIFE,
            f(m.charge_time[:, p] >= 0),
        ],
        -1,
    )
    return torch.cat([item, rest], 1)


def _opponent(m, p: int, mem) -> torch.Tensor:
    """The opponent as player p last saw it (mem: sim/sight.py Memory)."""
    q = 1 - p
    d = mem.pos[:, p] - m.pos[:, p]
    (fx, fz), (rx, rz) = O._frame(m.yaw[:, p])
    rel_f, rel_r = d[:, 0] * fx + d[:, 2] * fz, d[:, 0] * rx + d[:, 2] * rz
    horiz = torch.sqrt(rel_f * rel_f + rel_r * rel_r)
    dist = d.norm(dim=-1)
    v = mem.vel[:, p]
    v_f, v_r = v[:, 0] * fx + v[:, 2] * fz, v[:, 0] * rx + v[:, 2] * rz
    aim = torch.atan2(rel_r, rel_f)
    pitch_err = torch.atan2(d[:, 1], horiz.clamp(min=1e-3)) - m.pitch[:, p]
    (gx, gz), _ = O._frame(mem.yaw[:, p])
    their = torch.atan2(-(gx * -d[:, 2] - gz * -d[:, 0]), gx * -d[:, 0] + gz * -d[:, 2])
    seen = mem.seen[:, p].float()
    f = lambda t: t.float()  # noqa: E731
    stunned = m.stun_left[:, q] > 0
    vals = torch.stack(
        [
            rel_f / 10.0, rel_r / 10.0, d[:, 1] / 5.0, dist.clamp(max=20.0) / 10.0,
            v_f / 5.0, v_r / 5.0, v[:, 1] / 10.0,
            torch.sin(aim), torch.cos(aim), pitch_err / math.pi,
            torch.sin(their), torch.cos(their),
            m.health[:, q] / C.MAX_HEALTH, f(m.pending[:, q]), f(m.world.quota[:, q]) / C.PLAYER_SHARE,
            f(m.respawn_left[:, q]) / C.RESPAWN_DELAY, S.mirror_x(mem.pos[:, p, 0], p) / S.LAST_X,
            seen, (mem.age[:, p] / AGE_SCALE).clamp(max=1.0),
            f(m.stun_left[:, q]) / C.STUN_TIME, f(stunned & m.stun_heavy[:, q]),
        ],
        -1,
    )
    return vals


def cloud_cover(m, cells: torch.Tensor) -> torch.Tensor:
    """(E, N) bool: is each cell (E, N, 3) long inside a live smoke cloud?"""
    half = C.CLOUD_HALF_CELLS
    d = cells[:, :, None, :] - m.cloud_base[:, None, :, :]  # (E, N, K, 3)
    inside = (d[..., 0].abs() <= half) & (d[..., 2].abs() <= half) & (d[..., 1] >= 0) & (d[..., 1] < C.CLOUD_LAYERS)
    return (inside & m.cloud_on[:, None, :]).any(-1)


def _grid_offsets(p: int, device) -> torch.Tensor:
    """(GRID_N, 3) world offset from the feet cell of each grid cell, in grid order."""
    s = int(S.sign(p))
    gx, gy, gz = torch.meshgrid(torch.arange(O.GRID_X), torch.arange(O.GRID_Y), torch.arange(O.GRID_Z), indexing="ij")
    return torch.stack([s * (gx + O.GRID_X0), gy + O.GRID_Y0, s * (gz + O.GRID_Z0)], -1).reshape(-1, 3).to(device)


def _grid(m, p: int) -> torch.Tensor:
    """obs.py's piece grid plus damaged and smoke channels."""
    w, E = m.world, m.E
    s = int(S.sign(p))
    base = O.base_cell(m.pos[:, p])
    d = w.cell - base[:, None, :]
    ix, iy, iz = s * d[..., 0] - O.GRID_X0, d[..., 1] - O.GRID_Y0, s * d[..., 2] - O.GRID_Z0
    ok = (w.kind != C.EMPTY) & (ix >= 0) & (ix < O.GRID_X) & (iy >= 0) & (iy < O.GRID_Y) & (iz >= 0) & (iz < O.GRID_Z)
    pos = (ix * O.GRID_Y + iy) * O.GRID_Z + iz
    ch = torch.where(w.kind == C.RAMP, 1 + S.mirror_rdir(w.rdir, p), 0)
    out = torch.zeros(E, GRID_SIZE + 1, device=m.device)
    out.scatter_(1, torch.where(ok, ch * GRID_N + pos, GRID_SIZE), 1.0)
    out.scatter_(1, torch.where(ok & w.damaged, 5 * GRID_N + pos, GRID_SIZE), 1.0)
    smoke = cloud_cover(m, base[:, None, :] + _grid_offsets(p, m.device)[None])
    out[:, 6 * GRID_N : 7 * GRID_N] = smoke.float()
    return out[:, :GRID_SIZE]


def _arena(m, p: int) -> torch.Tensor:
    """Every piece in the arena box (any kind), and the smoke over each column."""
    w, E, dev = m.world, m.E, m.device
    s = int(S.sign(p))
    mx = lambda x: x if p == 0 else C.LINE_LENGTH - 1 - x  # noqa: E731
    ix, iy, iz = mx(w.cell[..., 0]) - ARENA_X0, w.cell[..., 1] - ARENA_Y0, s * w.cell[..., 2] - ARENA_Z0
    ok = (w.kind != C.EMPTY) & (ix >= 0) & (ix < ARENA_X) & (iy >= 0) & (iy < ARENA_Y) & (iz >= 0) & (iz < ARENA_Z)
    flat = torch.where(ok, (ix * ARENA_Z + iz) * ARENA_Y + iy, ARENA_SIZE)
    out = torch.zeros(E, ARENA_SIZE + 1, device=dev)
    out.scatter_(1, flat, 1.0)
    half = C.CLOUD_HALF_CELLS
    cx, cz = mx(m.cloud_base[..., 0]), s * m.cloud_base[..., 2]
    gx = torch.arange(ARENA_X, device=dev) + ARENA_X0
    gz = torch.arange(ARENA_Z, device=dev) + ARENA_Z0
    in_x = (gx[None, None, :] - cx[..., None]).abs() <= half  # (E, K, X)
    in_z = (gz[None, None, :] - cz[..., None]).abs() <= half  # (E, K, Z)
    cover = (in_x[..., :, None] & in_z[..., None, :] & m.cloud_on[..., None, None]).any(1)  # (E, X, Z)
    out[:, ARENA_CELLS:ARENA_SIZE] = cover.reshape(E, -1).float()
    return out[:, :ARENA_SIZE]


def observe(m, round_frac: torch.Tensor, last_option: torch.Tensor, info: dict, mem) -> torch.Tensor:
    rows = []
    mask = info["mask"].float()
    for p in (0, 1):
        last = torch.nn.functional.one_hot(M.category(last_option[:, p]), LAST_SIZE).float()
        parts = [O._self(m, p), _self_extra(m, p), _opponent(m, p, mem), round_frac[:, None], O._bridge(m, p), last]
        rows.append(torch.cat(parts + [_grid(m, p), _arena(m, p), mask[:, p]], 1))
    return torch.stack(rows, 1)


def split(x: torch.Tensor):
    """(flat + the non-grid-spot mask, grid + the grid-spot mask channel, arena, mask bool)."""
    flat = x[:, :FLAT_SIZE]
    grid = x[:, FLAT_SIZE : FLAT_SIZE + GRID_SIZE]
    arena = x[:, FLAT_SIZE + GRID_SIZE : FLAT_SIZE + GRID_SIZE + ARENA_SIZE]
    mask = x[:, FLAT_SIZE + GRID_SIZE + ARENA_SIZE :]
    spots = mask[:, M.GOTO : M.GOTO + M.GOTO_N : M.SPOTS]  # one per cell: can walk there
    extra = torch.cat([mask[:, : M.GOTO], mask[:, M.GOTO + M.GOTO_N :]], 1)
    return torch.cat([flat, extra], 1), torch.cat([grid, spots], 1), arena, mask > 0.5
