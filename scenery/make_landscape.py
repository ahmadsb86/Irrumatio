"""Makes the land far below the arena: models/land.obj, models/land_water.obj,
models/land_glow.obj and scenery/landscape.tscn.

    python scenery/make_landscape.py     (then: sh models/import.sh)

A backdrop, never a place to stand: calm and dark under the arena, hills and trees
further out, two rings of mountains that end in the haze. Both ends of the arena get
the same kind of view. Nothing is worked out in the game: the ground, the big rocks
and every long shadow (drawn as darker ground, since the sun's real shadows end 38 m
from the camera) are one mesh, and the trees and stones are MultiMeshes placed here.

The big rocks are models/land_*.obj, made from models/src by models/build.py. Metres,
Y up. Numbers to turn: the ones in capitals.
"""

import math
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
MODELS = ROOT / "models"
sys.path.insert(0, str(MODELS))
import build  # noqa: E402  (models/build.py)
import plants  # noqa: E402  (scenery/plants.py)

RNG = np.random.default_rng(11)  # for plants.py alone, so new hills never move its trees
OWN = np.random.default_rng(23)
MIDDLE = np.array([11.5, 0.0])  # of the arena, x and z
TO_SUN = np.array([0.312, 0.407, -0.858])  # as the Sun node in Main.tscn
FLOOR = -37.0  # the ground under the arena
WATER = -37.6
EDGE = 470.0
LIP = 1.4  # metres from the water to the top of its low bank
RIVER_END = 262.0  # metres from the middle, both ways
SHADOW = np.array([0.36, 0.5, 0.64])  # what a shadow does to the ground's colour
HALF_SHADOW = (1 + SHADOW) / 2  # its soft rim, round the big rocks' shadows

GRASS = build.rgb("#17796a")
GRASS_DARK = build.rgb("#0f4f59")
MOSS = build.rgb("#3f8a58")
OLIVE = build.rgb("#5f8a45")
DRY = build.rgb("#8a8350")
RUST = build.rgb("#77584f")
DAMP = build.rgb("#173f45")
ROCK = build.rgb("#7f5570")
ROCK_DARK = build.rgb("#56466a")
ROCK_PALE = build.rgb("#9c6a74")
CAVE_LIGHT = build.rgb("#f08a45")

# Big rocks: model, x, z, height of its foot, size, turn in degrees.
ROCKS = [
    ("land_mesa", 152.0, -58.0, -32.0, 1.15, 20.0),
    ("land_spire", -126.0, -62.0, -32.0, 1.2, -15.0),
    ("land_mesa", -150.0, 95.0, -30.0, 0.8, 200.0),
    ("land_spire", 168.0, 88.0, -30.0, 0.85, 120.0),
    ("land_crag", 11.5, -92.0, -36.5, 1.0, 0.0),
]


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


LATTICE = np.random.default_rng(5).uniform(-1, 1, (64, 64))


def noise(x, z, size, shift=0.0):
    """Smooth hills between -1 and 1, `size` metres apart."""
    x, z = np.asarray(x) / size + 31.7 + shift, np.asarray(z) / size + 17.3 - shift
    i, j = np.floor(x).astype(int), np.floor(z).astype(int)
    u, v = smooth(0, 1, x - i), smooth(0, 1, z - j)
    at = lambda a, b: LATTICE[(i + a) % 64, (j + b) % 64]  # noqa: E731
    return (at(0, 0) * (1 - u) + at(1, 0) * u) * (1 - v) + (at(0, 1) * (1 - u) + at(1, 1) * u) * v


def from_middle(x, z):
    return np.hypot(x - MIDDLE[0], z - MIDDLE[1])


def from_arena(x, z):
    return np.hypot(np.maximum(np.maximum(-x, x - 23), 0), np.maximum(np.abs(z) - 10, 0))


