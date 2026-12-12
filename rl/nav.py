"""Pathfinding for the macro actions: a walk graph over the pieces near each player.

Each player gets a box of cells around the cell under its feet (WINDOW, world
axes, not mirrored). A cell holding a floor or a ramp is a node; edges are the
moves a body can make without jumping:
  floor -> floor beside it (same layer), or one layer down past an open edge;
  floor <-> ramp at either end (high end: the floor at c + e; low end: the
  floor at c - e - up), ramp <-> the ramp continuing it (c +- (e + up)).
Breadth-first search over these edges gives step counts from the player (which
spots it can walk to) and to a target (which way to walk next). Everything is
batched over B = envs * 2 players with shifts of boolean grids.
"""

import torch
import torch.nn.functional as F

from sim import config as C

HALF_X, HALF_Y, HALF_Z = 6, 3, 3
NX, NY, NZ = 2 * HALF_X + 1, 2 * HALF_Y + 1, 2 * HALF_Z + 1
STEPS = 24  # BFS rounds: longer paths than this count as unreachable
FAR = 255
FEET_DROP = 0.5
AXES = C.AXES  # ramp directions (dx, dz)


def shift(t: torch.Tensor, dx: int, dy: int, dz: int) -> torch.Tensor:
    """out[x, y, z] = t[x - dx, y - dy, z - dz] over the last three dims, zero outside."""
    p = F.pad(t, (max(dz, 0), max(-dz, 0), max(dy, 0), max(-dy, 0), max(dx, 0), max(-dx, 0)))
    X, Y, Z = t.shape[-3:]
    x0, y0, z0 = max(-dx, 0), max(-dy, 0), max(-dz, 0)
    return p[..., x0 : x0 + X, y0 : y0 + Y, z0 : z0 + Z]


def base_cell(pos: torch.Tensor) -> torch.Tensor:
    return (pos - torch.tensor([0.0, FEET_DROP, 0.0], device=pos.device)).round().long()


