"""What stands on the land below the arena, and where. Used by make_landscape.py, which
passes itself as `land` (its hills, river, rocks and random numbers).

Trees stand in groves with clearings between them, each grove in its own colour. Between
the trees grow grass, flowers, reeds and stones, thinner and darker the closer they are
to the arena, so that the tiles and players over them stay easy to read.
"""

import math

import numpy as np

CLAY = "res://models/clay.tres"
FOLIAGE = "res://scenery/foliage.tres"
GRASS = "res://scenery/grass.tres"

# model in models/ -> how many at most, its material, and the height its crown starts at,
# for the long shadow drawn on the ground (0 = a lump without a stem, None = no shadow).
# `chunks` cuts a kind into parts of the circle round the arena, each its own node, so that
# what is behind the camera is not drawn.
KINDS = {
    "tree_coral": {"limit": 64, "material": FOLIAGE, "crown": 2.6, "chunks": 4},
    "land_tree_tall": {"limit": 40, "material": FOLIAGE, "crown": 1.8, "chunks": 4},
    "land_tree_wide": {"limit": 24, "material": FOLIAGE, "crown": 2.4},
    "land_tree_far": {"limit": 290, "material": FOLIAGE, "crown": 2.4, "chunks": 4},
    "land_tree_far_tall": {"limit": 140, "material": FOLIAGE, "crown": 1.8, "chunks": 4},
    "land_tree_bare": {"limit": 12, "material": FOLIAGE, "crown": 2.0},
    "land_bush": {"limit": 90, "material": FOLIAGE, "crown": None, "chunks": 4},
    "land_rock": {"limit": 60, "material": CLAY, "crown": 0},
    "land_log": {"limit": 9, "material": CLAY, "crown": None},
    # Ground cover, which weak graphics chips may hide.
    "land_grass": {"limit": 2200, "material": GRASS, "crown": None, "chunks": 8},
    "land_reeds": {"limit": 290, "material": GRASS, "crown": None, "chunks": 4},
    "land_flowers": {"limit": 300, "material": GRASS, "crown": None, "chunks": 4},
    "land_pebbles": {"limit": 400, "material": CLAY, "crown": None, "chunks": 4},
}
COVER = ("land_grass", "land_reeds", "land_flowers", "land_pebbles")
COVER_REACH = 118.0  # metres from the middle; grass.gdshader has sunk it all by 135
COVER_END = 150.0  # visibility_range_end, from the middle of a chunk

# Leaves: factors on the models' coral. Neighbouring groves differ, trees in one hardly.
DEEP_RED = np.array([0.80, 0.56, 0.72])
CORAL = np.array([1.0, 1.0, 1.0])
AMBER = np.array([1.06, 1.42, 0.86])
# Grass, on nearly white blades: a little lighter than the ground of make_landscape.py.
BLADE_DARK = np.array([0.13, 0.38, 0.38])
BLADE = np.array([0.20, 0.53, 0.43])
BLADE_OLIVE = np.array([0.46, 0.62, 0.34])
BLADE_GOLD = np.array([0.80, 0.63, 0.34])
PETALS = [np.array(c) for c in ([1.0, 0.95, 0.86], [1.0, 0.76, 0.36], [0.98, 0.70, 0.56])]


def blend(a, b, t):
    return a + (b - a) * float(t)


def grove_at(land, x, z):
    """Above 0 inside a grove, about 1 in its heart. The same from both ends of the arena."""
    aside, r = abs(x - 11.5), land.from_middle(x, z)
    wood = land.noise(aside, z, 30, 60) + 0.35 * land.noise(aside, z, 13, 8)
    # More woods far out, where they are only a pattern on the hills, and along the river.
    wood += 0.35 * land.smooth(70, 130, r) + 0.3 * land.smooth(26, 8, land.from_river(x, z))
    for _, px, pz, _, size, _ in land.ROCKS:
        away = math.hypot(x - px, z - pz) / size
        wood += 0.45 * land.smooth(26, 32, away) * land.smooth(62, 44, away)
    return float(wood - 0.27) * 1.6


def leaves_at(land, x, z, heart):
    """The tint of a grove's leaves; its rim is a little lighter than its heart."""
    tone = land.noise(abs(x - 11.5), z, 41, 27) + 0.10 * land.RNG.uniform(-1, 1)
    tint = blend(CORAL, AMBER, land.smooth(0.05, 0.5, tone))
    tint = blend(tint, DEEP_RED, land.smooth(-0.1, -0.55, tone))
    return tint * (1.02 - 0.12 * min(max(heart, 0), 1)) * land.RNG.uniform(0.94, 1.04)