def river_line(x):
    """It bends toward the arena before the mesa and the spire, then runs off behind them."""
    away = np.abs(x - 11.5)
    return -53 + 7 * np.sin((x - 11.5) / 34) + 34 * smooth(62, 132, away) - 70 * smooth(155, 262, away)


def river_half(x):
    away = np.abs(x - 11.5)
    return (4.5 + 10 * np.exp(-((away / 24) ** 2)) + 3 * smooth(60, 140, away) + 1.5 * noise(x, 0, 11, 70)) * (1 - smooth(225, RIVER_END, away))


def from_river(x, z):
    """Metres to the bank, below 0 in the water."""
    return np.abs(z - river_line(x)) - river_half(x)


def ring_of_peaks(radius, count, low, high, width):
    """Mountains round the arena, each with two lower shoulders: x, z, height, width,
    where the ridges run (their number and turn) and the height it is cut flat at."""
    out = []
    for i in range(count):
        a = (i + OWN.uniform(-0.3, 0.3)) * math.tau / count
        r = radius * OWN.uniform(0.92, 1.1)
        x, z, tall = MIDDLE[0] + r * math.cos(a), r * math.sin(a), OWN.uniform(low, high)
        wide = width * OWN.uniform(0.85, 1.2) * (0.65 + 0.35 * tall / high)
        ridges, flat = OWN.integers(3, 6), 0.6 if i % 5 == 2 else 9.0
        out.append((x, z, tall, wide, ridges, OWN.uniform(0, math.tau), flat * tall))
        side = a + math.pi / 2 + OWN.uniform(-0.5, 0.5)
        for way, near in ((1, OWN.uniform(0.4, 0.6)), (-1, OWN.uniform(0.4, 0.6))):
            px, pz = x + way * near * wide * math.cos(side), z + way * near * wide * math.sin(side)
            out.append((px, pz, tall * OWN.uniform(0.45, 0.8), wide * 0.62, 3, OWN.uniform(0, math.tau), 999.0))
    return out


PEAKS = ring_of_peaks(255, 15, 30, 62, 62) + ring_of_peaks(390, 17, 60, 118, 104)


def mountains(x, z):
    """Height above the plain. Ridges run down from each top, or it would be a cone."""
    out = np.zeros_like(x)
    for px, pz, tall, wide, ridges, turn, flat in PEAKS:
        dx, dz = x - px, z - pz
        away = np.hypot(dx, dz)
        hit = np.flatnonzero(away < wide * 1.4)
        a = np.arctan2(dz[hit], dx[hit]) + 0.012 * away[hit]
        spread = 1 + 0.26 * np.abs(np.sin(ridges * a / 2 + turn)) ** 0.7 * 2 - 0.3 + 0.1 * np.sin(7 * a + 2 * turn)
        near = np.maximum(1 - away[hit] / (wide * spread), 0)
        out[hit] = np.maximum(out[hit], np.minimum(tall * near**1.25, flat + 3 * near))
    return out


def ground(x, z):
    x, z = np.asarray(x, float), np.asarray(z, float)
    r = from_middle(x, z)
    h = FLOOR + 9 * smooth(45, 180, r)
    h = h + noise(x, z, 46) * (1.2 + 6.5 * smooth(35, 120, r)) + noise(x, z, 17, 9) * (0.5 + 1.3 * smooth(30, 90, r))
    mountain = mountains(x, z)
    h = h + mountain * (1 + 0.16 * noise(x, z, 27, 13)) + 0.07 * mountain * noise(x, z, 13, 25)
    for _, px, pz, foot, size, _ in ROCKS:
        h = h + (foot + 1.0 - h) * (1 - smooth(16 * size, 42 * size, np.hypot(x - px, z - pz)))
    h = np.maximum(h, WATER + 0.7)
    # A wide valley down to a low lip, then the bed. The lip keeps the water's edge crisp.
    bank, away = from_river(x, z), np.abs(x - 11.5)
    valley = (1 - smooth(1.5, 20 + 26 * smooth(50, 140, away), bank)) * (1 - smooth(RIVER_END - 20, RIVER_END + 12, away))
    h = h + (WATER + 0.55 - h) * valley
    wet = away < RIVER_END
    h = np.where(wet & (bank < LIP), WATER + (h - WATER) * np.clip(bank / LIP, 0, 1), h)
    return np.where(wet & (bank < 0), WATER - 1.4 * smooth(0, 4, -bank), h)


