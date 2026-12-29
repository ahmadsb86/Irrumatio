"""Makes the land far below the arena: models/land.obj, models/land_glow.obj and
scenery/landscape.tscn.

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

RNG = np.random.default_rng(11)
MIDDLE = np.array([11.5, 0.0])  # of the arena, x and z
TO_SUN = np.array([0.312, 0.407, -0.858])  # as the Sun node in Main.tscn
FLOOR = -37.0  # the ground under the arena
WATER = -37.6
EDGE = 470.0
DROP = 25.0  # the whole land hangs this much lower than the heights in this file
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
    return -53 + 7 * np.sin((x - 11.5) / 34) - 8 * smooth(40, 150, np.abs(x - 11.5))


def river_half(x):
    away = np.abs(x - 11.5)
    return (4.5 + 10 * np.exp(-((away / 24) ** 2))) * (1 - smooth(135, 170, away))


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
    bank = from_river(x, z)
    h = np.maximum(h, WATER + 0.5)
    has_water = 1 - smooth(140, 172, np.abs(x - 11.5))
    return np.where(bank < 0.3, WATER, h + (WATER - h) * (1 - smooth(0, 20, bank)) * has_water)


# ---- Triangles over scattered points ----


def scatter():
    """Points of the ground: close together near the arena, wide apart far away."""
    fixed = []
    x = -140.0
    while x < 163:
        for side in (-1, 1):
            fixed.append((x, river_line(x) + side * river_half(x)))
        x += 4.5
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


def paint_water(tris):
    x, _, z = tris.mean(1).T
    calm, light = build.rgb("#5b8c96"), build.rgb("#c9b3a4")
    c = mix(np.tile(calm, (len(x), 1)), light, np.clip(RNG.uniform(-0.05, 0.4, len(x)), 0, 1) + 0.35 * (RNG.uniform(0, 1, len(x)) > 0.88))
    return mix(c, build.rgb("#ffb866"), 0.75 * smooth(13, 3, np.hypot((x - 11.5) / 0.8, (z + 68) / 1.4)))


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


# ---- Trees and stones ----


def plant():
    """Where every small thing stands: model -> list of (basis, place, tint)."""
    kinds = {k: [] for k in ("tree_coral", "land_tree_far", "land_tree_bare", "land_rock", "land_bush")}
    limit = {"tree_coral": 60, "land_tree_far": 250, "land_tree_bare": 14, "land_rock": 70, "land_bush": 70}
    taken = np.empty((0, 2))
    for _ in range(9000):
        a, r = RNG.uniform(0, math.tau), RNG.uniform(38, 235)
        x, z = MIDDLE + r * np.array([math.cos(a), math.sin(a)])
        clear = from_arena(x, z)
        # The same woods seen from both ends.
        wood = noise(abs(x - 11.5), z, 34, 60) + 0.5 * smooth(60, 110, r)
        if clear < 30 or from_river(x, z) < 3 or np.hypot(x - 11.5, (z + 72) * 0.8) < 13:
            continue
        if any(np.hypot(x - px, z - pz) < 27 * s for _, px, pz, _, s, _ in ROCKS):
            continue
        roll = RNG.uniform()
        if roll < 0.2:
            kind, size, gap = "land_rock", RNG.uniform(0.8, 2.6), 5.0
        elif roll < 0.36:
            kind, size, gap = "land_bush", RNG.uniform(1.2, 2.4), 4.0
        elif wood < 0.12:
            continue
        elif roll < 0.4:
            kind, size, gap = "land_tree_bare", RNG.uniform(1.6, 2.3), 8.0
        else:
            kind = "tree_coral" if r < 100 else "land_tree_far"
            size, gap = RNG.uniform(1.25, 2.1), 6.0
        if kind in ("land_rock", "land_bush") and r > 130 or len(kinds[kind]) >= limit[kind]:
            continue
        if len(taken) and np.hypot(*(taken - [x, z]).T).min() < gap:
            continue
        taken = np.vstack([taken, [x, z]])
        stretch = size * np.array([1, RNG.uniform(0.85, 1.2), 1])
        warm = RNG.uniform(-1, 1)
        tint = np.array([1.0, 0.95 + 0.12 * warm, 0.93 - 0.05 * warm]) * RNG.uniform(0.84, 1.0)
        kinds[kind].append((*placed(stretch, RNG.uniform(0, math.tau), (x, 0, z)), tint))
    return kinds


def height_on(land, x, z):
    """Height of the ground's triangles, which differ from ground() between corners."""
    a, b, c = land[:, 0], land[:, 1], land[:, 2]
    d = (b[:, 2] - c[:, 2]) * (a[:, 0] - c[:, 0]) + (c[:, 0] - b[:, 0]) * (a[:, 2] - c[:, 2])
    u = ((b[:, 2] - c[:, 2]) * (x - c[:, 0]) + (c[:, 0] - b[:, 0]) * (z - c[:, 2])) / d
    v = ((c[:, 2] - a[:, 2]) * (x - c[:, 0]) + (a[:, 0] - c[:, 0]) * (z - c[:, 2])) / d
    t = np.flatnonzero((u >= -1e-9) & (v >= -1e-9) & (u + v <= 1 + 1e-9))[0]
    return u[t] * a[t, 1] + v[t] * b[t, 1] + (1 - u[t] - v[t]) * c[t, 1]


