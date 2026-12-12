"""Goals of the break and build options (macro.Planner's mixin): which node to
stand on, which cell to break or build, and whether that's possible now.
"""

import torch

from sim import config as C
from sim.world import build_cost

from . import nav as N
from .options import AROUND, ATTACK, BREAK, BREAK_SEARCH, BUILD, CHASE, DIRS, PUSH, RETREAT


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

    def _advance_goals(self, m, info, out, opp_pos: torch.Tensor) -> None:
        """PUSH (toward their spawn), CHASE (toward the opponent) and RETREAT
        (toward my spawn). Each walks to the reachable node furthest that way (the
        frontier: ties go to fewer moves, then window order). Standing on the
        frontier, it acts on the cell beyond it: break a ramp above that cell or a
        piece in it (a wall), or build a floor there (a gap). AROUND does the same along
        a side lane (below). adv_act per option:
        0 walk to the frontier, 1 break adv_cell, 2 build a floor at adv_cell."""
        g, s = info["grid"], self._sign(info)
        B, dev = g.B, self.dev
        my_x = m.pos.reshape(B, 3)[:, 0]
        to_opp = opp_pos[:, 0] - my_x
        chase_dir = torch.where(to_opp > 0.5, 1, torch.where(to_opp < -0.5, -1, 0))
        reach = info["from_me"] < N.FAR
        xs = torch.arange(N.NX, device=dev)[None, :, None, None]
        quota = m.world.quota.reshape(-1)
        node, on = info["node"], info["on"]
        my_rdir = torch.full((B,), -1, dtype=torch.long, device=dev)
        for r in range(4):
            my_rdir = torch.where(g.at(g.ramp[:, r], node), r, my_rdir)
        info["adv_act"], info["adv_cell"] = [], []
        attack_ok = out[ATTACK][1]
        info["chase_attack"] = attack_ok
        zero = torch.zeros_like(s)
        for opt, d in ((PUSH, s), (CHASE, chase_dir), (RETREAT, -s)):
            score = torch.where(reach, d[:, None, None, None] * xs * 64 - info["from_me"].long(), -(10**6))
            front = self._argmax_cell(score)
            step = torch.stack([d, zero, zero], -1)
            act, cell, at_front = self._front_act(g, node, on, front, step, quota, my_rdir)
            ok = on & (d != 0) & (~at_front | (act > 0))
            if opt == CHASE:
                ok = ok | attack_ok
            out[opt] = (front, ok)
            info["adv_act"].append(act)
            info["adv_cell"].append(cell)
        # AROUND: PUSH along a side lane. Its frontier is the furthest reachable node in
        # the lane; with none yet, it builds the lane's first floor beside me.
        my_z = m.pos.reshape(B, 3)[:, 2]
        away = torch.where(my_z < opp_pos[:, 2] - 0.05, -1, 1)  # the lane on my side of them (level: +z)
        lz = torch.arange(N.NZ, device=dev)[None, None, None, :] + g.origin[:, 2, None, None, None]
        best, has = [], []
        for lane in (away, -away):
            sc = torch.where(reach & (lz == lane[:, None, None, None]), s[:, None, None, None] * xs * 64 - info["from_me"].long(), -(10**6))
            best.append(sc)
            has.append(sc.flatten(1).amax(1) > -(10**5))
        other = has[1] & ~has[0]
        lane = torch.where(other, -away, away)
        found = has[0] | has[1]
        front = torch.where(found[:, None], self._argmax_cell(torch.where(other[:, None, None, None], best[1], best[0])), node)
        step = torch.where(found[:, None], torch.stack([s, zero, zero], -1), torch.stack([zero, zero, lane], -1))
        act, cell, at_front = self._front_act(g, node, on, front, step, quota, my_rdir)
        out[AROUND] = (front, on & (~at_front | (act > 0)))
        info["adv_act"].append(act)
        info["adv_cell"].append(cell)

    @staticmethod
    def _argmax_cell(score: torch.Tensor) -> torch.Tensor:
        best = score.flatten(1).argmax(1)
        return torch.stack([best // (N.NY * N.NZ), (best // N.NZ) % N.NY, best % N.NZ], -1)

    @staticmethod
    def _front_act(g, node, on, front, step, quota, my_rdir):
        """Standing on the frontier, what to do with the cell one step on (world
        cell a): 1 break the ramp above it or the piece in it, 2 build a floor in it."""
        dev = node.device
        up = torch.tensor([0, 1, 0], device=dev)
        axes = torch.tensor(C.AXES, device=dev)
        at_front = (front == node).all(-1) & on & (step != 0).any(-1)
        a = node + g.origin + step
        a_up = a + up
        ai, a_in = g.index(a)
        ui, u_in = g.index(a_up)
        in_arena = (a[:, 0] >= 0) & (a[:, 0] < C.LINE_LENGTH)
        # From a ramp, only its high end leads on (the floor beyond it, same layer).
        rd = axes[my_rdir.clamp(min=0)]
        ramp_ok = (my_rdir < 0) | ((rd[:, 0] == step[:, 0]) & (rd[:, 1] == step[:, 2]))
        spawn_cell = lambda c: (c[:, 1] == C.LINE_Y) & (c[:, 2] == 0) & ((c[:, 0] == 0) | (c[:, 0] == C.LINE_LENGTH - 1))  # noqa: E731
        wall = u_in & g.at(g.ramp.any(1), ui) & ~spawn_cell(a_up)
        block = a_in & g.at(g.any, ai) & ~spawn_cell(a) & ~wall
        line = (a[:, 1] == C.LINE_Y) & (a[:, 2] == 0) & in_arena
        gap = a_in & ~g.at(g.any, ai) & ~wall & (line | (build_cost(a) <= quota))
        act = torch.where(wall | block, 1, torch.where(gap, 2, 0))
        act = torch.where(at_front & in_arena & ramp_ok, act, 0)
        cell = torch.where(wall[:, None], a_up, a)
        return act, cell, at_front