# ---- Triangles over scattered points ----


def scatter():
    """Points of the ground: close together near the arena, wide apart far away."""
    fixed = []
    x = MIDDLE[0] - RIVER_END + 6
    while x < MIDDLE[0] + RIVER_END - 6:
        for side in (-1, 1):
            for off in (0, LIP):
                fixed.append((x, river_line(x) + side * (river_half(x) + off)))
        x += np.interp(abs(x - MIDDLE[0]), [90, 220], [3.2, 6.5])
    for px, pz, _, wide, ridges, turn, _ in PEAKS:
        fixed.append((px, pz))
        for k in range(ridges):  # corners along each ridge keep its edge sharp
            for share in (0.25, 0.5, 0.75):
                a = ((k + 0.5) * math.pi - turn) * 2 / ridges - 0.012 * share * wide
                fixed.append((px + share * wide * math.cos(a), pz + share * wide * math.sin(a)))
    fixed += [(EDGE * math.cos(a), EDGE * math.sin(a)) for a in np.linspace(0, math.tau, 48, endpoint=False)]
    points = np.empty((20000, 2))
    room = np.full(len(points), 1.6)
    n = 0
    for p in fixed:
        if np.hypot(*p) <= EDGE + 0.1 and (n == 0 or np.hypot(*(points[:n] - p).T).min() > 1.0):
            points[n], n = p, n + 1
    first = n
    for _ in range(90000):
        a, r = OWN.uniform(0, math.tau), EDGE * OWN.uniform(0, 1) ** 0.7
        p = MIDDLE + r * np.array([math.cos(a), math.sin(a)])
        gap = np.interp(r, [0, 45, 90, 200, 330, 430, 470], [5.4, 4.7, 5.2, 9.5, 17.0, 26.0, 40.0])
        away = np.hypot(points[:n, 0] - p[0], points[:n, 1] - p[1])
        if np.hypot(*p) < EDGE * 0.97 and np.all(away > np.maximum(room[:n], gap * 0.45)) and away[first:].min(
            initial=1e9
        ) > gap:
            points[n], room[n], n = p, gap * 0.45, n + 1
    return points[:n]


def triangulate(p):
    """Delaunay triangles, adding one point at a time."""
    big = np.array([[-5000.0, -4000.0], [5000.0, -4000.0], [0.0, 6000.0]])
    p, n = np.vstack([p, big]), len(p)

    def circle(tri):
        a, b, c = p[tri[:, 0]], p[tri[:, 1]], p[tri[:, 2]]
        d = 2 * (a[:, 0] * (b[:, 1] - c[:, 1]) + b[:, 0] * (c[:, 1] - a[:, 1]) + c[:, 0] * (a[:, 1] - b[:, 1]))
        aa, bb, cc = (a**2).sum(1), (b**2).sum(1), (c**2).sum(1)
        x = (aa * (b[:, 1] - c[:, 1]) + bb * (c[:, 1] - a[:, 1]) + cc * (a[:, 1] - b[:, 1])) / d
        y = (aa * (c[:, 0] - b[:, 0]) + bb * (a[:, 0] - c[:, 0]) + cc * (b[:, 0] - a[:, 0])) / d
        return np.stack([x, y, (a[:, 0] - x) ** 2 + (a[:, 1] - y) ** 2], 1)

    tris = np.array([[n, n + 1, n + 2]])
    circles = circle(tris)
    for i in range(n):
        inside = (circles[:, 0] - p[i, 0]) ** 2 + (circles[:, 1] - p[i, 1]) ** 2 < circles[:, 2]
        bad = tris[inside]
        edges = {tuple(e) for t in bad for e in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0]))}
        new = np.array([(a, b, i) for a, b in sorted(edges) if (b, a) not in edges])
        tris, circles = np.vstack([tris[~inside], new]), np.vstack([circles[~inside], circle(new)])
    return tris[(tris < n).all(1)]


