"""Clips for the round trip (sim/roundtrip.py), one kind per part of the game.

Each clip is played once in the compiled sim by a small scripted player that
looks at the state (runs at the flag, bridges, fights, places teleports, ...), and
its key presses are kept. The game then gets the same presses. As long as the
two agree the clip shows what it was meant to; the first difference is reported.
"""

import math

import numpy as np

from . import config as C
from .native import NativeMatch
from .replay_io import Clip

FORWARD, BACK, LEFT, RIGHT, JUMP = 1, 2, 4, 8, 16
ATTACK, FLOOR_KEY, RAMP_KEY, EQUIP_BAT, EQUIP_BUILD = 32, 64, 128, 256, 512
HEAVY, RELEASE, EQUIP_SMOKE, EQUIP_IMPULSE, THROW, THROW_RELEASE = 1024, 2048, 4096, 8192, 16384, 32768
HOLD_FLOOR, HOLD_RAMP, HOLD_LEFT, HOLD_RIGHT, SLIDE = 1 << 16, 1 << 17, 1 << 18, 1 << 19, 1 << 20
EQUIP_TELEPORT = (1 << 21, 1 << 22, 1 << 23)
WHEEL_DOWN, WHEEL_UP = 1 << 24, 1 << 25
BUY_SHIFT, REFUND_SHIFT, GOODS = 26, 33, 7
CAPTURE = 1 << 40
BUY_BAT, BUY_SLIDE, BUY_IMPULSE, BUY_SMOKE, BUY_CROSS, BUY_ORTHO, BUY_ZONE = range(7)
BAT, BUILD, SMOKE, IMPULSE, CROSS = range(5)
EYE = 0.113
LAST = C.LINE_LENGTH - 1
HOME = ((0.0, -1.0, 0.0), (float(LAST), -1.0, 0.0))
ROW = (-4, -2, 0, 2, 4)  # z of a team's flag floors
FRESH = 100  # tick of the fall that hands out what was bought: the first spawn's grace (RESPAWN_SYNC_GRACE) is over


def buy(good: int) -> int:
    return 1 << (BUY_SHIFT + good)


class Hands:
    """One player's keys and mouse: what is held, and what is let go later."""

    def __init__(self, rng, e: int, p: int):
        self.rng, self.e, self.p = rng, e, p
        self.keys = 0
        self.keys_left = 0
        self.held = 0  # held mouse buttons, and how long
        self.held_left = 0
        self.later = {}  # tick -> bits
        self.turn = (0.0, 0.0)
        self.target = None
        self.level = 0  # looks level until this tick

    def chance(self, per_second: float) -> bool:
        return self.rng.random() < per_second / C.TICKS_PER_SECOND

    def walk(self, forward: float = 0.7, jump: float = 0.25, slide: float = 0.0) -> int:
        """Movement keys, changed every now and then."""
        if self.keys_left <= 0:
            r = self.rng
            self.keys_left = int(r.integers(4, 70))
            k = FORWARD if r.random() < forward else (BACK if r.random() < 0.4 else 0)
            if r.random() < 0.35:
                k |= LEFT if r.random() < 0.5 else RIGHT
            if r.random() < jump:
                k |= JUMP
            if r.random() < slide:
                k |= SLIDE
            self.keys = k
        self.keys_left -= 1
        return self.keys

    def hold(self, bits: int, ticks: int) -> int:
        self.held, self.held_left = bits, ticks
        return bits

    def holding(self) -> int:
        self.held_left -= 1
        return self.held if self.held_left > 0 else 0

    def after(self, t: int, bits: int) -> None:
        self.later[t] = self.later.get(t, 0) | bits

    def look_at(self, a, point, speed: float = 0.12, wobble: float = 0.0):
        """The turn toward a point, at most `speed` radians a tick."""
        pos = a["pos"][self.e, self.p]
        d = [float(point[k]) - float(pos[k]) - (EYE if k == 1 else 0.0) for k in range(3)]
        yaw = math.atan2(-d[0], -d[2])
        pitch = math.atan2(d[1], max(math.hypot(d[0], d[2]), 1e-3))
        dyaw = (yaw - float(a["yaw"][self.e, self.p]) + math.pi) % (2 * math.pi) - math.pi
        dpitch = pitch - float(a["pitch"][self.e, self.p])
        out = [max(-speed, min(speed, v)) for v in (dyaw, dpitch)]
        if wobble:
            out = [v + float(self.rng.normal(0, wobble)) for v in out]
        return out

    def drift(self):
        """A slow random turn."""
        if self.chance(6):
            self.turn = (float(self.rng.normal(0, 0.03)), float(self.rng.normal(0, 0.012)))
        if self.chance(6):
            self.turn = (0.0, 0.0)
        return list(self.turn)


