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

RNG = np.random.default_rng(11)  # plants.py draws from it too
MIDDLE = np.array([11.5, 0.0])  # of the arena, x and z
TO_SUN = np.array([0.312, 0.407, -0.858])  # as the Sun node in Main.tscn
FLOOR = -37.0  # the ground under the arena
WATER = -37.6
EDGE = 470.0
LIP = 1.4  # metres from the water to the top of its low bank
RIVER_END = 262.0  # metres from the middle, both ways
SHADOW = np.array([0.3, 0.46, 0.58])  # what a shadow does to the ground's colour

GRASS = build.rgb("#17796a")
GRASS_DARK = build.rgb("#0f4f59")
OLIVE = build.rgb("#4f8a4e")
RUST = build.rgb("#5f6656")
ROCK = build.rgb("#8c5c66")
ROCK_DARK = build.rgb("#574a66")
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
    """Mountains round the arena: x, z, height, width of each."""
    out = []
    for i in range(count):
        a = (i + RNG.uniform(-0.3, 0.3)) * math.tau / count
        r = radius * RNG.uniform(0.92, 1.1)
        out.append(
            (MIDDLE[0] + r * math.cos(a), r * math.sin(a), RNG.uniform(low, high), width * RNG.uniform(0.8, 1.25))
        )
    return out


PEAKS = ring_of_peaks(255, 21, 22, 46, 54) + ring_of_peaks(390, 21, 52, 96, 92)


def ground(x, z):
    x, z = np.asarray(x, float), np.asarray(z, float)
    r = from_middle(x, z)
    h = FLOOR + 9 * smooth(45, 180, r)
    h = h + noise(x, z, 46) * (1.2 + 6.5 * smooth(35, 120, r)) + noise(x, z, 17, 9) * (0.5 + 1.3 * smooth(30, 90, r))
    mountain = np.zeros_like(h)
    for px, pz, high, width in PEAKS:
        near = 1 - np.hypot(x - px, z - pz) / width
        mountain = np.maximum(mountain, high * np.maximum(near, 0) ** 1.15)
    # Broken flanks, or they would be plain cones.
    h = h + mountain * (1 + 0.3 * noise(x, z, 27, 13)) + 0.12 * mountain * noise(x, z, 13, 25)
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
    fixed += [(px, pz) for px, pz, _, _ in PEAKS]
    fixed += [(EDGE * math.cos(a), EDGE * math.sin(a)) for a in np.linspace(0, math.tau, 48, endpoint=False)]
    points = np.array(fixed)
    room = np.full(len(points), 2.6)
    for _ in range(26000):
        a, r = RNG.uniform(0, math.tau), EDGE * RNG.uniform(0, 1) ** 0.8
        p = MIDDLE + r * np.array([math.cos(a), math.sin(a)])
        gap = np.interp(r, [0, 45, 90, 200, 330, 470], [6.0, 5.2, 6.5, 12.5, 21.0, 40.0])
        away = np.hypot(*(points - p).T)
        if np.hypot(*p) < EDGE * 0.97 and np.all(away > np.maximum(room, gap * 0.5)) and away[len(fixed) :].min(
            initial=1e9
        ) > gap:
            points, room = np.vstack([points, p]), np.append(room, gap * 0.5)
    return points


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


def paint(tris):
    at, up = tris.mean(1), build.normals_of(tris)[:, 1]
    x, y, z = at.T
    r = from_middle(x, z)
    c = mix(np.tile(GRASS_DARK, (len(at), 1)), GRASS, smooth(-0.5, 0.6, noise(x, z, 30, 3)))
    c = mix(c, OLIVE, 0.65 * smooth(0.25, 0.6, noise(x, z, 38, 21)) * smooth(45, 85, r))
    c = mix(c, RUST, 0.45 * smooth(0.3, 0.75, noise(x, z, 26, 40)) * smooth(55, 95, r))
    rock = np.maximum(smooth(-14, 2, y), smooth(0.86, 0.68, up) * smooth(120, 200, r))
    c = mix(c, mix(np.tile(ROCK_DARK, (len(at), 1)), ROCK, smooth(-0.4, 0.5, noise(x, z, 24, 50))), rock)
    c = c * (0.66 + 0.34 * smooth(18, 70, from_arena(x, z)))[:, None]
    c = c * (1 + RNG.uniform(-0.07, 0.07, len(at)))[:, None]
    # Light falls out of the cave onto the ground before it.
    spill = np.hypot((x - 11.5) / 1.1, (z + 78) / 1.6)
    return mix(c, CAVE_LIGHT, 0.85 * smooth(11, 2, spill))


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


def shadows_of(points, foot, crown):
    """Outlines on the ground (x, z) of the shadow of a thing: its crown and its stem."""
    fall = (points[:, 1] - foot)[:, None] / TO_SUN[1]
    flat = points[:, [0, 2]] - fall * TO_SUN[[0, 2]]
    high = points[:, 1] - foot > crown
    if crown <= 0:
        return [fewer(hull(flat), 9)]
    low = np.vstack([flat[points[:, 1] - foot < 0.05], flat[high].mean(0) + [[-0.12, 0], [0.12, 0]]])
    return [fewer(hull(flat[high]), 7), fewer(hull(low), 4)]


def drape(outline, land, colours, lift):
    """The part of the ground inside a convex outline, darker and lifted a little."""
    low, high = land[..., [0, 2]].min(1), land[..., [0, 2]].max(1)
    near = np.flatnonzero((high > outline.min(0)).all(1) & (low < outline.max(0)).all(1))
    out, tint = [], []
    for t in near:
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
                tint.append(colours[t] * SHADOW)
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
    tints = [np.repeat(colours[:, None], 3, 1)]
    glow, glow_tints = [], []
    dark, dark_tints = [], []
    over_water = []

    def shade(points3, foot, crown, lift):
        for outline in shadows_of(points3, foot, crown):
            a, b = drape(outline, land, colours, lift)
            dark.extend(a)
            dark_tints.extend(b)

    for name, x, z, foot, size, turn in ROCKS:
        basis, at = placed(size, math.radians(turn), (x, foot, z))
        shape, tint = load(name)
        parts.append(shape @ basis.T + at)
        tints.append(tint)
        shade(parts[-1].reshape(-1, 3), foot, 0, 0.12)
        over_water += shadows_of(parts[-1].reshape(-1, 3), foot, 0)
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