def upward(tris):
    """The same triangles, each seen from above."""
    flip = build.normals_of(tris)[:, 1] < 0
    tris[flip] = tris[flip][:, ::-1]
    return tris


# ---- Colours ----


def mix(a, b, t):
    return a + (b - a) * np.asarray(t)[:, None]


def strata(y, x, z):
    """Which layer of rock shows at a height, 0 to 1: the same bands as in the big rocks."""
    layer = np.floor((y + 1.5 * noise(x, z, 60, 80)) / 3.4).astype(int)
    return LATTICE[layer % 64, 7] * 0.5 + 0.5


def paint(tris):
    """A colour for each facet, times soft light and damp for each corner."""
    at, up = tris.mean(1), build.normals_of(tris)[:, 1]
    x, y, z = at.T
    r, bank = from_middle(x, z), from_river(x, z)
    # Near the arena everything stays one dark green, so that the tiles read.
    wild = smooth(26, 80, from_arena(x, z))
    c = mix(np.tile(GRASS_DARK, (len(at), 1)), GRASS, smooth(-0.5, 0.6, noise(x, z, 30, 3)))
    c = mix(c, MOSS, 0.7 * smooth(-0.05, 0.5, noise(x, z, 21, 33)) * (0.25 + 0.75 * wild))
    c = mix(c, OLIVE, 0.6 * smooth(0.15, 0.6, noise(x, z, 38, 21)) * wild)
    c = mix(c, DRY, 0.6 * smooth(0.42, 0.75, noise(x, z, 29, 40) + 0.25 * noise(x, z, 8, 11)) * wild)
    c = mix(c, RUST, 0.55 * smooth(0.42, 0.8, noise(x, z, 24, 55) + 0.2 * noise(x, z, 9, 5)) * wild)
    band = strata(y, x, z)
    stone = mix(np.tile(ROCK_DARK, (len(at), 1)), ROCK, smooth(0.1, 0.6, band))
    stone = mix(stone, ROCK_PALE, 0.7 * smooth(0.7, 0.95, band))
    steep = 0.5 * smooth(0.93, 0.8, up) * smooth(60, 130, r)
    c = mix(c, stone, np.maximum(steep, smooth(-24, -2, y + 5 * noise(x, z, 15, 60))) * smooth(3, 9, bank))
    c = c * (1 + OWN.uniform(-1, 1, len(at)) * (0.045 + 0.05 * wild))[:, None]
    corners = np.repeat(c[:, None], 3, 1).reshape(-1, 3)
    # Hollows are darker and warmer, crests worn pale.
    x, y, z = tris.reshape(-1, 3).T
    low = hollow(x, z)
    corners = corners * (1 - smooth(0.3, 4.5, low)[:, None] * [0.42, 0.34, 0.3])
    corners = mix(corners, build.rgb("#b89a78"), 0.22 * smooth(0.5, 4, -low) * smooth(30, 90, from_arena(x, z)))
    corners = mix(corners, DAMP, 0.75 * smooth(7, 0.5, from_river(x, z)) * (np.abs(x - MIDDLE[0]) < RIVER_END))
    corners = corners * (0.62 + 0.38 * smooth(14, 85, from_arena(x, z)))[:, None]
    # Light falls out of the cave onto the ground before it.
    spill = np.hypot((x - 11.5) / 1.1, (z + 78) / 1.6)
    return mix(corners, CAVE_LIGHT, 0.85 * smooth(12, 2, spill)).reshape(-1, 3, 3)