def move(tick, player, pos, yaw=0.0, pitch=0.0):
    return {"tick": int(tick), "kind": "move", "player": int(player), "pos": [float(v) for v in pos],
            "yaw": float(yaw), "pitch": float(pitch)}


def piece(tick, cell, owner, kind="floor"):
    return {"tick": int(tick), "kind": "piece", "cell": [int(v) for v in cell], "type": kind, "owner": int(owner)}


def purse(tick, player, credits, bricks):
    return {"tick": int(tick), "kind": "purse", "player": int(player), "credits": int(credits), "bricks": int(bricks)}


def apply_event(m: NativeMatch, e: int, ev: dict) -> None:
    a = m.arrays()
    p = ev.get("player", 0)
    kind = ev["kind"]
    if kind == "move":
        a["pos"][e, p] = ev["pos"]
        a["yaw"][e, p] = ev["yaw"]
        a["pitch"][e, p] = ev["pitch"]
        a["vel"][e, p] = 0.0
    elif kind == "piece":
        ramp = ev["type"].startswith("ramp")
        r = 0
        if ramp:
            dx, _, dz = (int(v) for v in ev["type"].split(":")[1].split(","))
            r = C.AXES.index((dx, dz))
        mask = np.zeros(m.E, dtype=np.uint8)
        mask[e] = 1
        cells = np.tile(np.array(ev["cell"], dtype=np.int64), (m.E, 1))
        full = lambda v: np.full(m.E, v, dtype=np.int64)  # noqa: E731
        m.world.add(mask, cells, full(C.RAMP if ramp else C.FLOOR), full(r), full(ev["owner"]))
    elif kind == "purse":
        a["credits"][e, p] = ev["credits"]
        a["bricks"][e, p] = ev["bricks"]
    elif kind == "health":
        a["health"][e, p] = ev["health"]
    elif kind == "points":
        a["points"][e, p] = ev["points"]
    elif kind == "hit_off":
        a["hit_off"][e, p] = 1
    elif kind == "clock":
        a["match_time"][e] = ev["time"]


# --- the kinds -------------------------------------------------------------------


class Kind:
    """One clip being made: `events` set the scene, `act` gives a player's input."""

    name = ""
    seconds = 12.0
    rich = 1000  # credits at the start; 0 keeps the real purse

    def __init__(self, rng, e: int):
        self.rng, self.e = rng, e
        self.hands = [Hands(rng, e, 0), Hands(rng, e, 1)]
        self.respawn_delay = 0.0 if rng.random() < 0.6 else float(rng.choice([1.0, 2.0, 3.0]))
        self.buy_time = 0.0
        self.events = []
        self.goods = [BUY_BAT, BUY_SLIDE, BUY_SLIDE, BUY_IMPULSE, BUY_IMPULSE, BUY_SMOKE, BUY_SMOKE]
        self.scene()
        if self.rich:
            self.events += [purse(1, p, self.rich, 1000) for p in (0, 1)]

    def scene(self) -> None:
        pass

    def platform(self, x0, x1, z0, z1, y=-1, owners=(1, 2), tick=1) -> None:
        for x in range(x0, x1 + 1):
            for z in range(z0, z1 + 1):
                self.events.append(piece(tick, (x, y, z), owners[int(self.rng.integers(len(owners)))]))

    def respawned(self, tick: int, places) -> None:
        """Both bought their things: a fresh life (after a fall an enemy is behind) hands them
        out, then they stand at `places`."""
        for p in (0, 1):
            self.events.append(move(tick, p, (0.0 if p == 0 else float(LAST), -11.0, 0.0)))
            self.events.append({"tick": int(tick), "kind": "hit_off", "player": p})
        wait = tick + int(self.respawn_delay * C.TICKS_PER_SECOND) + 3
        for p, (pos, yaw) in enumerate(places):
            self.events.append(move(wait, p, pos, yaw))
        self.ready = wait + 1

    def shop(self, t: int, p: int) -> int:
        """Buys `goods` one a tick from tick 3 on."""
        i = t - 3
        return buy(self.goods[i]) if 0 <= i < len(self.goods) else 0

    def input(self, a, t: int, p: int):
        bits, turn = self.act(a, t, p, self.hands[p])
        return bits | self.shop(t, p) | self.hands[p].later.pop(t, 0), turn

    def act(self, a, t, p, h):
        return h.walk(), h.drift()

    def weapons(self, a, t, h, rate: float = 1.0) -> int:
        """Throws, drops, item switches: a press now and what follows from it."""
        r, bits = h.rng, 0
        if h.chance(0.8 * rate):
            bits |= THROW
            h.after(t + int(r.integers(1, 200)), THROW_RELEASE)
        if h.chance(0.8 * rate):
            bits |= EQUIP_IMPULSE if r.random() < 0.6 else EQUIP_SMOKE
            h.after(t + 2, ATTACK)
            h.after(t + 2 + int(r.integers(1, 190)), RELEASE)
        if h.chance(0.3 * rate):
            bits |= EQUIP_SMOKE
            h.after(t + 1, HEAVY)
        if h.chance(0.7 * rate):
            bits |= (EQUIP_BAT, EQUIP_BUILD, WHEEL_DOWN, WHEEL_UP)[int(r.integers(4))]
        return bits


