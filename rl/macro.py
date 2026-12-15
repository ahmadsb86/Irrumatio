"""The macro options the bot picks from, which ones it may pick now (the mask),
and the plan each one turns into. rl/pilot.py carries a plan out tick by tick.

Options, in one list (a single masked choice), all in the player's mirrored
frame (+x is toward the opponent's spawn, see spaces.py):
  WAIT                       stand still, face the opponent
  NUDGE  x 18                one raw step (none + 8 directions) x (no jump, jump)
  GOTO   x 225               walk to a spot of the 9 x 5 x 5 grid obs.py shows
  PUSH                       toward their spawn: walk as far as the graph goes, then break
                             the piece in the way or build a floor over the gap
  CHASE                      attack them if they can be reached, else head their way like PUSH
  RETREAT                    back toward my own spawn, like PUSH
  ATTACK x 3                 hit them: from where it stands, from their left, their right
  BREAK  x 3                 the piece under them, the piece in the way ahead, their nearest build
  BUILD  x 8                 a floor / ramp beside its spot, toward +x, -x, +z, -z
  SUICIDE                    walk off the nearest open edge
  HEAVY                      a heavy swing at them (like ATTACK straight)
  SMOKE                      drop a smoke on my own cell
  SMOKE_AT, IMPULSE_AT       throw a smoke / an impulse grenade at them (pilot.py aims,
                             charges and lets go inside the decision)
Breaking uses heavy swings (one hit breaks a piece; a light one needs two).
The opponent is where the player last saw it (sim/sight.py Memory), not
where it really is: info["opp_pos"] / info["opp_seen"].
A grid spot is a cell and one of SPOTS points on it (centre, or near an edge).
Walking only uses nav.py's walk graph, so a plan never steps off an edge.
"""

import math
from dataclasses import dataclass

import torch

from sim import config as C
from sim.combat import camera_pos
from sim.match import ATTACK as ATTACK_BIT, EQUIP_BAT, EQUIP_IMPULSE, EQUIP_SMOKE, FLOOR_KEY, HEAVY as HEAVY_BIT, RAMP_KEY

from . import nav as N
from . import obs as O
from . import spaces as S

from .macro_goals import GoalsMixin
from .options import (  # noqa: F401  (re-exported: other modules read them as macro.X)
    ADVANCE, AROUND, ATTACK, BREAK, BREAK_SEARCH, BUILD, CAT_ATTACK, CAT_BREAK, CAT_BUILD, CAT_CHASE, CAT_GOTO, CAT_HEAVY,
    CAT_IMPULSE_AT, CAT_NUDGE, CAT_SMOKE, CAT_SMOKE_AT, CAT_WAIT, CATEGORIES, CELLS, CHASE, COUNT, DECISION_TICKS, DIRS,
    EXTRA, GOTO, GOTO_N, HEAVY, IMPULSE_AT, NAMES, NUDGE, OPP_NEAR, PUSH, RETREAT, SMOKE, SMOKE_AT, SPOT_OFF, SPOTS,
    SUICIDE, THROW_DROP, THROW_MAX, THROW_MIN, THROW_PITCH, WAIT, category,
)

BREAK_PRESS = EQUIP_BAT | HEAVY_BIT  # one heavy hit breaks a piece
MAX_HOLD = DECISION_TICKS - 4  # charge ticks a throw may take, leaving time to aim first


def _grid_to_window(p: int, device) -> torch.Tensor:
    """(225, 3) window index of each obs grid cell, for player p (mirror applied)."""
    s = int(S.sign(p))
    ix, iy, iz = torch.meshgrid(torch.arange(O.GRID_X), torch.arange(O.GRID_Y), torch.arange(O.GRID_Z), indexing="ij")
    dx, dy, dz = s * (ix + O.GRID_X0), iy + O.GRID_Y0, s * (iz + O.GRID_Z0)
    return torch.stack([dx + N.HALF_X, dy + N.HALF_Y, dz + N.HALF_Z], -1).reshape(-1, 3).to(device)


@dataclass
class Plan:
    """What a player does this decision (B = envs * 2 rows)."""

    goal: torch.Tensor  # (B, 3) window node to walk to
    offset: torch.Tensor  # (B, 3) where on the goal node to stop, from its centre
    walk: torch.Tensor  # (B,) bool: follow the path to goal
    to_goal: torch.Tensor  # (B, X, Y, Z) uint8 moves left to goal
    aim: torch.Tensor  # (B,) 0 face the path, 1 face the opponent, 2 aim at `point`, 3 attack the opponent
    point: torch.Tensor  # (B, 3) world point to aim at
    press: torch.Tensor  # (B,) key bits to press once aimed (0 = none)
    target: torch.Tensor  # (B, 3) world cell that must be empty (build) / filled (break) to press
    nudge: torch.Tensor  # (B,) raw move bits (-1 = not a nudge)
    jump: torch.Tensor  # (B,) bool
    stop_near_opp: torch.Tensor  # (B,) bool: stop walking within reach of the opponent
    throw: torch.Tensor  # (B,) 0 none, 1 drop a smoke, 2 throw a smoke, 3 throw an impulse
    hold: torch.Tensor  # (B,) ticks to charge a throw
    throw_pitch: torch.Tensor  # (B,) pitch to throw at
    throw_at: torch.Tensor  # (B, 3) where the throw should land