def hollow(x, z):
    """Metres a place lies below what is round it."""
    here, out = ground(x, z), 0.0
    for reach in (6.0, 15.0):
        ring = [ground(x + reach * math.cos(a), z + reach * math.sin(a)) for a in np.arange(6) * math.tau / 6]
        out = out + (np.mean(ring, 0) - here) / 2
    return out


# ---- Water ----


def water_mesh(dark):
    """The river's own mesh for water.gdshader: triangles, UVs and colours (see there).
    `dark` are the outlines of the big rocks' shadows."""
    x, along, rows = MIDDLE[0] - RIVER_END, 0.0, []
    while x < MIDDLE[0] + RIVER_END:
        rows.append((x, along))
        step = np.interp(abs(x - MIDDLE[0]), [60, 220], [2.3, 5.5])
        along += math.hypot(step, float(river_line(x + step) - river_line(x)))
        x += step
    shake = np.random.default_rng(3)
    across = np.linspace(-1, 1, 10)
    points, uvs = [], []
    for x, along in rows:
        half = river_half(x) + LIP * 0.7
        for i, a in enumerate(across):
            inner = 0 < i < len(across) - 1
            dx, dz = shake.uniform(-0.75, 0.75, 2) * inner
            z = river_line(x) + a * half + dz * half * 0.2
            points.append((x + dx, WATER, z))
            uvs.append((along + dx, -from_river(x + dx, z)))
    points, uvs = np.array(points), np.array(uvs)
    n, index = len(across), []
    for j in range(len(rows) - 1):
        for i in range(n - 1):
            a, b, c, d = j * n + i, j * n + i + 1, (j + 1) * n + i, (j + 1) * n + i + 1
            index += [(a, b, c), (b, d, c)] if shake.uniform() < 0.5 else [(a, b, d), (a, d, c)]
    index = np.array(index)
    tris, uvs = points[index], uvs[index]
    x, _, z = tris.reshape(-1, 3).T
    colours = np.zeros((len(x), 3))
    colours[:, 0] = smooth(15, 3, np.hypot((x - 11.5) / 0.8, (z + 68) / 1.5))
    colours[:, 1] = shake.uniform(0, 1, len(tris)).repeat(3)
    for outline in dark:
        colours[:, 2] = np.maximum(colours[:, 2], smooth(-1.5, 1.5, inside(outline, x, z)))
    return tris, uvs, colours.reshape(-1, 3, 3)


def inside(outline, x, z):
    """Metres inside a convex outline, below 0 outside it."""
    deep = np.full(len(x), 1e9)
    for a, b in zip(outline, np.roll(outline, -1, 0)):
        side = (b[0] - a[0]) * (z - a[1]) - (b[1] - a[1]) * (x - a[0])
        deep = np.minimum(deep, side / np.hypot(*(b - a)))
    return deep


# ---- Models and their shadows ----


def load(name):
    """Triangles and colours of a model made by build.py."""
    v, f = [], []
    for line in (MODELS / f"{name}.obj").read_text().splitlines():
        if line.startswith("v "):
            v.append([float(n) for n in line.split()[1:]])
        elif line.startswith("f "):
            f.append([int(n.split("//")[0]) - 1 for n in line.split()[1:]])
    v = np.array(v)[np.array(f)]
    return v[..., :3], v[..., 3:]


def placed(size, turn, at):
    """A turned and scaled basis (3x3) and its place, for a model."""
    c, s = math.cos(turn), math.sin(turn)
    size = np.broadcast_to(size, 3)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]]) * size, np.array(at, float)