class Fight(Kind):
    """Swings, thrown bats, smokes and impulses at close range on a platform."""

    name = "fight"

    def scene(self):
        self.platform(8, 13, -2, 2)
        for _ in range(int(self.rng.integers(0, 6))):
            x, z = int(self.rng.integers(8, 14)), int(self.rng.integers(-2, 3))
            d = ("1,0,0", "-1,0,0", "0,0,1", "0,0,-1")[int(self.rng.integers(4))]
            self.events.append(piece(1, (x, 0, z), 1 + int(self.rng.integers(2)), "ramp:" + d))
        self.armed = self.rng.random() < 0.8
        if not self.armed:
            self.goods = [BUY_SMOKE]
        self.respawned(FRESH, [((9.3, -0.5, 0.1), -1.5), ((11.0, -0.5, -0.1), 1.5)])
        self.back = [0, 0]

    def act(self, a, t, p, h):
        if t < self.ready:
            return 0, [0.0, 0.0]
        q = 1 - p
        if abs(float(a["pos"][self.e, p, 0]) - (0.0 if p == 0 else float(LAST))) < 1.0 and h.chance(3):
            at = (self.rng.uniform(8.5, 12.5), -0.55, self.rng.uniform(-1.5, 1.5))
            self.events.append(move(t, p, at, float(self.rng.uniform(-3, 3))))
        there = [float(v) for v in a["pos"][self.e, q]]
        turn = h.look_at(a, there, wobble=0.03) if self.rng.random() < 0.9 else h.drift()
        gap = math.dist(there, [float(v) for v in a["pos"][self.e, p]])
        bits = h.walk(0.75 if gap > 0.9 else 0.35, 0.2, 0.1) | self.weapons(a, t, h, 1.0)
        if gap < 1.9 and h.chance(7):
            bits |= ATTACK if self.rng.random() < 0.6 else HEAVY
        elif gap < 1.9 and h.chance(1.0) and a["item"][self.e, p] != BAT:
            bits |= EQUIP_BAT
        return bits, turn


class Build(Kind):
    """Pressing and holding floors and ramps, climbing, breaking, prices."""

    name = "build"

    def scene(self):
        self.goods = [BUY_BAT]
        if self.rng.random() < 0.6:
            self.events.append({"tick": 2, "kind": "clock", "time": float(self.rng.uniform(100, 800))})
        self.poor = self.rng.random() < 0.3
        self.respawned(FRESH, [((0.0, -0.5, 0.0), -1.5), ((float(LAST), -0.5, 0.0), 1.5)])
        if self.poor:
            self.events += [purse(self.ready, p, 0, int(self.rng.integers(3, 60))) for p in (0, 1)]
        self.style = [self.rng.random(), self.rng.random()]
        self.want = [None, None]

    def act(self, a, t, p, h):
        r = self.rng
        side = -1.0 if p == 0 else 1.0
        if h.chance(1.0) or self.want[p] is None:
            self.want[p] = (side * 1.57 + float(r.normal(0, 0.7)), float(r.uniform(-1.3, 0.35)))
        yaw, pitch = self.want[p]
        dy = (yaw - float(a["yaw"][self.e, p]) + math.pi) % (2 * math.pi) - math.pi
        dp = pitch - float(a["pitch"][self.e, p])
        turn = [max(-0.06, min(0.06, dy)), max(-0.05, min(0.05, dp))]
        bits = h.walk(0.8, 0.3) | h.holding()
        if h.held_left <= 0 and h.chance(3.5):
            ticks = int(r.integers(1, 260)) if r.random() < 0.6 else 2
            if a["item"][self.e, p] == BUILD and r.random() < 0.6:
                bits |= (ATTACK | h.hold(HOLD_LEFT, ticks)) if r.random() < 0.6 else (HEAVY | h.hold(HOLD_RIGHT, ticks))
            else:
                bits |= (FLOOR_KEY | h.hold(HOLD_FLOOR, ticks)) if r.random() < 0.6 else (RAMP_KEY | h.hold(HOLD_RAMP, ticks))
        if h.chance(0.8):
            bits |= EQUIP_BAT
            for k in range(3):
                h.after(t + 2 + k * int(r.integers(60, 130)), ATTACK if r.random() < 0.6 else HEAVY)
        if h.chance(0.5):
            bits |= EQUIP_BUILD
        return bits, turn