def throw_solution(eye: torch.Tensor, target: torch.Tensor):
    """Charge ticks and pitch to land a grenade from `eye` on `target` (B, 3),
    and whether it can within one decision. The charge is picked for a
    THROW_PITCH launch (at least one tick), then the pitch is solved for that speed."""
    g = C.THROW_GRAVITY
    d = target - eye
    dist = torch.sqrt(d[:, 0] ** 2 + d[:, 2] ** 2).clamp(min=1e-3)
    dy = d[:, 1]
    th = THROW_PITCH
    denom = 2 * math.cos(th) ** 2 * (dist * math.tan(th) - dy)
    v_need = torch.sqrt(g * dist**2 / denom.clamp(min=1e-6))
    span = C.GRENADE_MAX_SPEED - C.GRENADE_MIN_SPEED
    hold = torch.ceil((v_need - C.GRENADE_MIN_SPEED) / span / C.DT).clamp(1, MAX_HOLD).long()
    v = C.GRENADE_MIN_SPEED + span * (hold.float() * C.DT)
    disc = v**4 - g * (g * dist**2 + 2 * dy * v**2)
    tan_low = (v**2 - torch.sqrt(disc.clamp(min=0))) / (g * dist)
    pitch = torch.atan(tan_low)
    ok = (disc >= 0) & (dist >= THROW_MIN) & (dist <= THROW_MAX)
    return hold, pitch, ok

