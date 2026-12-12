"""Carries out each player's macro plan (macro.Plan) one physics tick at a time:
which keys to hold, how far to turn, and when to press swing / floor / ramp.

Walking follows the walk graph: from the node it stands on, to a neighbour one
move closer to the goal, aiming at that node's centre. Direct steering (at the
opponent when there is no path) refuses a step whose ground ahead is missing.
Turning is capped at TURN_RATE, like a quick mouse hand.
"""

import math

import torch

from sim import combat
from sim import config as C
from sim.match import ATTACK as ATTACK_BIT
from sim.movement import JUMP

from . import nav as N
from . import spaces as S

TURN_RATE = math.radians(900.0) * C.DT  # radians per tick
ARRIVE = 0.15  # m from the goal's centre that counts as there
OPP_STOP = 0.9  # m: close enough, stop walking into the opponent
GUARD_AHEAD = 0.4  # m ahead checked for ground when steering directly
SWING_REACH = C.HIT_RANGE - 0.1
SWING_YAW = 0.2
SWING_PITCH = 0.35
AIM_TOL = 0.06  # radians: aimed well enough to build or break
# Close to the opponent, an attack steps to the far side of its own floor (FLANK_OFF
# from the centre line) at FLANK_GAP along x: a hit pushes away from the attacker,
# so the push then carries a sideways part that can knock them off the bridge.
FLANK_RANGE = 2.2
FLANK_GAP = 1.0
FLANK_OFF = 0.3
FLANK_DY = 0.6
# Keys for a move direction k = round(angle / 45 deg) from straight ahead, k = -4..4.
KEY_OF_K = {0: 1, -1: 2, -2: 3, -3: 4, -4: 5, 4: 5, 3: 6, 2: 7, 1: 8}


def wrap(a: torch.Tensor) -> torch.Tensor:
    return torch.remainder(a + math.pi, 2 * math.pi) - math.pi


def look_at(eye: torch.Tensor, point: torch.Tensor):
    d = point - eye
    yaw = torch.atan2(-d[:, 0], -d[:, 2])
    pitch = torch.atan2(d[:, 1], torch.sqrt(d[:, 0] ** 2 + d[:, 2] ** 2).clamp(min=1e-4))
    return yaw, pitch, d.norm(dim=-1)


