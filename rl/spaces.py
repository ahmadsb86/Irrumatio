"""The agent's actions and the mirrored frame both players see.

A decision lasts REPEAT physics ticks. It picks five things at once (HEADS):
move, jump, action, turn and look up/down. Held keys stay held for every
tick of the decision, a press (swing, floor, ramp) happens on its first tick,
and turning is spread evenly over the ticks.

Mirroring: player 2's world is turned 180 degrees about the bridge's centre
(x -> LAST_X - x, z -> -z, yaw + pi), so both players start at x = 0 and
attack toward +x. A half turn keeps left and right, so turns need no flip.
"""

import math

import torch

from sim import config as C
from sim.match import ATTACK, EQUIP_BAT, FLOOR_KEY, RAMP_KEY
from sim.movement import BACK, FORWARD, JUMP, LEFT, RIGHT

REPEAT = 6
DECISION_SECONDS = REPEAT * C.DT
LAST_X = C.LINE_LENGTH - 1.0

# Move: none, then W, WA, A, SA, S, SD, D, WD.
MOVE_BITS = (0, FORWARD, FORWARD | LEFT, LEFT, BACK | LEFT, BACK, BACK | RIGHT, RIGHT, FORWARD | RIGHT)
# Action: nothing, swing (bat out + attack), build a floor, build a ramp.
ACTION_BITS = (0, EQUIP_BAT | ATTACK, FLOOR_KEY, RAMP_KEY)
SWING, BUILD_FLOOR, BUILD_RAMP = 1, 2, 3
TURN_DEG = (0.0, 1.0, -1.0, 3.0, -3.0, 8.0, -8.0, 20.0, -20.0, 45.0, -45.0)
PITCH_DEG = (0.0, 2.0, -2.0, 8.0, -8.0, 25.0, -25.0)
HEADS = (len(MOVE_BITS), 2, len(ACTION_BITS), len(TURN_DEG), len(PITCH_DEG))
MOVE, JUMP_HEAD, ACTION, TURN, PITCH = range(5)


class Decoder:
    """Turns (E, 2, 5) action indices into per-tick sim inputs."""

    def __init__(self, device: torch.device):
        t = lambda v, dt=torch.long: torch.tensor(v, dtype=dt, device=device)  # noqa: E731
        self.move = t(MOVE_BITS)
        self.press = t(ACTION_BITS)
        self.turn = t([math.radians(d) / REPEAT for d in TURN_DEG], torch.float32)
        self.pitch = t([math.radians(d) / REPEAT for d in PITCH_DEG], torch.float32)

    def held(self, a: torch.Tensor) -> torch.Tensor:
        return self.move[a[..., MOVE]] | torch.where(a[..., JUMP_HEAD] == 1, JUMP, 0)

    def pressed(self, a: torch.Tensor) -> torch.Tensor:
        return self.press[a[..., ACTION]]

    def look(self, a: torch.Tensor):
        """Per-tick (dyaw, dpitch)."""
        return self.turn[a[..., TURN]], self.pitch[a[..., PITCH]]


def nearest_bin(values_rad: torch.Tensor, table_deg) -> torch.Tensor:
    """The index of the table step (degrees per decision) closest to each wanted change."""
    table = torch.tensor([math.radians(d) for d in table_deg], device=values_rad.device)
    return (values_rad[..., None] - table).abs().argmin(-1)


def wrap(angle: torch.Tensor) -> torch.Tensor:
    return torch.remainder(angle + math.pi, 2 * math.pi) - math.pi


def sign(p: int) -> float:
    """+1 for player 1 (index 0), -1 for player 2: the mirror's x/z flip."""
    return 1.0 if p == 0 else -1.0


def mirror_x(x: torch.Tensor, p: int) -> torch.Tensor:
    return x if p == 0 else LAST_X - x


def mirror_yaw(yaw: torch.Tensor, p: int) -> torch.Tensor:
    return yaw if p == 0 else yaw + math.pi


def mirror_rdir(rdir: torch.Tensor, p: int) -> torch.Tensor:
    """Ramp direction index (config.AXES) after the half turn: +x <-> -x, +z <-> -z."""
    return rdir if p == 0 else rdir ^ 1