class Planner(GoalsMixin):
    def __init__(self, device):
        self.dev = torch.device(device)
        g2w = [_grid_to_window(p, self.dev) for p in (0, 1)]
        self.g2w = torch.stack(g2w, 0)  # (2, 225, 3)

    # --- per decision --------------------------------------------------------

    def observe(self, m, memory=None) -> dict:
        """Walk graph, reach and the mask for every player. Returns a dict the
        observation and `plan` read: mask (E, 2, COUNT), reach (E, 2, 225).
        `memory` (sim/sight.py) is where each player last saw the other; None
        means it always sees it."""
        E = m.E
        if memory is None:
            opp_pos, opp_yaw, opp_seen = m.pos.flip(1), m.yaw.flip(1), torch.ones(E, 2, dtype=torch.bool, device=self.dev)
        else:
            opp_pos, opp_yaw, opp_seen = memory.pos, memory.yaw, memory.seen
        g = N.Grid(m.world, m.pos)
        node, on = g.node_of(m.pos)
        start = g.one_hot(node, on)
        from_me = g.distances(start)
        sides = torch.arange(2, device=self.dev).repeat(E)  # player index of each row
        w = self.g2w[sides]  # (B, 225, 3)
        b = torch.arange(g.B, device=self.dev)[:, None]
        reach = from_me[b, w[..., 0], w[..., 1], w[..., 2]] < N.FAR  # (B, 225)
        mask = torch.zeros(g.B, COUNT, dtype=torch.bool, device=self.dev)
        live = ~m.pending.reshape(-1) & (m.respawn_left.reshape(-1) <= 0)
        mask[:, WAIT] = True
        mask[:, NUDGE : NUDGE + 18] = live[:, None]
        mask[:, GOTO : GOTO + GOTO_N] = (reach & live[:, None]).repeat_interleave(SPOTS, 1)
        info = dict(grid=g, node=node, on=on, from_me=from_me, sides=sides, live=live,
                    opp_pos=opp_pos.reshape(-1, 3), opp_yaw=opp_yaw.reshape(-1), opp_seen=opp_seen.reshape(-1))
        goals = self._goals(m, info)
        for k, (goal, ok) in goals.items():
            mask[:, k] = ok & live
        info["goals"] = goals
        edge, open_ = self._open_edge(info)
        info["edge_dir"] = edge
        mask[:, SUICIDE] = open_ & on & live
        self._grenades(m, info, mask)
        info["mask"] = mask.view(E, 2, COUNT)
        info["reach"] = reach.view(E, 2, CELLS)
        return info

    def _grenades(self, m, info, mask) -> None:
        """Masks and aims of SMOKE / SMOKE_AT / IMPULSE_AT."""
        live, B = info["live"], info["grid"].B
        smoke = m.smoke_left.reshape(B) > 0
        impulse = m.impulse_left.reshape(B) > 0
        calm = ~(m.stun_left.reshape(B) > 0) | ~m.stun_heavy.reshape(B)  # a heavy stun stops throws
        opp_live = (~m.pending.flip(1)).reshape(B)
        target = info["opp_pos"] - torch.tensor([0.0, THROW_DROP, 0.0], device=self.dev)
        hold, pitch, ok = throw_solution(eye(m), target)
        info["throw_hold"], info["throw_pitch"], info["throw_at"] = hold, pitch, target
        mask[:, SMOKE] = live & calm & smoke
        mask[:, SMOKE_AT] = live & calm & smoke & opp_live & ok
        mask[:, IMPULSE_AT] = live & calm & impulse & opp_live & ok

    def _open_edge(self, info):
        """World direction (B, 3) from the player's node to an open side (no piece
        beside it or below that), and whether there is one."""
        g, node = info["grid"], info["node"]
        edge = torch.zeros(g.B, 3, device=self.dev)
        found = torch.zeros(g.B, dtype=torch.bool, device=self.dev)
        for dx, dz in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            d = torch.tensor([dx, 0, dz], device=self.dev)
            side, sin = g.index(node + d + g.origin)
            below, bin_ = g.index(node + d - torch.tensor([0, 1, 0], device=self.dev) + g.origin)
            empty = ~(sin & g.at(g.any, side)) & ~(bin_ & g.at(g.any, below))
            new = empty & ~found
            edge = torch.where(new[:, None], d.float(), edge)
            found |= new
        return edge, found

    def _sign(self, info) -> torch.Tensor:
        return 1 - 2 * info["sides"]  # +1 / -1 per row, the mirror's x and z flip

    def _closest_reachable(self, info, cand: torch.Tensor):
        """Of the candidate nodes (B, X, Y, Z), the one fewest moves away."""
        d = torch.where(cand, info["from_me"].long(), N.FAR + 1).flatten(1)
        best = d.argmin(1)
        ok = d.gather(1, best[:, None]).squeeze(1) < N.FAR
        idx = torch.stack([best // (N.NY * N.NZ), (best // N.NZ) % N.NY, best % N.NZ], -1)
        return idx, ok

    def _goals(self, m, info) -> dict:
        """Goal node and availability (B, 3), (B,) of every option with a fixed goal."""
        g, s = info["grid"], self._sign(info)
        B = g.B
        out = {}
        # The opponent's node (rows swapped within each env).
        opp_pos = info["opp_pos"]
        onode, oon = g.node_of(opp_pos)
        opp_live = (~m.pending.flip(1)).reshape(B)
        reach_opp = oon & (g.at(info["from_me"], onode) < N.FAR)
        gap = (opp_pos - m.pos.reshape(B, 3)).norm(dim=-1)
        out[ATTACK] = (onode, opp_live & (reach_opp | (gap < OPP_NEAR)))
        out[HEAVY] = out[ATTACK]
        for k, dz in ((1, 1), (2, -1)):  # their left / right in my mirrored frame
            side = onode + torch.stack([torch.zeros_like(s), torch.zeros_like(s), dz * s], -1)
            sidx, sin = g.index(side + g.origin)
            ok = sin & oon & g.at(g.floor, sidx) & (g.at(info["from_me"], sidx) < N.FAR) & opp_live
            out[ATTACK + k] = (sidx, ok)
        info["opp_node"], info["opp_on"] = onode, oon
        self._break_goals(m, info, out)
        self._build_goals(m, info, out)
        self._advance_goals(m, info, out, opp_pos)
        return out

    # --- the chosen option -----------------------------------------------------

    def plan(self, m, info, option: torch.Tensor) -> Plan:
        """option (E, 2) long -> the plan both players follow this decision."""
        g, s = info["grid"], self._sign(info)
        B = g.B
        o = option.reshape(B)
        cat = category(o)
        dev = self.dev
        goal = info["node"].clone()
        # Grid spots.
        k = (o - GOTO).clamp(0, GOTO_N - 1)
        goal = torch.where((cat == CAT_GOTO)[:, None], self.g2w[info["sides"], k // SPOTS], goal)
        spot = torch.where(cat == CAT_GOTO, k % SPOTS, 0)
        sx = torch.tensor([0.0, 1.0, -1.0, 0.0, 0.0], device=dev)[spot] * SPOT_OFF * s
        sz = torch.tensor([0.0, 0.0, 0.0, 1.0, -1.0], device=dev)[spot] * SPOT_OFF * s
        offset = torch.stack([sx, torch.zeros_like(sx), sz], -1)
        for opt, (gidx, _) in info["goals"].items():
            goal = torch.where((o == opt)[:, None], gidx, goal)
        # CHASE with the opponent in reach is ATTACK.
        chase_hit = (o == CHASE) & info["chase_attack"]
        o = torch.where(chase_hit, ATTACK, o)
        cat = torch.where(chase_hit, CAT_ATTACK, cat)
        goal = torch.where(chase_hit[:, None], info["goals"][ATTACK][0], goal)
        walk = (cat >= CAT_GOTO) & (o != SUICIDE)  # builds walk to the centre of their own spot first
        to_goal = g.distances(g.one_hot(goal, walk), forward=False)
        aim = torch.zeros(B, dtype=torch.long, device=dev)
        aim = torch.where(cat == CAT_WAIT, 1, aim)
        aim = torch.where(cat == CAT_ATTACK, 3, aim)
        aim = torch.where((cat == CAT_BREAK) | (cat == CAT_BUILD), 2, aim)
        point = torch.zeros(B, 3, device=dev)
        target = torch.zeros(B, 3, dtype=torch.long, device=dev)
        press = torch.zeros(B, dtype=torch.long, device=dev)

        def ramp_dip(cell):
            ramp = g.at(g.ramp.any(1), g.index(cell)[0]) & g.index(cell)[1]
            return cell.float() - torch.stack([torch.zeros_like(s), torch.where(ramp, 0.5, 0.0), torch.zeros_like(s)], -1)

        for j, cidx in enumerate(info["break_cells"]):
            sel = o == BREAK + j
            cell = cidx + g.origin
            point = torch.where(sel[:, None], ramp_dip(cell), point)
            target = torch.where(sel[:, None], cell, target)
            press = torch.where(sel, BREAK_PRESS, press)
        for j, (cell, pt) in enumerate(zip(info["build_cells"], info["build_points"])):
            sel = o == BUILD + j
            point = torch.where(sel[:, None], pt, point)
            target = torch.where(sel[:, None], cell, target)
            press = torch.where(sel, FLOOR_KEY if j < 4 else RAMP_KEY, press)
        # PUSH / CHASE / RETREAT at their frontier: break the piece in the way or bridge the gap.
        for j, opt in enumerate(ADVANCE):
            act, cell = info["adv_act"][j], info["adv_cell"][j]
            sel = (o == opt) & (act > 0)
            aim = torch.where(sel, 2, aim)
            target = torch.where(sel[:, None], cell, target)
            brk = sel & (act == 1)
            point = torch.where(brk[:, None], ramp_dip(cell), point)
            press = torch.where(brk, BREAK_PRESS, press)
            bld = sel & (act == 2)
            point = torch.where(bld[:, None], cell.float(), point)
            press = torch.where(bld, FLOOR_KEY, press)
        press = torch.where(cat == CAT_ATTACK, EQUIP_BAT | ATTACK_BIT, press)
        press = torch.where(cat == CAT_HEAVY, EQUIP_BAT | HEAVY_BIT, press)
        aim = torch.where(cat == CAT_HEAVY, 3, aim)
        throw = torch.where(o == SMOKE, 1, torch.where(o == SMOKE_AT, 2, torch.where(o == IMPULSE_AT, 3, 0)))
        press = torch.where(o == SMOKE, EQUIP_SMOKE | HEAVY_BIT, press)
        press = torch.where(o == SMOKE_AT, EQUIP_SMOKE | ATTACK_BIT, press)
        press = torch.where(o == IMPULSE_AT, EQUIP_IMPULSE | ATTACK_BIT, press)
        walk = walk & (throw == 0)
        n = (o - NUDGE).clamp(0, 17)
        nudge_dir = n // 2  # 0 none, then mirrored 0, 45, ... degrees
        ang = (nudge_dir - 1).float() * (math.pi / 4)
        vx, vz = torch.cos(ang) * s, torch.sin(ang) * s
        nudge = torch.where(cat == CAT_NUDGE, nudge_dir, -1)
        vec = torch.stack([vx, torch.zeros_like(vx), vz], -1)
        # Walking off an edge is a nudge toward the open side.
        suicide = o == SUICIDE
        nudge = torch.where(suicide, 1, nudge)
        info["nudge_vec"] = torch.where(suicide[:, None], info["edge_dir"], vec)
        return Plan(
            goal=goal, offset=offset, walk=walk, to_goal=to_goal, aim=aim, point=point, press=press, target=target,
            nudge=nudge, jump=(cat == CAT_NUDGE) & (n % 2 == 1), stop_near_opp=(o == ATTACK) | (o == HEAVY),
            throw=throw, hold=info["throw_hold"], throw_pitch=info["throw_pitch"], throw_at=info["throw_at"],
        )


def eye(m) -> torch.Tensor:
    return camera_pos(m.pos.reshape(-1, 3), m.yaw.reshape(-1))