def weathered(shape, tint, foot):
    """A big rock's colours with moss and dust on its ledges, and the ground's green at its foot."""
    up = build.normals_of(shape)[:, 1].repeat(3)
    x, y, z = shape.reshape(-1, 3).T
    high = y - foot
    moss = mix(np.tile(MOSS, (len(x), 1)), build.rgb("#a9826f"), smooth(8, 26, high))
    c = mix(tint.reshape(-1, 3), moss * 0.85, 0.6 * smooth(0.6, 0.9, up) * smooth(-0.7, 0.2, noise(x, z, 7, 4)))
    return mix(c, mix(np.tile(GRASS_DARK, (len(x), 1)), OLIVE, np.full(len(x), 0.4)), 0.6 * smooth(4.5, 0, high)).reshape(-1, 3, 3)


def fallen(name, x, z, size, land):
    """Boulders that have rolled a little way from a big rock: basis and place of each."""
    out = []
    for a in np.arange(9) * math.tau / 9 + OWN.uniform(0, 1):
        reach, big = size * OWN.uniform(26, 30), OWN.uniform(1.6, 4.2)
        bx, bz = x + reach * math.cos(a), z + reach * math.sin(a)
        # Nothing before the cave, and none in the river.
        if from_river(bx, bz) < 4 or (name == "land_crag" and math.sin(a) > 0.3):
            continue
        shape = big * np.array([1, OWN.uniform(0.8, 1.3), 1])
        out.append(placed(shape, OWN.uniform(0, math.tau), (bx, height_on(land, bx, bz) - 0.4, bz)))
    return out


def turn_of(a, b, c):
    return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])


def hull(p):
    p = sorted(map(tuple, np.round(p, 3)))

    def half(points):
        out = []
        for q in points:
            while len(out) > 1 and turn_of(out[-2], out[-1], q) <= 0:
                out.pop()
            out.append(q)
        return out[:-1]

    return np.array(half(p) + half(p[::-1]))


def fewer(p, most):
    """Takes corners off a convex outline, the least noticed first."""
    while len(p) > most:
        a, b = p - np.roll(p, 1, 0), np.roll(p, -1, 0) - p
        p = np.delete(p, np.argmin(np.abs(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0])), 0)
    return p


def rock_shadows(points, foot):
    """Outlines of a big rock's shadow, a few heights at a time so that its shape shows."""
    levels = np.linspace(foot, points[:, 1].max() + 0.01, 7)
    out = []
    for low, high in zip(levels, levels[1:]):
        slab = points[(points[:, 1] >= low - 2.5) & (points[:, 1] < high)]
        out += shadows_of(slab, foot, 0) if len(slab) > 3 else []
    return out


def grown(outline, by):
    ring = by * np.array([(math.cos(a), math.sin(a)) for a in np.arange(8) * math.tau / 8])
    return fewer(hull((outline[:, None] + ring).reshape(-1, 2)), 10)


def shadows_of(points, foot, crown):
    """Outlines on the ground (x, z) of the shadow of a thing: its crown and its stem."""
    fall = (points[:, 1] - foot)[:, None] / TO_SUN[1]
    flat = points[:, [0, 2]] - fall * TO_SUN[[0, 2]]
    high = points[:, 1] - foot > crown
    if crown <= 0:
        return [fewer(hull(flat), 9)]
    low = np.vstack([flat[points[:, 1] - foot < 0.05], flat[high].mean(0) + [[-0.12, 0], [0.12, 0]]])
    return [fewer(hull(flat[high]), 7), fewer(hull(low), 4)]