# ---- Files ----


def save(name, tris, colours):
    path = MODELS / f"{name}.obj"
    colours = np.broadcast_to(colours[:, None], tris.shape) if colours.ndim == 2 else colours
    normals = np.repeat(build.normals_of(tris)[:, None], 3, axis=1)
    build.write(path, tris, normals, np.clip(colours, 0, 1))
    rest = path.read_text().split("\n", 1)[1]
    path.write_text("# Made by scenery/make_landscape.py\n" + rest, newline="\n")


def scene(kinds):
    head, subs, nodes = [], [], []
    files = ["scenery/far_clay.tres", "scenery/far_clay_glow.tres", "models/land.obj", "models/land_glow.obj"]
    for i, f in enumerate(files + [f"models/{k}.obj" for k in kinds], 1):
        kind = "Material" if f.endswith(".tres") else "ArrayMesh"
        head.append(f'[ext_resource type="{kind}" path="res://{f}" id="{i}"]')
    for name, mesh, material in (("Land", 3, 1), ("Glow", 4, 2)):
        nodes.append(
            f'[node name="{name}" type="MeshInstance3D" parent="."]\n'
            f'material_override = ExtResource("{material}")\ncast_shadow = 0\nmesh = ExtResource("{mesh}")'
        )
    for i, (kind, all_of) in enumerate(kinds.items(), 5):
        numbers = [np.hstack([np.hstack([b, at[:, None]]).reshape(-1), tint, 1.0]) for b, at, tint in all_of]
        text = ", ".join(f"{n:.4g}" for n in np.concatenate(numbers))
        subs.append(
            f'[sub_resource type="MultiMesh" id="{kind}"]\ntransform_format = 1\nuse_colors = true\n'
            f'mesh = ExtResource("{i}")\ninstance_count = {len(all_of)}\nbuffer = PackedFloat32Array({text})'
        )
        nodes.append(
            f'[node name="{"".join(w.title() for w in kind.removeprefix("land_").split("_"))}" '
            f'type="MultiMeshInstance3D" parent="."]\nmaterial_override = ExtResource("1")\n'
            f'cast_shadow = 0\nmultimesh = SubResource("{kind}")'
        )
    lowered = f"transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, {-DROP:g}, 0)"
    root = f'[node name="Landscape" type="Node3D"]\n{lowered}'
    text = "\n\n".join(["[gd_scene format=3]", "\n".join(head), *subs, root, *nodes]) + "\n"
    (ROOT / "scenery" / "landscape.tscn").write_text(text, newline="\n")


def main():
    points = scatter()
    index = triangulate(points)
    corners = np.stack([points[:, 0], ground(*points.T), points[:, 1]], 1)
    tris = upward(corners[index])
    wet = from_river(*tris.mean(1)[:, [0, 2]].T) < 0
    wet &= np.ptp(tris[..., 1], axis=1) < 0.01
    land, water = tris[~wet], tris[wet]
    colours = paint(land)
    # The two meshes meet along the shore a hair apart: a bed under it hides the gap.
    bed = tris[(tris[..., 1] < WATER + 0.01).any(1)] - [0, 0.3, 0]
    parts = [land, bed]
    tints = [np.repeat(colours[:, None], 3, 1), np.broadcast_to(GRASS_DARK, bed.shape)]
    glow, glow_tints = [water], [np.repeat(paint_water(water)[:, None], 3, 1)]
    dark, dark_tints = [], []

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
        if (MODELS / f"{name}_glow.obj").exists():
            shape, tint = load(f"{name}_glow")
            glow.append(shape @ basis.T + at)
            glow_tints.append(tint)
    kinds = plant()
    crown = {"tree_coral": 2.3, "land_tree_far": 2.1, "land_tree_bare": 2.0}
    for kind, all_of in kinds.items():
        shape = load(kind)[0].reshape(-1, 3)
        for basis, at, _ in all_of:
            at[1] = height_on(land, at[0], at[2]) - 0.15
            if kind != "land_bush":  # too low for one
                shade(shape @ basis.T + at, at[1], crown.get(kind, 0) * basis[1, 1], 0.12)
    parts.append(np.array(dark))
    tints.append(np.repeat(np.array(dark_tints)[:, None], 3, 1))
    print(f"ground {len(land)}, water {len(water)}, shadows {len(dark)}, " + str({k: len(v) for k, v in kinds.items()}))
    total = sum(map(len, parts)) + sum(map(len, glow)) + sum(len(load(k)[0]) * len(v) for k, v in kinds.items())
    print("all triangles:", total)
    save("land", np.concatenate(parts), np.concatenate(tints))
    save("land_glow", np.concatenate(glow), np.concatenate(glow_tints))
    scene(kinds)


if __name__ == "__main__":
    main()