def mine_at(a, e: int, p: int) -> list:
    """The cells of p's placed teleports."""
    cells = a["tp_cell"][e].reshape(C.TP_MAX, 3)
    return [[float(v) for v in cells[i]] for i in range(C.TP_MAX) if a["tp_state"][e, i] == 2 and a["tp_owner"][e, i] == p + 1]


class Teleport(Kind):
    """Placing, picking up and going through teleports with the bat, of every kind."""

    name = "teleport"

    def scene(self):
        self.goods = [BUY_CROSS, BUY_CROSS, BUY_ORTHO, BUY_ORTHO, BUY_ZONE, BUY_ZONE, BUY_BAT, BUY_IMPULSE]
        self.platform(5, 9, -2, 2)  # its first column is too close to the spawn; anyone's floors will do
        self.platform(14, 18, -2, 2)
        self.events.append(piece(1, (7, 0, 1), 1, "ramp:1,0,0"))
        self.events.append(piece(1, (8, 0, 1), 1))
        self.respawned(FRESH, [((7.0, -0.5, 0.0), 0.0), ((16.0, -0.5, 0.0), 0.0)])

    def act(self, a, t, p, h):
        r = self.rng
        x0 = 5 if p == 0 else 14
        if t > self.ready and (float(a["pos"][self.e, p, 1]) < -3 or abs(float(a["pos"][self.e, p, 0]) - x0 - 2) > 3.5) and h.chance(4):
            self.events.append(move(t, p, (x0 + r.uniform(0, 4), -0.55, r.uniform(-2, 2)), float(r.uniform(-3, 3))))
        if h.target is None or h.chance(1.5):
            h.target = (x0 + int(r.integers(0, 5)), -1.0, int(r.integers(-2, 3)))
            mine = [i for i in range(C.TP_MAX) if a["tp_state"][self.e, i] == 2 and a["tp_owner"][self.e, i] == p + 1]
            if mine and r.random() < 0.5:  # onto one, or to pick it up
                h.target = [float(v) for v in a["tp_cell"][self.e].reshape(C.TP_MAX, 3)[mine[int(r.integers(len(mine)))]]]
        if h.chance(0.6):  # a while of looking about level: the tool takes the floor in front
            h.level = t + int(r.integers(60, 240))
        turn = h.look_at(a, h.target, 0.08)
        if t < h.level:
            turn = [h.drift()[0], max(-0.08, min(0.08, 0.1 - float(a["pitch"][self.e, p])))]
        bits = h.walk(0.85, 0.1)
        if h.chance(0.9) and mine_at(a, self.e, p):  # through one: beside it, on it, in the air over it
            cells = mine_at(a, self.e, p)
            c = cells[int(r.integers(len(cells)))]
            at = (c[0] + r.uniform(-0.9, 0.9), c[1] + r.uniform(0.38, 1.3), c[2] + r.uniform(-0.9, 0.9))
            d = [c[k] - at[k] - (EYE if k == 1 else 0.0) for k in range(3)]
            self.events.append(move(t, p, at, math.atan2(-d[0], -d[2]), math.atan2(d[1], math.hypot(d[0], d[2]))))
            h.target, h.level = c, 0
            bits |= EQUIP_BAT
            for k in (3, 60, 130):
                h.after(t + k, ATTACK if r.random() < 0.6 else HEAVY)
        if h.chance(0.08):
            bits |= THROW  # fists don't teleport
            h.after(t + 5, THROW_RELEASE)
        if h.chance(3):
            bits |= EQUIP_TELEPORT[int(r.integers(3))]
            h.after(t + 1 + int(r.integers(0, 30)), ATTACK if r.random() < 0.6 else HEAVY)
        if h.chance(1):
            bits |= ATTACK if r.random() < 0.6 else HEAVY
        if h.chance(0.4):
            bits |= (EQUIP_BAT, EQUIP_BUILD, WHEEL_DOWN, WHEEL_UP)[int(r.integers(4))]
        if h.chance(0.3):
            bits |= RAMP_KEY
        return bits, turn


