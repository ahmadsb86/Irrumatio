"""The built pieces of every environment, as fixed-size tensors.

Each environment has P piece slots. A slot holds a grid cell, a kind
(EMPTY / FLOOR / RAMP), a ramp direction (index into config.AXES) and an
owner (0 = nobody, 1 / 2 = the player who built it), like BuildWorld's
registry + owners. `quota` is BuildWorld.balances: build points left per
player, PLAYER_SHARE each to start; a build costs build_cost(cell) and
breaking a player-built piece gives the breaker that cost.
"""

from dataclasses import dataclass

import torch

from . import config as C
from .consts import const


def build_cost(cells: torch.Tensor) -> torch.Tensor:
    """BuildWorld.build_cost: points for a build in each cell (..., 3): 1 for the
    line's layer and the next, then +1 every LAYERS_PER_COST layers; 1 below."""
    layer = cells[..., 1].long() - C.LINE_Y
    return torch.div(layer, C.LAYERS_PER_COST, rounding_mode="floor").clamp(min=0) + 1


@dataclass
class World:
    cell: torch.Tensor  # (E, P, 3) long
    kind: torch.Tensor  # (E, P) long
    rdir: torch.Tensor  # (E, P) long, ramps only
    owner: torch.Tensor  # (E, P) long
    seq: torch.Tensor  # (E, P) long, insertion order (the registry's iteration order)
    quota: torch.Tensor  # (E, 2) long, build points left per player
    damaged: torch.Tensor  # (E, P) bool, hit once by a light swing: the next hit breaks it

    @property
    def device(self) -> torch.device:
        return self.cell.device

    @staticmethod
    def new(envs: int, slots: int, device: torch.device, line: bool = False) -> "World":
        w = World(
            cell=torch.zeros(envs, slots, 3, dtype=torch.long, device=device),
            kind=torch.zeros(envs, slots, dtype=torch.long, device=device),
            rdir=torch.zeros(envs, slots, dtype=torch.long, device=device),
            owner=torch.zeros(envs, slots, dtype=torch.long, device=device),
            seq=torch.zeros(envs, slots, dtype=torch.long, device=device),
            quota=torch.full((envs, 2), C.PLAYER_SHARE, dtype=torch.long, device=device),
            damaged=torch.zeros(envs, slots, dtype=torch.bool, device=device),
        )
        w.line = line  # start with the old line between the spawns (replays, old tests)
        w.reset(torch.ones(envs, dtype=torch.bool, device=device))
        return w

    def reset(self, envs: torch.Tensor) -> None:
        """Back to the start (SeedLayout.pieces) in the masked environments: the
        two spawn floors, or the whole old line when self.line."""
        xs = list(range(C.LINE_LENGTH)) if self.line else [0, C.LINE_LENGTH - 1]
        n = len(xs)
        self.kind[envs] = C.EMPTY
        self.damaged[envs] = False
        self.owner[envs] = 0
        self.rdir[envs] = 0
        self.cell[envs] = 0
        line = torch.zeros(n, 3, dtype=torch.long, device=self.device)
        line[:, 0] = torch.tensor(xs, device=self.device)
        line[:, 1] = C.LINE_Y
        self.cell[envs, :n] = line
        self.seq[envs] = torch.arange(self.seq.shape[1], device=self.device)
        self.kind[envs, :n] = C.FLOOR
        self.quota[envs] = C.PLAYER_SHARE

    def find(self, cells: torch.Tensor) -> torch.Tensor:
        """Slot index holding each cell (E, 3) -> (E,), or -1."""
        hit = (self.cell == cells[:, None, :]).all(-1) & (self.kind != C.EMPTY)
        idx = torch.where(hit.any(1), hit.float().argmax(1), torch.full_like(hit[:, 0], -1, dtype=torch.long))
        return idx

    def add(self, mask: torch.Tensor, cells: torch.Tensor, kind: torch.Tensor, rdir: torch.Tensor, owner: torch.Tensor) -> torch.Tensor:
        """Adds a piece per masked env into its first free slot, unless the cell
        is taken (BuildWorld.add_piece). Returns which envs got one."""
        free = self.kind == C.EMPTY
        ok = mask & free.any(1) & (self.find(cells) < 0)
        slot = free.float().argmax(1)
        # Masked writes over every env (no data-dependent indexing, so a CUDA graph can hold it).
        hot = (torch.arange(self.kind.shape[1], device=self.device) == slot[:, None]) & ok[:, None]
        self.cell.copy_(torch.where(hot[..., None], cells[:, None, :], self.cell))
        self.kind.copy_(torch.where(hot, kind[:, None], self.kind))
        self.rdir.copy_(torch.where(hot, rdir[:, None], self.rdir))
        self.owner.copy_(torch.where(hot, owner[:, None], self.owner))
        self.damaged.copy_(self.damaged & ~hot)
        self.seq.copy_(torch.where(hot, self.seq.max(1, keepdim=True).values + 1, self.seq))
        built = ok & (owner > 0)
        who = (owner - 1)[:, None] == torch.arange(2, device=self.device)
        self.quota -= (built[:, None] & who).long() * build_cost(cells)[:, None]
        return ok

    def remove(self, mask: torch.Tensor, cells: torch.Tensor, breaker: torch.Tensor) -> torch.Tensor:
        """Removes the piece in each masked env's cell; a player-built piece
        gives the breaker (1 / 2) its cost (BuildWorld.credit_break)."""
        idx = self.find(cells)
        ok = mask & (idx >= 0)
        hot = (torch.arange(self.kind.shape[1], device=self.device) == idx[:, None]) & ok[:, None]
        credited = (hot & (self.owner > 0)).any(1)
        who = (breaker - 1)[:, None] == torch.arange(2, device=self.device)
        self.quota += (credited[:, None] & who).long() * build_cost(cells)[:, None]
        self.kind.copy_(torch.where(hot, C.EMPTY, self.kind))
        self.owner.copy_(torch.where(hot, 0, self.owner))
        self.damaged.copy_(self.damaged & ~hot)
        return ok

    def hit(self, mask: torch.Tensor, cells: torch.Tensor, heavy: torch.Tensor, breaker: torch.Tensor) -> None:
        """_server_hit_piece: a heavy hit, or a light one on a damaged piece,
        breaks it; a first light hit only damages it."""
        idx = self.find(cells)
        ok = mask & (idx >= 0)
        hot = (torch.arange(self.kind.shape[1], device=self.device) == idx[:, None]) & ok[:, None]
        was = (hot & self.damaged).any(1)
        self.damaged.copy_(self.damaged | (hot & ~(heavy | was)[:, None]))
        self.remove(ok & (heavy | was), cells, breaker)

    def centers(self) -> torch.Tensor:
        """A middle point of every piece's body (E, P, 3), for nearest-piece lookups."""
        c = self.cell.float()
        drop = torch.where(self.kind == C.RAMP, 0.55, 0.05)
        return c - torch.stack([torch.zeros_like(drop), drop, torch.zeros_like(drop)], -1)


