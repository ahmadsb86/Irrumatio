"""Goals of the break and build options (macro.Planner's mixin): which node to
stand on, which cell to break or build, and whether that's possible now.
"""

import torch

from sim import config as C
from sim.world import build_cost

from . import nav as N
from .options import BREAK, BREAK_SEARCH, BUILD, DIRS


class GoalsMixin:
    def _near(self, info, cell_idx: torch.Tensor, ok: torch.Tensor):
        """A reachable node next to a piece (within one cell across, one layer up or
        down, not the piece itself): the closest one, to stand on while breaking it."""
        g = info["grid"]
        c = g.one_hot(cell_idx, ok)
        near = torch.zeros_like(c)
        for dx in (-1, 0, 1):
            for dz in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    if dx or dz:
                        near |= N.shift(c, dx, dy, dz)
        idx, found = self._closest_reachable(info, near & g.any)
        return idx, found & ok

    def _break_goals(self, m, info, out) -> None:
        g, s = info["grid"], self._sign(info)
        B = g.B
        world_cell = lambda idx: idx + g.origin  # noqa: E731
        spawn_x = torch.tensor([0, C.LINE_LENGTH - 1], device=self.dev)

        def breakable(idx, ok):
            c = world_cell(idx)
            spawn = (c[:, 1] == C.LINE_Y) & (c[:, 2] == 0) & ((c[:, 0] == spawn_x[0]) | (c[:, 0] == spawn_x[1]))
            return ok & g.at(g.any, idx) & ~spawn

        targets = []
        targets.append((info["opp_node"], breakable(info["opp_node"], info["opp_on"])))
        # The first bridge floor ahead of me within a few cells.
        my = info["node"]
        line_y = C.LINE_Y - g.origin[:, 1]
        line_z = -g.origin[:, 2]
        found_idx, found = my.clone(), torch.zeros(B, dtype=torch.bool, device=self.dev)
        for k in range(BREAK_SEARCH, 0, -1):
            cand = torch.stack([my[:, 0] + k * s, line_y, line_z], -1)
            cidx, cin = g.index(cand + g.origin)
            ok = cin & breakable(cidx, cin) & g.at(g.floor, cidx)
            found_idx = torch.where(ok[:, None], cidx, found_idx)
            found |= ok
        targets.append((found_idx, found & info["on"]))
        # Their nearest build: pieces owned by the opponent, in the window.
        w = m.world
        owner = w.owner.repeat_interleave(2, 0)
        mine = (owner == (2 - info["sides"])[:, None]) & (w.kind.repeat_interleave(2, 0) != C.EMPTY)
        cells = w.cell.repeat_interleave(2, 0)
        d = (cells.float() - m.pos.reshape(B, 1, 3)).norm(dim=-1)
        d = torch.where(mine, d, 1e9)
        j = d.argmin(1)
        cidx, cin = g.index(cells[torch.arange(B, device=self.dev), j])
        targets.append((cidx, cin & (d.min(1).values < 1e8)))
        info["break_cells"] = []
        for k, (cidx, ok) in enumerate(targets):
            ok = breakable(cidx, ok)
            goal, gok = self._near(info, cidx, ok)
            out[BREAK + k] = (goal, gok)
            info["break_cells"].append(cidx)

    def _build_goals(self, m, info, out) -> None:
        g, s = info["grid"], self._sign(info)
        my = info["node"]
        on_ramp = g.at(g.ramp.any(1), my) & info["on"]
        rdir = torch.zeros(g.B, dtype=torch.long, device=self.dev)
        for r in range(4):
            rdir = torch.where(g.at(g.ramp[:, r], my), r, rdir)
        axes = torch.tensor(C.AXES, device=self.dev)
        e = axes[rdir]  # (B, 2) world ramp direction
        quota = m.world.quota.reshape(-1)
        up = torch.tensor([0, 1, 0], device=self.dev)
        info["build_cells"], info["build_points"] = [], []
        for kind in (C.FLOOR, C.RAMP):
            for k, (dx, dz) in enumerate(DIRS):
                d = torch.stack([dx * s, torch.zeros_like(s), dz * s], -1)  # world direction
                along = on_ramp & (d[:, 0] == e[:, 0]) & (d[:, 2] == e[:, 1])
                back = on_ramp & (d[:, 0] == -e[:, 0]) & (d[:, 2] == -e[:, 1])
                if kind == C.FLOOR:
                    cell = torch.where(back[:, None], my + d - up, my + d)
                    ok = ~on_ramp | along | back
                    point_y = 0.0  # floor top: the cell's own height
                else:
                    cell = my + d + up
                    ok = ~on_ramp | along
                    point_y = -0.5  # a ramp's slope middle
                world = cell + g.origin
                cidx, cin = g.index(world)
                ok = ok & info["on"] & cin & ~g.at(g.any, cidx) & (build_cost(world) <= quota)
                idx = (kind == C.RAMP) * 4 + k
                out[BUILD + idx] = (my, ok)
                info["build_cells"].append(world)
                info["build_points"].append(world.float() + torch.tensor([0.0, point_y, 0.0], device=self.dev))