class Capture(Kind):
    """Capturing the other's teleports: whole captures, broken off ones, and going through what was won."""

    name = "capture"
    seconds = 25.0

    def scene(self):
        self.goods = [BUY_CROSS, BUY_CROSS, BUY_ORTHO, BUY_ORTHO, BUY_ZONE, BUY_ZONE, BUY_BAT, BUY_IMPULSE]
        self.platform(7, 10, -2, 2)
        self.platform(13, 16, -2, 2)
        self.respawned(FRESH, [((8.0, -0.5, 0.0), 0.0), ((15.0, -0.5, 0.0), 0.0)])
        self.calm = self.rng.random() < 0.6  # else they fight over them

    def act(self, a, t, p, h):
        r, e = self.rng, self.e
        me = [float(v) for v in a["pos"][e, p]]
        if t < self.ready:
            return 0, [0.0, 0.0]
        cells = a["tp_cell"][e].reshape(C.TP_MAX, 3)
        placed = [i for i in range(C.TP_MAX) if a["tp_state"][e, i] == 2]
        theirs = [i for i in placed if a["tp_owner"][e, i] != p + 1]
        if (me[1] < -3 or me[0] < 5 or me[0] > 18) and h.chance(4):
            self.events.append(move(t, p, (r.choice([7, 8, 9, 10, 13, 14, 15, 16]), -0.55, r.uniform(-2, 2)), float(r.uniform(-3, 3))))
        if theirs and h.held_left <= 0 and h.chance(0.8):  # beside one, somewhere round the edge of its reach
            c = cells[theirs[int(r.integers(len(theirs)))]]
            self.events.append(move(t, p, (c[0] + r.uniform(-1.3, 1.3), -0.55, c[2] + r.uniform(-1.3, 1.3)), float(r.uniform(-3, 3))))
            h.held, h.held_left = CAPTURE, int(r.integers(300, 900))
            h.keys_left = 0
        if h.chance(0.3):
            h.held, h.held_left = CAPTURE, int(r.integers(5, 600))
        bits = h.holding()
        if bits:
            q = [float(v) for v in a["pos"][e, 1 - p]]
            near = math.dist(me, q) < 1.6
            still = h.keys_left <= 0 and not h.chance(0.15)  # mostly stands there
            turn = h.look_at(a, q, 0.12, 0.02) if near else h.drift()
            if not still:
                bits |= h.walk(0.4, 0.1)
            if near and h.chance(0.4 if self.calm else 3):
                bits |= ATTACK if r.random() < 0.6 else HEAVY
            return bits, turn
        if h.target is None or h.chance(1.5):
            x0 = 7 if r.random() < 0.5 else 13
            h.target = (x0 + int(r.integers(0, 4)), -1.0, int(r.integers(-2, 3)))
            if placed and r.random() < 0.4:
                h.target = [float(v) for v in cells[placed[int(r.integers(len(placed)))]]]
        turn = h.look_at(a, h.target, 0.08)
        bits = h.walk(0.6, 0.1)
        if h.chance(5):
            bits |= EQUIP_TELEPORT[int(r.integers(3))]
            h.after(t + 1 + int(r.integers(0, 30)), ATTACK if r.random() < 0.9 else HEAVY)
        if h.chance(0.3):  # what was bought again after losing some
            good = int(r.integers(BUY_CROSS, BUY_ZONE + 1))
            bits |= buy(good)
        if h.chance(0.05):
            self.events.append({"tick": t, "kind": "health", "player": p, "health": 5.0})
        return bits, turn


WALL_STARTS = [((16.0, 0.3, 7.1), -1.57), ((16.0, 0.3, 7.9), 1.57), ((11.5, 1.2, -2.9), -1.57), ((11.5, 1.2, -2.1), 1.57),
               ((20.0, 2.2, 2.1), -1.57), ((20.0, 2.2, 2.9), 1.57), ((24.0, 0.3, -7.1), 1.57), ((28.5, 1.2, 2.9), 1.57)]


class Walls(Kind):
    """Latching, running, slipping, springing off, bumping into and hitting walls."""

    name = "walls"

    def scene(self):
        self.platform(12, 18, 5, 9, owners=(1,))
        self.platform(22, 28, -9, -5, owners=(2,))
        self.respawned(FRESH, [((16.0, -0.5, 7.0), 0.0), ((24.0, -0.5, -7.0), 0.0)])

    def act(self, a, t, p, h):
        r = self.rng
        if t >= self.ready and h.chance(0.9):
            (x, y, z), yaw = WALL_STARTS[int(r.integers(len(WALL_STARTS)))]
            at = (x + r.normal(0, 0.4), y + r.uniform(-0.5, 0.6), z + r.normal(0, 0.12))
            self.events.append(move(t, p, at, yaw + float(r.normal(0, 0.5)), float(r.uniform(-0.6, 0.2))))
            h.keys, h.keys_left = FORWARD | (LEFT if r.random() < 0.5 else RIGHT) * int(r.random() < 0.6), int(r.integers(20, 90))
        bits = h.walk(0.8, 0.3, 0.05) | self.weapons(a, t, h, 0.5)
        if h.chance(1.5):
            bits |= JUMP
        if h.chance(1.0):
            bits |= ATTACK if r.random() < 0.5 else HEAVY
        return bits, h.drift()