def drape(outline, land, colours, lift, tone=SHADOW):
    """The part of the ground inside a convex outline, darker and lifted a little."""
    low, high = land[..., [0, 2]].min(1), land[..., [0, 2]].max(1)
    near = np.flatnonzero((high > outline.min(0)).all(1) & (low < outline.max(0)).all(1))
    out, tint = [], []
    # Under the arena even shadows stay faint: nothing there may look like a tile.
    middle = land[near].mean(1)
    faint = smooth(50, 20, from_arena(middle[:, 0], middle[:, 2]))
    # And on steep flanks they would smear into long stains.
    faint = np.maximum(faint, smooth(0.86, 0.7, build.normals_of(land[near])[:, 1]))
    for t, pale in zip(near, faint):
        if pale > 0.95:
            continue
        shape = land[t]
        for i in range(len(outline)):
            a, b = outline[i], outline[(i + 1) % len(outline)]
            side = (b[0] - a[0]) * (shape[:, 2] - a[1]) - (b[1] - a[1]) * (shape[:, 0] - a[0])
            kept = []
            for j in range(len(shape)):
                k = (j + 1) % len(shape)
                if side[j] >= 0:
                    kept.append(shape[j])
                if (side[j] >= 0) != (side[k] >= 0):
                    kept.append(shape[j] + (shape[k] - shape[j]) * side[j] / (side[j] - side[k]))
            shape = np.array(kept)
            if len(shape) < 3:
                break
        for j in range(1, len(shape) - 1):
            tri = shape[[0, j, j + 1]]
            if np.linalg.norm(np.cross(tri[1] - tri[0], tri[2] - tri[0])) > 0.12:
                out.append(tri + [0, lift, 0])
                tint.append(colours[t].mean(0) * (tone + (1 - tone) * pale))
    return out, tint


# ---- Where plants stand ----


def height_on(land, x, z):
    """Height of the ground's triangles, which differ from ground() between corners."""
    a, b, c = land[:, 0], land[:, 1], land[:, 2]
    d = (b[:, 2] - c[:, 2]) * (a[:, 0] - c[:, 0]) + (c[:, 0] - b[:, 0]) * (a[:, 2] - c[:, 2])
    u = ((b[:, 2] - c[:, 2]) * (x - c[:, 0]) + (c[:, 0] - b[:, 0]) * (z - c[:, 2])) / d
    v = ((c[:, 2] - a[:, 2]) * (x - c[:, 0]) + (a[:, 0] - c[:, 0]) * (z - c[:, 2])) / d
    inside = np.flatnonzero((u >= -1e-9) & (v >= -1e-9) & (u + v <= 1 + 1e-9))
    if len(inside) == 0:  # reeds in the shallows, where the ground has no triangles
        return WATER
    t = inside[0]
    return u[t] * a[t, 1] + v[t] * b[t, 1] + (1 - u[t] - v[t]) * c[t, 1]


# ---- Files ----


def save(name, tris, colours):
    path = MODELS / f"{name}.obj"
    colours = np.broadcast_to(colours[:, None], tris.shape) if colours.ndim == 2 else colours
    normals = np.repeat(build.normals_of(tris)[:, None], 3, axis=1)
    build.write(path, tris, normals, np.clip(colours, 0, 1))
    rest = path.read_text().split("\n", 1)[1]
    path.write_text("# Made by scenery/make_landscape.py\n" + rest, newline="\n")