@dataclass
class Near:
    """The K pieces nearest each body (B, K): what collision looks at."""

    cell: torch.Tensor  # (B, K, 3) float
    kind: torch.Tensor  # (B, K) long, EMPTY where unused
    axis: torch.Tensor  # (B, K, 2) float, ramp high-end direction (x, z)
    crowded: torch.Tensor | None = None  # (B,) more pieces within reach than K


_AXES = None


def axes_table(device: torch.device) -> torch.Tensor:
    global _AXES
    if _AXES is None or _AXES.device != device:
        _AXES = const(C.AXES, device)
    return _AXES


def gather_near(world: World, env_of_body: torch.Tensor, points: torch.Tensor, k: int, reach: float = C.NEAR_PHYSICS_REACH) -> Near:
    """The k pieces of each body's environment closest to `points` (B, 3).
    `crowded` flags bodies with more than k pieces within `reach` (one of
    those left out might have been touched this tick)."""
    centers = world.centers()[env_of_body]  # (B, P, 3)
    kind = world.kind[env_of_body]
    d = (centers - points[:, None, :]).square().sum(-1)
    d = torch.where(kind == C.EMPTY, torch.full_like(d, 1e9), d)
    k = min(k, d.shape[1])
    _, idx = torch.topk(d, k, dim=1, largest=False)
    cell = torch.gather(world.cell[env_of_body], 1, idx[..., None].expand(-1, -1, 3)).float()
    kind_k = torch.gather(kind, 1, idx)
    rdir = torch.gather(world.rdir[env_of_body], 1, idx)
    axis = axes_table(points.device)[rdir]
    crowded = (d <= reach * reach).sum(1) > k
    return Near(cell=cell, kind=kind_k, axis=axis, crowded=crowded)


def ordered(world: World, envs: torch.Tensor):
    """The pieces of each env in `envs` (M,), in registry order (empty slots last):
    (cell (M, P, 3), kind (M, P), rdir (M, P), slot (M, P))."""
    seq = torch.where(world.kind[envs] == C.EMPTY, torch.full_like(world.seq[envs], 1 << 40), world.seq[envs])
    order = torch.argsort(seq, dim=1)
    cell = world.cell[envs].gather(1, order[..., None].expand(-1, -1, 3))
    return cell, world.kind[envs].gather(1, order), world.rdir[envs].gather(1, order), order

def nearby_ordered(world: World, envs: torch.Tensor, points: torch.Tensor, k: int, radius: float):
    """The k pieces nearest each point (M, 3) in envs (M,), in registry order (empty
    slots last), plus whether more than k pieces lie within `radius` (then
    something that matters may have been left out). Same result as `ordered`
    for any rule that only looks at pieces within `radius`."""
    d = (world.centers()[envs] - points[:, None, :]).square().sum(-1)
    empty = world.kind[envs] == C.EMPTY
    d = torch.where(empty, torch.full_like(d, 1e9), d)
    k = min(k, d.shape[1])
    dk, idx = torch.topk(d, k, dim=1, largest=False)
    overflow = (d <= radius * radius).sum(1) > k
    seq = torch.where(dk >= 1e9, torch.full_like(idx, 1 << 40), world.seq[envs].gather(1, idx))
    order = idx.gather(1, torch.argsort(seq, dim=1))
    cell = world.cell[envs].gather(1, order[..., None].expand(-1, -1, 3))
    return cell, world.kind[envs].gather(1, order), world.rdir[envs].gather(1, order), order, overflow