class Run(Kind):
    """Bunny hops, slides, impulse flights, falls and late jumps over gaps."""

    name = "run"

    def scene(self):
        self.goods = [BUY_SLIDE, BUY_SLIDE, BUY_SLIDE, BUY_IMPULSE, BUY_IMPULSE, BUY_BAT]
        for x in range(1, LAST):
            for z in range(-2, 3):
                if self.rng.random() < 0.72:
                    self.events.append(piece(1, (x, -1, z), 1 + int(self.rng.integers(2))))
        for _ in range(6):
            x, z = int(self.rng.integers(2, LAST - 2)), int(self.rng.integers(-2, 3))
            d = ("1,0,0", "-1,0,0", "0,0,1", "0,0,-1")[int(self.rng.integers(4))]
            self.events.append(piece(1, (x, 0, z), 1, "ramp:" + d))
        self.respawned(FRESH, [((0.0, -0.5, 0.0), -1.57), ((float(LAST), -0.5, 0.0), 1.57)])
        self.goal = [float(LAST), 0.0]

    def act(self, a, t, p, h):
        r = self.rng
        x = float(a["pos"][self.e, p, 0])
        if abs(x - self.goal[p]) < 1.5:
            self.goal[p] = float(LAST) - self.goal[p]
        turn = h.look_at(a, (self.goal[p], -0.6 + math.sin(t / 90) * 2, math.sin(t / 70 + p) * 2), 0.05)
        bits = h.walk(0.95, 0.6)
        if r.random() < 0.3 and a["on_floor"][self.e, p]:
            bits |= JUMP
        if h.chance(0.8):
            bits |= SLIDE
        if h.chance(0.7):  # an impulse at the own feet
            bits |= EQUIP_IMPULSE
            h.after(t + 1, ATTACK)
            h.after(t + 6, RELEASE)
            h.target = t
        if h.target is not None and t - h.target < 7:
            turn[1] = max(-0.3, -1.45 - float(a["pitch"][self.e, p]))
        return bits, turn


class Edge(Kind):
    """Walking off, being hit off, and floors dug away or broken, on little islands."""

    name = "edge"
    seconds = 16.0

    def scene(self):
        self.goods = [BUY_IMPULSE, BUY_IMPULSE]
        for x in range(8, 15):
            for z in range(-2, 3):
                if self.rng.random() < 0.6:
                    self.events.append(piece(1, (x, -1, z), 1 + int(self.rng.integers(2))))
        for z in (-1, 1):
            d = ("1,0,0", "-1,0,0", "0,0,1", "0,0,-1")[int(self.rng.integers(4))]
            self.events.append(piece(1, (11, 0, z), 1, "ramp:" + d))
        self.platform(10, 12, 0, 0)
        self.respawned(FRESH, [((10.0, -0.5, 0.0), -1.57), ((12.0, -0.5, 0.0), 1.57)])
        self.digs = [0, 0]

    def act(self, a, t, p, h):
        if t < self.ready:
            return 0, [0.0, 0.0]
        q = 1 - p
        if self.digs[p] > t:  # its own floor, or what it has just left
            at = a["pos"][self.e, p]
            turn = h.look_at(a, (float(at[0]), float(at[1]) - 3.0, float(at[2])), 0.2)
            return HEAVY if h.chance(5) else (JUMP if h.chance(1) else 0), turn
        if h.chance(0.35):
            self.digs[p] = t + int(h.rng.integers(60, 200))
        bits = h.walk(0.8, 0.3)
        if h.chance(2.5):
            bits |= HEAVY if h.rng.random() < 0.6 else ATTACK
        bits |= self.weapons(a, t, h, 0.4)
        if h.chance(0.6):  # handed out on the next return
            bits |= buy((BUY_SLIDE, BUY_IMPULSE, BUY_SMOKE, BUY_CROSS)[int(h.rng.integers(4))])
        near = float(np.linalg.norm(a["pos"][self.e, p] - a["pos"][self.e, q])) < 2.5
        low = -0.9 if h.rng.random() < 0.5 and not near else 0.0
        return bits, h.look_at(a, a["pos"][self.e, q] + np.array([0.0, low, 0.0]), 0.08, 0.02)