def blades_at(land, x, z):
    """The tint of grass: the ground's own greens, and gold where a clearing is dry."""
    tint = blend(BLADE_DARK, BLADE, land.smooth(-0.5, 0.6, land.noise(x, z, 30, 3)))
    tint = blend(tint, BLADE_OLIVE, land.smooth(0.1, 0.55, land.noise(x, z, 38, 21)))
    tint = blend(tint, BLADE_GOLD, 0.85 * land.smooth(0.2, 0.6, land.noise(x, z, 26, 40)))
    calm = land.smooth(8, 60, land.from_arena(x, z))
    return blend(blend(BLADE_DARK, tint, 0.35) * 0.85, tint, calm) * land.RNG.uniform(0.9, 1.1)


def blocked(land, x, z, near_rock):
    """In the water, in a big rock, or before the lit cave."""
    if land.from_river(x, z) < 0.4 or math.hypot(x - 11.5, (z + 72) * 0.8) < 13:
        return True
    return any(math.hypot(x - px, z - pz) < near_rock * s for _, px, pz, _, s, _ in land.ROCKS)


def plant(land):
    """Where every small thing stands: model -> list of (basis, place, tint)."""
    kinds = {k: [] for k in KINDS}
    stand(land, kinds)
    cover(land, kinds)
    return kinds


def put(land, kinds, kind, x, z, size, tint, tall=(0.88, 1.15)):
    if len(kinds[kind]) < KINDS[kind]["limit"]:
        stretch = size * np.array([1, land.RNG.uniform(*tall), 1])
        kinds[kind].append((*land.placed(stretch, land.RNG.uniform(0, math.tau), (x, 0, z)), tint))


def stand(land, kinds):
    """Trees, bushes, boulders and logs, none of them right under the arena."""
    taken = np.empty((0, 3))
    for _ in range(16000):
        a, r = land.RNG.uniform(0, math.tau), land.RNG.uniform(38, 235)
        x, z = land.MIDDLE + r * np.array([math.cos(a), math.sin(a)])
        if land.from_arena(x, z) < 30 or land.from_river(x, z) < 3 or blocked(land, x, z, 27):
            continue
        heart = grove_at(land, x, z)
        roll = land.RNG.uniform()
        tint = np.ones(3) * land.RNG.uniform(0.86, 1.0)
        if heart < 0:
            # The clearings: a stone now and then, bushes only at the rim of a grove.
            if r > 130 or roll > 0.09 and heart < -0.3:
                continue
            if roll < 0.09:
                kind, size, gap = "land_rock", land.RNG.uniform(0.8, 2.6), 3.5
            elif roll < 0.5:
                kind, size, gap = "land_bush", land.RNG.uniform(1.1, 2.1), 1.7
                tint = tint * blend(np.ones(3), np.array([1.7, 1.0, 0.75]), land.RNG.uniform(0, 0.6))
            elif roll < 0.53:
                kind, size, gap = "land_log", land.RNG.uniform(1.2, 1.7), 3.0
            elif roll < 0.57:
                kind, size, gap = "land_tree_bare", land.RNG.uniform(1.6, 2.3), 3.5
            else:
                continue
        else:
            # Old trees in the heart, young ones round them, slender ones in one corner.
            size = land.RNG.uniform(1.3, 1.75) + 0.7 * min(heart, 1)
            gap = 1.35 * size
            slender = land.noise(abs(x - 11.5), z, 21, 44) > 0.12
            if r > 100:
                kind = "land_tree_far_tall" if slender else "land_tree_far"
            elif slender:
                kind, gap = "land_tree_tall", 1.0 * size
            elif roll < 0.25:
                kind, gap = "land_tree_wide", 1.75 * size
            else:
                kind = "tree_coral"
            tint = leaves_at(land, x, z, heart)
        if len(taken) and (np.hypot(taken[:, 0] - x, taken[:, 1] - z) < taken[:, 2] + gap).any():
            continue
        if len(kinds[kind]) < KINDS[kind]["limit"]:
            taken = np.vstack([taken, [x, z, gap]])
            put(land, kinds, kind, x, z, size, tint)