class Pilot:
    def __init__(self, device):
        self.dev = torch.device(device)
        self.key_table = torch.tensor([S.MOVE_BITS[KEY_OF_K[k]] for k in range(-4, 5)], device=self.dev)

    def start(self, plan, info) -> None:
        self.plan, self.info = plan, info
        self.waypoint = info["grid"].centre(info["node"])
        self.built = torch.zeros(info["grid"].B, dtype=torch.bool, device=self.dev)  # one build press per decision

    def keys_for(self, v: torch.Tensor, yaw: torch.Tensor) -> torch.Tensor:
        """Move bits for a wanted horizontal direction v (B, 3); 0 where v is ~zero."""
        fx, fz = -torch.sin(yaw), -torch.cos(yaw)
        rx, rz = torch.cos(yaw), -torch.sin(yaw)
        vf, vr = v[:, 0] * fx + v[:, 2] * fz, v[:, 0] * rx + v[:, 2] * rz
        k = torch.round(torch.atan2(vr, vf) / (math.pi / 4)).long().clamp(-4, 4)
        bits = self.key_table[k + 4]
        return torch.where(v[:, [0, 2]].norm(dim=-1) > 1e-3, bits, 0)

    def _ground_ahead(self, g, pos: torch.Tensor, v: torch.Tensor) -> torch.Tensor:
        flat = v.clone()
        flat[:, 1] = 0
        ahead = pos + flat / flat.norm(dim=-1, keepdim=True).clamp(min=1e-6) * GUARD_AHEAD
        idx, inside = g.index(N.base_cell(ahead))
        below = (idx - torch.tensor([0, 1, 0], device=idx.device)).clamp(min=0)
        return inside & (g.at(g.any, idx) | g.at(g.any, below))

    @torch.no_grad()
    def tick(self, m):
        """(bits (E, 2), dyaw (E, 2), dpitch (E, 2)) for every player this tick."""
        p, info, g = self.plan, self.info, self.info["grid"]
        B = g.B
        pos, yaw, pitch = m.pos.reshape(B, 3), m.yaw.reshape(B), m.pitch.reshape(B)
        opp = m.pos.flip(1).reshape(B, 3)
        opp_yaw = m.yaw.flip(1).reshape(B)
        node, on = g.node_of(pos)
        left = g.at(p.to_goal, node).long()
        on_path = on & (left < N.FAR)
        nxt = g.expand(g.one_hot(node, on_path)) & (p.to_goal.long() == (left - 1)[:, None, None, None])
        has_next = nxt.flatten(1).any(1) & (left > 0)
        flat = nxt.flatten(1).float().argmax(1)
        nidx = torch.stack([flat // (N.NY * N.NZ), (flat // N.NZ) % N.NY, flat % N.NZ], -1)
        at_goal = on & (left == 0)
        target = torch.where(has_next[:, None], g.centre(nidx), g.centre(p.goal) + p.offset)
        self.waypoint = torch.where(on[:, None], target, self.waypoint)
        v = self.waypoint - pos
        v[:, 1] = 0
        here = at_goal & (v.norm(dim=-1) < ARRIVE)
        v = torch.where((p.walk & ~here)[:, None], v, 0.0)
        # No path to the opponent (they're in the air, or off the graph): steer straight at them.
        to_opp = opp - pos
        to_opp[:, 1] = 0
        direct = p.stop_near_opp & ~on_path
        v = torch.where(direct[:, None], to_opp, v)
        near_opp = p.stop_near_opp & (to_opp.norm(dim=-1) < OPP_STOP)
        v = torch.where(near_opp[:, None], 0.0, v)
        flank = p.stop_near_opp & on & (to_opp.norm(dim=-1) < FLANK_RANGE) & ((opp[:, 1] - pos[:, 1]).abs() < FLANK_DY)
        side = torch.where(pos[:, 2] >= opp[:, 2], 1.0, -1.0)
        toward = torch.where(opp[:, 0] >= pos[:, 0], 1.0, -1.0)
        spot_x = opp[:, 0] - toward * FLANK_GAP
        spot_z = g.centre(node)[:, 2] + side * FLANK_OFF
        fv = torch.stack([spot_x - pos[:, 0], torch.zeros_like(spot_x), spot_z - pos[:, 2]], -1)
        fv = torch.where((fv.norm(dim=-1) > ARRIVE / 3)[:, None], fv, 0.0)
        v = torch.where(flank[:, None], fv, v)
        # Only a step along a graph edge may leave the ground; anything else needs ground ahead.
        guard = direct | flank | ~(on_path & has_next)
        v = torch.where((guard & ~self._ground_ahead(g, pos, v))[:, None], 0.0, v)
        nudging = p.nudge >= 0
        v = torch.where(nudging[:, None], torch.where((p.nudge > 0)[:, None], info["nudge_vec"], 0.0), v)
        bits = self.keys_for(v, yaw) | torch.where(p.jump, JUMP, 0)
        # Where to look.
        eye = combat.camera_pos(pos, yaw)
        opp_c = combat.target_center(opp, opp_yaw)
        o_yaw, o_pitch, o_dist = look_at(eye, opp_c)
        pt_yaw, pt_pitch, pt_dist = look_at(eye, p.point)
        path_yaw = torch.atan2(-v[:, 0], -v[:, 2])
        moving = v.norm(dim=-1) > 1e-3
        want_yaw = torch.where(moving, path_yaw, yaw)
        want_pitch = torch.where(moving, torch.zeros_like(pitch), pitch)
        face_opp = (p.aim == 1) | (p.aim == 3)
        want_yaw = torch.where(face_opp, o_yaw, want_yaw)
        want_pitch = torch.where(face_opp, o_pitch, want_pitch)
        aiming = (p.aim == 2) & at_goal
        want_yaw = torch.where(aiming, pt_yaw, want_yaw)
        want_pitch = torch.where(aiming, pt_pitch, want_pitch)
        err_yaw, err_pitch = wrap(want_yaw - yaw), want_pitch - pitch
        dyaw = err_yaw.clamp(-TURN_RATE, TURN_RATE)
        dpitch = err_pitch.clamp(-TURN_RATE, TURN_RATE)
        bits = bits | self._press(m, p, at_goal, err_yaw, err_pitch, o_dist, pt_dist)
        return bits.view(m.E, 2), dyaw.view(m.E, 2), dpitch.view(m.E, 2)

    def _press(self, m, p, at_goal, err_yaw, err_pitch, o_dist, pt_dist) -> torch.Tensor:
        B = at_goal.shape[0]
        opp_live = ~m.pending.flip(1).reshape(B)
        swing = (p.aim == 3) & m.can_attack.reshape(B) & opp_live & (o_dist < SWING_REACH)
        swing &= (err_yaw.abs() < SWING_YAW) & (err_pitch.abs() < SWING_PITCH)
        aimed = (p.aim == 2) & at_goal & (err_yaw.abs() < AIM_TOL) & (err_pitch.abs() < AIM_TOL)
        envs = torch.arange(m.E, device=self.dev).repeat_interleave(2)
        filled = self._filled(m, envs, p.target)
        is_break = (p.press & ATTACK_BIT) != 0
        breaking = aimed & is_break & filled & m.can_attack.reshape(B) & (pt_dist < C.BREAK_RANGE - 0.05)
        grounded = m.grounded.reshape(B) >= C.GROUND_TIME_TO_BUILD
        building = aimed & ~is_break & ~filled & grounded & (pt_dist < C.BUILD_REACH - 0.05)
        building &= ~self.built
        self.built |= building
        return torch.where(swing | breaking | building, p.press, 0)

    def _filled(self, m, envs: torch.Tensor, cells: torch.Tensor) -> torch.Tensor:
        w = m.world
        hit = (w.cell[envs] == cells[:, None, :]).all(-1) & (w.kind[envs] != C.EMPTY)
        return hit.any(1)