class Mints(Kind):
    """Bridges to the mints, cut and mended, and what they pay."""

    name = "mints"
    seconds = 25.0
    rich = 0

    def scene(self):
        self.goods = [BUY_BAT]
        r = self.rng
        paths = [
            [(x, -1, 0) for x in range(1, 10)] + [(9, -1, -z) for z in range(1, 5)],
            [(x, -1, 0) for x in range(1, 17)] + [(16, -1, z) for z in range(1, 6)],
            [(x, -1, -4) for x in range(1, 10)],  # from the end of the flag row
            [(x, -1, 0) for x in range(1, 19)] + [(19, 0, 0)],  # up to the centre one
        ]
        for i, path in enumerate(paths):
            for team in (0, 1):
                owner = 1 + (team if r.random() < 0.8 else 1 - team)
                start = int(r.integers(1, 400))
                for k, (x, y, z) in enumerate(path):
                    cell = (x, y, z) if team == 0 else (LAST - x, y, -z)
                    ramp = (("ramp:-1,0,0" if team else "ramp:1,0,0"),) if y == 0 else ()
                    self.events.append(piece(start + k * int(r.integers(1, 12)), cell, owner, *ramp))
        for z in range(1, 11):  # from one mint to the other side's
            self.events.append(piece(900 + z, (31, -1, 5 - z), 1 + int(r.integers(2))))
        for x, y, z in [(16 + k, -1, 0) for k in range(1, 6)]:
            self.events.append(piece(int(r.integers(1, 2000)), (x, y, z), 1 + int(r.integers(2))))
        self.events.append(piece(500, (2, 0, 1), 1, "ramp:0,0,1"))
        self.events.append(piece(501, (2, 0, 2), 1))
        self.respawned(FRESH, [((1.0, -0.5, 0.0), -1.5), ((LAST - 1.0, -0.5, 0.0), 1.5)])

    def act(self, a, t, p, h):
        r = self.rng
        if h.target is None or h.chance(0.5):
            h.target = (float(r.integers(1, LAST - 1)), -1.0, float(r.integers(-4, 5)))
            if t > self.ready and r.random() < 0.6:
                x, z = h.target[0], h.target[2]
                self.events.append(move(t, p, (x + 0.6, -0.4, 0.0), 0.0, -0.8))
        turn = h.look_at(a, h.target, 0.1)
        bits = h.walk(0.3, 0.05)
        if h.chance(3):
            bits |= HEAVY if r.random() < 0.5 else ATTACK
        if h.chance(0.5):
            bits |= (EQUIP_BAT, FLOOR_KEY)[int(r.integers(2))]
        return bits, turn


class Flags(Kind):
    """Taking, carrying, dropping, returning and capturing; the end of a match."""

    name = "flags"
    seconds = 30.0

    def scene(self):
        self.platform(1, LAST - 1, -1, 1)
        for x0 in (1, LAST - 2):  # as wide as the flag row at both ends
            self.platform(x0, x0 + 1, -4, -2)
            self.platform(x0, x0 + 1, 2, 4)
        self.goods = [BUY_BAT, BUY_IMPULSE]
        self.row = [int(self.rng.choice(ROW)) for _ in range(2)]
        if self.rng.random() < 0.5:
            self.events.append(piece(1, (11, 0, 0), 1, "ramp:1,0,0"))
            self.events.append(piece(1, (12, 0, 0), 1))
        self.respawned(FRESH, [((3.0, -0.5, 0.0), -1.5), ((LAST - 3.0, -0.5, 0.0), 1.5)])
        self.leader = int(self.rng.integers(2))
        if self.rng.random() < 0.7:  # the next capture wins
            self.events.append({"tick": 60, "kind": "points", "player": self.leader, "points": C.CAPTURES_TO_WIN - 1})

    def act(self, a, t, p, h):
        r = self.rng
        carrying = a["flag_state"][self.e, 1 - p] == 1
        lies = [float(v) for v in a["flag_pos"][self.e, (1 - p) * 3 : (1 - p) * 3 + 3]]
        goal = HOME[p] if carrying else lies
        q = 1 - p
        there = [float(v) for v in a["pos"][self.e, q]]
        me = [float(v) for v in a["pos"][self.e, p]]
        if h.chance(0.3):
            self.row[p] = int(r.choice(ROW))
        if a["flag_state"][self.e, 1 - p] == 0 or carrying and h.chance(20):  # any floor of theirs; home, only the middle
            goal = (goal[0], goal[1], float(self.row[p]))
        if a["flag_state"][self.e, p] == 2 and p != self.leader and r.random() < 0.7:
            goal = [float(v) for v in a["flag_pos"][self.e, p * 3 : p * 3 + 3]]
        if h.chance(0.25 if p == self.leader else 0.1) and t > self.ready:
            x = goal[0] + (2.0 if goal[0] < LAST / 2 else -2.0)
            self.events.append(move(t, p, (x, -0.5, goal[2] + r.uniform(-0.8, 0.8)), 0.0))
        near = math.dist(me, there) < 1.6
        turn = h.look_at(a, there if near and p != self.leader else (goal[0], goal[1] + 0.4, goal[2]), 0.15, 0.01)
        bits = h.walk(0.95, 0.1)
        if near and h.chance(4):
            bits |= HEAVY if r.random() < 0.5 else ATTACK
        if h.chance(0.12):  # jump off with it
            self.events.append(move(t, p, (me[0], me[1], 1.7), 3.14))
        if h.chance(0.15):
            self.events.append({"tick": t, "kind": "health", "player": p, "health": 5.0})
        if h.chance(0.3):
            bits |= (EQUIP_IMPULSE, EQUIP_BAT)[int(r.integers(2))]
        return bits, turn