class Grid:
    """The pieces around each player (B = E * 2): floor (B, X, Y, Z) bool, ramp
    (B, 4, X, Y, Z) bool per direction, and the window origin (B, 3), the world
    cell of window index (0, 0, 0)."""

    def __init__(self, world, pos: torch.Tensor):
        E = pos.shape[0]
        dev = pos.device
        centre = base_cell(pos).reshape(E * 2, 3)
        self.origin = centre - torch.tensor([HALF_X, HALF_Y, HALF_Z], device=dev)
        self.B = E * 2
        cell = world.cell.repeat_interleave(2, 0)  # (B, P, 3)
        kind = world.kind.repeat_interleave(2, 0)
        rdir = world.rdir.repeat_interleave(2, 0)
        d = cell - self.origin[:, None, :]
        ok = (kind != C.EMPTY) & (d[..., 0] >= 0) & (d[..., 0] < NX) & (d[..., 1] >= 0) & (d[..., 1] < NY)
        ok &= (d[..., 2] >= 0) & (d[..., 2] < NZ)
        ch = torch.where(kind == C.RAMP, 1 + rdir, 0)  # 0 floor, 1..4 ramp direction
        size = NX * NY * NZ
        flat = ch * size + (d[..., 0] * NY + d[..., 1]) * NZ + d[..., 2]
        flat = torch.where(ok, flat, 5 * size)
        g = torch.zeros(self.B, 5 * size + 1, dtype=torch.bool, device=dev)
        g.scatter_(1, flat, True)
        g = g[:, : 5 * size].view(self.B, 5, NX, NY, NZ)
        self.ramp = g[:, 1:]
        self.any = g[:, 0] | self.ramp.any(1)
        # A ramp in the cell above a floor fills the space a body would stand in
        # (its wedge rises from that floor's level), so that floor is no node.
        self.floor = g[:, 0] & ~shift(self.ramp.any(1), 0, -1, 0)

    def index(self, cells: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
        """Window index (B, 3) of world cells (B, 3), and whether it is inside."""
        i = cells - self.origin
        inside = (i >= 0).all(-1) & (i[:, 0] < NX) & (i[:, 1] < NY) & (i[:, 2] < NZ)
        return i.clamp(min=0).minimum(torch.tensor([NX - 1, NY - 1, NZ - 1], device=i.device)), inside

    def at(self, grid: torch.Tensor, idx: torch.Tensor) -> torch.Tensor:
        """grid (B, X, Y, Z) read at idx (B, 3)."""
        b = torch.arange(self.B, device=idx.device)
        return grid[b, idx[:, 0], idx[:, 1], idx[:, 2]]

    def node_of(self, pos: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
        """The node a body stands on (B, 3 window index) and whether there is one:
        the piece in the cell under its feet, or a ramp in the cell above that
        (on a ramp's low half the feet round down a layer)."""
        idx, inside = self.index(base_cell(pos.reshape(-1, 3)))
        here = self.at(self.any, idx) & inside
        up = idx + torch.tensor([0, 1, 0], device=idx.device)
        up_in = up[:, 1] < NY
        up = up.minimum(torch.tensor([NX - 1, NY - 1, NZ - 1], device=idx.device))
        ramp_up = self.at(self.ramp.any(1), up) & up_in & inside & ~here
        node = torch.where(ramp_up[:, None], up, idx)
        return node, here | ramp_up

    def expand(self, reach: torch.Tensor, forward: bool = True) -> torch.Tensor:
        """Nodes one move from `reach` (forward), or one move to it (backward)."""
        Fl, R = self.floor, self.ramp
        out = torch.zeros_like(reach)
        rf = reach & Fl
        for dx, dz in AXES:
            out |= shift(rf, dx, 0, dz) & Fl
            # A drop past an open edge goes one way only.
            if forward:
                out |= shift(rf & ~shift(self.any, -dx, 0, -dz), dx, -1, dz) & Fl
            else:
                out |= shift(rf, -dx, 1, -dz) & Fl & ~shift(self.any, -dx, 0, -dz)
        for r, (ex, ez) in enumerate(AXES):
            rr = reach & R[:, r]
            out |= shift(rf, -ex, 0, -ez) & R[:, r]  # floor at the high end -> ramp
            out |= shift(rf, ex, 1, ez) & R[:, r]  # floor at the low end -> ramp
            out |= shift(rr, ex, 0, ez) & Fl
            out |= shift(rr, -ex, -1, -ez) & Fl
            out |= shift(rr, ex, 1, ez) & R[:, r]
            out |= shift(rr, -ex, -1, -ez) & R[:, r]
        return out

    def distances(self, start: torch.Tensor, forward: bool = True) -> torch.Tensor:
        """Moves from `start` (B, X, Y, Z) bool to every node (uint8, FAR = none);
        backward: moves from every node to `start`."""
        dist = torch.full(start.shape, FAR, dtype=torch.uint8, device=start.device)
        dist[start] = 0
        seen, front = start.clone(), start
        for i in range(1, STEPS + 1):
            front = self.expand(front, forward) & ~seen
            if not bool(front.any()):
                break
            dist[front] = i
            seen |= front
        return dist

    def one_hot(self, idx: torch.Tensor, valid: torch.Tensor) -> torch.Tensor:
        g = torch.zeros(self.B, NX, NY, NZ, dtype=torch.bool, device=idx.device)
        b = torch.arange(self.B, device=idx.device)
        g[b, idx[:, 0], idx[:, 1], idx[:, 2]] = valid
        return g

    def centre(self, idx: torch.Tensor) -> torch.Tensor:
        """World position (B, 3) a body stands at on node idx: the cell's xz,
        at standing height (a ramp's middle is half a layer lower)."""
        cell = (idx + self.origin).float()
        ramp = self.at(self.ramp.any(1), idx)
        y = cell[:, 1] + FEET_DROP - torch.where(ramp, 0.5, 0.0)
        return torch.stack([cell[:, 0], y, cell[:, 2]], -1)