def cover(land, kinds):
    """Grass, flowers, reeds and pebbles, in patches with bare ground between."""
    stones = np.array([[at[0], at[2], b[0, 0] ** 2 + b[0, 2] ** 2] for b, at, _ in kinds["land_rock"]])
    for x, z, size in stones:
        for _ in range(land.RNG.integers(1, 4)):
            a, away = land.RNG.uniform(0, math.tau), math.sqrt(size) * land.RNG.uniform(1.4, 2.4)
            at = x + away * math.cos(a), z + away * math.sin(a)
            if not blocked(land, *at, 27):
                put(land, kinds, "land_pebbles", *at, land.RNG.uniform(0.9, 1.9), np.ones(3) * 0.92)
            put(land, kinds, "land_grass", *at, land.RNG.uniform(1.2, 1.9), blades_at(land, *at))
    for _ in range(60000):
        a, r = land.RNG.uniform(0, math.tau), COVER_REACH * math.sqrt(land.RNG.uniform())
        x, z = land.MIDDLE + r * np.array([math.cos(a), math.sin(a)])
        if blocked(land, x, z, 20):
            continue
        shore = land.from_river(x, z)
        roll = land.RNG.uniform()
        if shore < 4.5:
            if land.noise(x, z, 9, 15) > 0.05 and roll < 0.75:
                tint = blend(BLADE_OLIVE, BLADE_GOLD, land.RNG.uniform(0, 0.7))
                put(land, kinds, "land_reeds", x, z, land.RNG.uniform(1.2, 2.0), tint)
            elif roll < 0.12:
                put(land, kinds, "land_pebbles", x, z, land.RNG.uniform(0.9, 2.2), np.ones(3))
            continue
        # Under the arena a few dark tufts, no more.
        open_sky = 0.10 + 0.90 * land.smooth(6, 42, land.from_arena(x, z))
        patch = land.smooth(-0.1, 0.5, land.noise(x, z, 11, 33) + 0.3 * land.noise(x, z, 4.5, 2))
        if roll > open_sky * patch * (0.5 + 0.5 * land.smooth(COVER_REACH, 60, r)) * 0.4:
            continue
        meadow = land.noise(x, z, 15, 51) > 0.35 and grove_at(land, x, z) < 0.1
        if meadow and land.from_arena(x, z) > 24 and land.RNG.uniform() < 0.45:
            # One colour a meadow.
            petal = PETALS[int(3 * (0.5 + 0.499 * math.sin(7 * land.noise(x, z, 60, 12))))]
            put(land, kinds, "land_flowers", x, z, land.RNG.uniform(1.0, 1.7), petal)
        else:
            put(land, kinds, "land_grass", x, z, land.RNG.uniform(0.9, 1.9), blades_at(land, x, z))


def numbers(things, give):
    """The buffer of a MultiMesh: 12 numbers of place and turn, 4 of tint, each thing."""
    out = []
    for basis, at, tint in things:
        for row, place in zip(basis, at):
            out += [f"{n:.3g}" for n in row] + [f"{place:.2f}"]
        out += [f"{n:.3g}" for n in tint] + [f"{give:.3g}"]
    return ", ".join(out)


def scene_parts(kinds):
    """Lines for landscape.tscn: ext_resources, sub_resources and nodes, a MultiMesh a kind."""
    head, subs, nodes = [], [], []
    materials = sorted({what["material"] for what in KINDS.values()})
    for i, path in enumerate(materials):
        head.append(f'[ext_resource type="Material" path="{path}" id="look{i}"]')
    for kind, all_of in kinds.items():
        what = KINDS[kind]
        head.append(f'[ext_resource type="ArrayMesh" path="res://models/{kind}.obj" id="{kind}"]')
        chunks = what.get("chunks", 0)
        turn = [math.atan2(at[2], at[0] - 11.5) % math.tau for _, at, _ in all_of]
        parts = [[] for _ in range(chunks or 1)]
        for thing, a in zip(all_of, turn):
            parts[int(a / math.tau * len(parts))].append(thing)
        title = "".join(w.title() for w in kind.removeprefix("land_").split("_"))
        # The plants' shaders take the tint, and how much a thing gives way, as custom data.
        give = {CLAY: 1, FOLIAGE: 1.0, GRASS: 3.0}[what["material"]]
        extra = "use_custom_data" if what["material"] != CLAY else "use_colors"
        for c, part in enumerate(parts):
            if not part:
                continue
            name = f"{title}{c + 1}" if chunks else title
            subs.append(
                f'[sub_resource type="MultiMesh" id="all_{name}"]\ntransform_format = 1\n{extra} = true\n'
                f'mesh = ExtResource("{kind}")\ninstance_count = {len(part)}\n'
                f"buffer = PackedFloat32Array({numbers(part, give)})"
            )
            group = ' groups=["scenery_detail"]' if kind in COVER else ""
            ends = f"visibility_range_end = {COVER_END}\n" if kind in COVER else ""
            nodes.append(
                f'[node name="{name}" type="MultiMeshInstance3D" parent="."{group}]\n'
                f'material_override = ExtResource("look{materials.index(what["material"])}")\ncast_shadow = 0\n'
                f'{ends}multimesh = SubResource("all_{name}")'
            )
    return head, subs, nodes