class Match(Kind):
    """A whole match from its first tick: buying, bridging, fighting, capturing."""

    name = "match"
    seconds = 60.0
    rich = 0

    def scene(self):
        self.goods = []
        self.buy_time = float(self.rng.choice([0.0, 2.0]))
        self.poked = [0, 0]

    def act(self, a, t, p, h):
        r, e = self.rng, self.e
        bits = 0
        if h.chance(1.2):
            g = int(r.integers(GOODS))
            bits |= buy(g) if r.random() < 0.85 else 1 << (REFUND_SHIFT + g)
        carrying = a["flag_state"][e, 1 - p] == 1
        goal = HOME[p] if carrying else [float(v) for v in a["flag_pos"][e, (1 - p) * 3 : (1 - p) * 3 + 3]]
        me = [float(v) for v in a["pos"][e, p]]
        there = [float(v) for v in a["pos"][e, 1 - p]]
        gap = math.dist(me, there)
        if gap < 1.8:
            turn = h.look_at(a, there, 0.12, 0.02)
            if h.chance(5):
                bits |= ATTACK if r.random() < 0.6 else HEAVY
            if a["item"][e, p] != BAT and h.chance(6):
                bits |= EQUIP_BAT
        else:
            way = 1.0 if goal[0] > me[0] else -1.0
            z = 0.0 if abs(goal[0] - me[0]) < 6 else math.sin(t / 400 + self.e + p) * 1.5
            turn = h.look_at(a, (me[0] + way * 1.1, me[1] - 0.6, z), 0.06, 0.004)
        bits |= h.walk(0.97, 0.12, 0.02) | h.holding()
        if h.held_left <= 0:
            if r.random() < 0.08 and gap > 1.8:
                ramp = r.random() < 0.12
                ticks = int(r.integers(40, 500)) if not ramp else int(r.integers(2, 60))
                bits |= (RAMP_KEY | h.hold(HOLD_RAMP, ticks)) if ramp else (FLOOR_KEY | h.hold(HOLD_FLOOR, ticks))
        if gap < 8:
            bits |= self.weapons(a, t, h, 0.3)
        if h.chance(0.1):
            bits |= EQUIP_TELEPORT[int(r.integers(3))]
            h.after(t + 3, ATTACK)
        return bits, turn


class Chaos(Kind):
    """Every key at random, bought things and all."""

    name = "chaos"

    def scene(self):
        self.goods = [int(self.rng.integers(GOODS)) for _ in range(16)]
        self.buy_time = float(self.rng.choice([0.0, 0.5]))
        self.platform(1, 5, -2, 2, owners=(1, 1, 2))
        self.platform(LAST - 5, LAST - 1, -2, 2, owners=(2, 2, 1))
        self.respawned(150, [((2.0, -0.5, 0.0), 0.0), ((4.0, -0.5, 0.0), 0.0)])

    def act(self, a, t, p, h):
        bits = h.walk(0.6, 0.3, 0.1) | h.holding()
        if h.chance(12):
            b = int(self.rng.integers(5, 40))
            if self.rng.random() < 0.05:
                bits |= h.hold(CAPTURE, int(self.rng.integers(1, 700)))
            elif b in (16, 17, 18, 19):
                bits |= h.hold(1 << b, int(self.rng.integers(1, 200)))
            else:
                bits |= 1 << b
        return bits, h.drift()


KINDS = {k.name: k for k in (Fight, Build, Teleport, Capture, Walls, Run, Edge, Mints, Flags, Match, Chaos)}


def play(kinds: list, seed: int, watch=None, only=None) -> list:
    """Makes one clip per entry of `kinds` (names), or just number `only`.
    `watch(m, i, t)` is called after every tick's physics."""
    clips = [None] * len(kinds)
    for i, name in enumerate(kinds):
        if only is None or only == i:
            rng = np.random.default_rng([seed, i])
            k = KINDS[name](rng, 0)
            ticks = int(k.seconds * C.TICKS_PER_SECOND)
            m = NativeMatch(1, slots=1024, threads=1, respawn_delay=k.respawn_delay, buy_time=k.buy_time)
            a = m.arrays()
            bits = np.zeros((ticks, 2), dtype=np.int64)
            turn = np.zeros((ticks, 2, 2))
            events = []
            for t in range(ticks):
                for p in (0, 1):
                    b, d = k.input(a, t, p)
                    bits[t, p] = b
                    turn[t, p] = d
                now = [ev for ev in k.events if ev["tick"] == t]
                k.events = [ev for ev in k.events if ev["tick"] > t]
                for ev in now:
                    apply_event(m, 0, ev)
                events += now
                m.step(bits[t : t + 1], turn[t : t + 1, :, 0], turn[t : t + 1, :, 1])
                if watch:
                    watch(m, i, t)
                m.run_timers()
            clips[i] = Clip(bits=bits, dyaw=turn[..., 0], dpitch=turn[..., 1], match=True, respawn_delay=k.respawn_delay,
                            buy_time=k.buy_time, events=events, name=name)
    return clips
