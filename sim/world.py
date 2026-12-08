"""The built pieces of every environment, as fixed-size tensors.

Each environment has P piece slots. A slot holds a grid cell, a kind
(EMPTY / FLOOR / RAMP), a ramp direction (index into config.AXES) and an
owner (0 = nobody, 1 / 2 = the player who built it), like BuildWorld's
registry + owners. Build slots left per player mirror BuildWorld.balances.
"""

from dataclasses import dataclass

import torch

from . import config as C


@dataclass
class World:
    cell: torch.Tensor  # (E, P, 3) long
    kind: torch.Tensor  # (E, P) long
    rdir: torch.Tensor  # (E, P) long, ramps only
    owner: torch.Tensor  # (E, P) long
    seq: torch.Tensor  # (E, P) long, insertion order (the registry's iteration order)
    quota: torch.Tensor  # (E, 2) long, build slots left per player

    @property
    def device(self) -> torch.device:
        return self.cell.device

    @staticmethod
    def new(envs: int, slots: int, device: torch.device) -> "World":
        w = World(
            cell=torch.zeros(envs, slots, 3, dtype=torch.long, device=device),
            kind=torch.zeros(envs, slots, dtype=torch.long, device=device),
            rdir=torch.zeros(envs, slots, dtype=torch.long, device=device),
            owner=torch.zeros(envs, slots, dtype=torch.long, device=device),
            seq=torch.zeros(envs, slots, dtype=torch.long, device=device),
            quota=torch.full((envs, 2), C.BUILD_QUOTA, dtype=torch.long, device=device),
        )
        w.reset(torch.ones(envs, dtype=torch.bool, device=device))
        return w

    def reset(self, envs: torch.Tensor) -> None:
        """Back to the starting line (SeedLayout) in the masked environments."""
        n = C.LINE_LENGTH
        self.kind[envs] = C.EMPTY
        self.owner[envs] = 0
        self.rdir[envs] = 0
        self.cell[envs] = 0
        line = torch.zeros(n, 3, dtype=torch.long, device=self.device)
        line[:, 0] = torch.arange(n, device=self.device)
        line[:, 1] = C.LINE_Y
        self.cell[envs, :n] = line
        self.seq[envs] = torch.arange(self.seq.shape[1], device=self.device)
        self.kind[envs, :n] = C.FLOOR
        self.quota[envs] = C.BUILD_QUOTA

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
        e = torch.nonzero(ok).squeeze(1)
        s = slot[e]
        self.cell[e, s] = cells[e]
        self.kind[e, s] = kind[e]
        self.rdir[e, s] = rdir[e]
        self.owner[e, s] = owner[e]
        self.seq[e, s] = self.seq[e].max(1).values + 1
        built = ok & (owner > 0)
        pi = (owner - 1).clamp(min=0)
        self.quota[built, pi[built]] -= 1
        return ok

    def remove(self, mask: torch.Tensor, cells: torch.Tensor, breaker: torch.Tensor) -> torch.Tensor:
        """Removes the piece in each masked env's cell; a player-built piece
        gives the breaker (1 / 2) a slot (BuildWorld.credit_break)."""
        idx = self.find(cells)
        ok = mask & (idx >= 0)
        e = torch.nonzero(ok).squeeze(1)
        s = idx[e]
        credited = self.owner[e, s] > 0
        b = breaker[e] - 1
        self.quota[e[credited], b[credited]] += 1
        self.kind[e, s] = C.EMPTY
        self.owner[e, s] = 0
        return ok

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


_AXES = None


def axes_table(device: torch.device) -> torch.Tensor:
    global _AXES
    if _AXES is None or _AXES.device != device:
        _AXES = torch.tensor(C.AXES, dtype=torch.float32, device=device)
    return _AXES


def gather_near(world: World, env_of_body: torch.Tensor, points: torch.Tensor, k: int) -> Near:
    """The k pieces of each body's environment closest to `points` (B, 3)."""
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
    return Near(cell=cell, kind=kind_k, axis=axis)


def ordered(world: World, envs: torch.Tensor):
    """The pieces of each env in `envs` (M,), in registry order (empty slots last):
    (cell (M, P, 3), kind (M, P), rdir (M, P), slot (M, P))."""
    seq = torch.where(world.kind[envs] == C.EMPTY, torch.full_like(world.seq[envs], 1 << 40), world.seq[envs])
    order = torch.argsort(seq, dim=1)
    cell = world.cell[envs].gather(1, order[..., None].expand(-1, -1, 3))
    return cell, world.kind[envs].gather(1, order), world.rdir[envs].gather(1, order), order