def save_water(tris, uvs, colours):
    """Like build.write, which has no UVs. Godot turns V over, hence 1 - v."""
    lines = ["# Made by scenery/make_landscape.py", "o land_water"]
    lines += [f"v {x:.6g} {y:.5g} {z:.6g} {r:.3g} {g:.3g} {b:.3g}" for (x, y, z), (r, g, b) in zip(tris.reshape(-1, 3), colours.reshape(-1, 3))]
    lines += [f"vt {u:.6g} {1 - v:.5g}" for u, v in uvs.reshape(-1, 2)]
    lines += ["vn 0 1 0"]
    lines += ["f " + " ".join(f"{i + k}/{i + k}/1" for k in range(3)) for i in range(1, tris.size // 3, 3)]
    (MODELS / "land_water.obj").write_text("\n".join(lines) + "\n", newline="\n")


def scene(kinds):
    """scenery/landscape.tscn: the ground, the water and, from plants.py, all that stands on it."""
    head, subs, nodes = plants.scene_parts(kinds)
    files = ["models/clay.tres", "models/clay_glow.tres", "scenery/water.tres"]
    files += ["models/land.obj", "models/land_glow.obj", "models/land_water.obj"]
    own = []
    for i, f in enumerate(files, 1):
        kind = "Material" if f.endswith(".tres") else "ArrayMesh"
        own.append(f'[ext_resource type="{kind}" path="res://{f}" id="{i}"]')
    ground = []
    for name, mesh, material in (("Land", 4, 1), ("Glow", 5, 2), ("Water", 6, 3)):
        ground.append(
            f'[node name="{name}" type="MeshInstance3D" parent="."]\n'
            f'material_override = ExtResource("{material}")\ncast_shadow = 0\nmesh = ExtResource("{mesh}")'
        )
    own.append('[ext_resource type="Script" path="res://scenery/landscape.gd" id="script"]')
    root = '[node name="Landscape" type="Node3D"]\nscript = ExtResource("script")'
    text = "\n\n".join(["[gd_scene format=3]", "\n".join(own + head), *subs, root, *ground, *nodes]) + "\n"
    (ROOT / "scenery" / "landscape.tscn").write_text(text, newline="\n")


def main():
    points = scatter()
    index = triangulate(points)
    corners = np.stack([points[:, 0], ground(*points.T), points[:, 1]], 1)
    tris = upward(corners[index])
    land = tris[(tris[..., 1] > WATER + 0.01).any(1)]
    colours = paint(land)
    parts = [land]
    tints = [colours]
    glow, glow_tints = [], []
    dark, dark_tints = [], []
    over_water = []

    def cast(outline, lift, tone=SHADOW):
        a, b = drape(outline, land, colours, lift, tone)
        dark.extend(a)
        dark_tints.extend(b)

    def shade(points3, foot, crown, lift):
        for outline in shadows_of(points3, foot, crown):
            cast(outline, lift)

    for name, x, z, foot, size, turn in ROCKS:
        basis, at = placed(size, math.radians(turn), (x, foot, z))
        shape, tint = load(name)
        parts.append(shape @ basis.T + at)
        tints.append(weathered(parts[-1], tint, foot))
        outlines = rock_shadows(parts[-1].reshape(-1, 3), foot)
        for outline in outlines:
            cast(outline, 0.12)
            cast(grown(outline, 1.8), 0.06, HALF_SHADOW)
        over_water += outlines
        boulder, grey = load("land_rock")
        for its_basis, its_place in fallen(name, x, z, size, land):
            parts.append(boulder @ its_basis.T + its_place)
            tints.append(weathered(parts[-1], grey * (0.8, 0.62, 0.66) * 1.25, its_place[1]))
            shade(parts[-1].reshape(-1, 3), its_place[1], 0, 0.12)
        if (MODELS / f"{name}_glow.obj").exists():
            shape, tint = load(f"{name}_glow")
            glow.append(shape @ basis.T + at)
            glow_tints.append(tint)
    water = water_mesh(over_water)
    kinds = plants.plant(sys.modules[__name__])
    for kind, all_of in kinds.items():
        shape = load(kind)[0].reshape(-1, 3)
        for basis, at, _ in all_of:
            at[1] = height_on(land, at[0], at[2]) - 0.15
            crown = plants.KINDS[kind]["crown"]
            if crown is not None:
                shade(shape @ basis.T + at, at[1], crown * basis[1, 1], 0.12)
    parts.append(np.array(dark))
    tints.append(np.repeat(np.array(dark_tints)[:, None], 3, 1))
    print(f"ground {len(land)}, water {len(water[0])}, shadows {len(dark)}, " + str({k: len(v) for k, v in kinds.items()}))
    total = sum(map(len, parts)) + sum(map(len, glow)) + len(water[0]) + sum(len(load(k)[0]) * len(v) for k, v in kinds.items())
    print("all triangles:", total)
    save("land", np.concatenate(parts), np.concatenate(tints))
    save("land_glow", np.concatenate(glow), np.concatenate(glow_tints))
    save_water(*water)
    scene(kinds)


if __name__ == "__main__":
    main()
