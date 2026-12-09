"""Scripted opponents: a few tensor rules each, cheap enough to run beside training.

idle:    stands still.
runner:  faces the opponent's spawn and walks the bridge.
chaser:  turns to the opponent, walks at it and swings when in reach.
breaker: walks to the middle, breaks the floor in front of it, and fights
         anyone who comes close.
Each returns (E, 5) action indices for player p (spaces.HEADS order).
"""

import torch

from sim import config as C

from . import spaces as S

IDLE, RUNNER, CHASER, BREAKER = range(4)
NAMES = ("idle", "runner", "chaser", "breaker")
SWING_REACH = 1.4
SWING_AIM = 0.3  # radians off-centre still worth a swing
BREAK_X = 9.0  # where the breaker stops (its own mirrored x)
BREAK_PITCH = -0.6  # looking down at the floor about 0.65 m ahead
CLOSE = 3.0


def _actions(E: int, device) -> torch.Tensor:
    return torch.zeros(E, 5, dtype=torch.long, device=device)


def _steer(a: torch.Tensor, yaw: torch.Tensor, want_yaw: torch.Tensor, pitch: torch.Tensor, want_pitch: torch.Tensor) -> torch.Tensor:
    turn = S.wrap(want_yaw - yaw)
    a[:, S.TURN] = S.nearest_bin(turn, S.TURN_DEG)
    a[:, S.PITCH] = S.nearest_bin(want_pitch - pitch, S.PITCH_DEG)
    return turn


def _goal_yaw(p: int, like: torch.Tensor) -> torch.Tensor:
    """The yaw facing the opponent's spawn (along +x for player 1, -x for player 2)."""
    return torch.full_like(like, C.SPAWN_YAW[p])


def _chase(m, p: int, a: torch.Tensor) -> torch.Tensor:
    q = 1 - p
    d = m.pos[:, q] - m.pos[:, p]
    horiz = torch.sqrt(d[:, 0] ** 2 + d[:, 2] ** 2)
    want_yaw = torch.atan2(-d[:, 0], -d[:, 2])
    want_pitch = torch.atan2(d[:, 1] - 0.1, horiz.clamp(min=1e-3))
    turn = _steer(a, m.yaw[:, p], want_yaw, m.pitch[:, p], want_pitch)
    a[:, S.MOVE] = torch.where(horiz > 0.8, 1, 0)
    swing = (d.norm(dim=-1) < SWING_REACH) & (turn.abs() < SWING_AIM) & m.can_attack[:, p] & ~m.pending[:, q]
    a[:, S.ACTION] = torch.where(swing, S.SWING, 0)
    return d.norm(dim=-1)


def act(kind: int, m, p: int) -> torch.Tensor:
    a = _actions(m.E, m.device)
    if kind == IDLE:
        return a
    if kind == CHASER:
        _chase(m, p, a)
        return a
    yaw, pitch = m.yaw[:, p], m.pitch[:, p]
    if kind == RUNNER:
        _steer(a, yaw, _goal_yaw(p, yaw), pitch, torch.zeros_like(pitch))
        a[:, S.MOVE] = 1
        return a
    # Breaker.
    x = S.mirror_x(m.pos[:, p, 0], p)
    walking = x < BREAK_X
    _steer(a, yaw, _goal_yaw(p, yaw), pitch, torch.where(walking, 0.0, BREAK_PITCH))
    a[:, S.MOVE] = torch.where(walking, 1, 0)
    a[:, S.ACTION] = torch.where(~walking & m.can_attack[:, p], S.SWING, 0)
    fight = _actions(m.E, m.device)
    dist = _chase(m, p, fight)
    close = (dist < CLOSE)[:, None]
    return torch.where(close, fight, a)

