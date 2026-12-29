"""What stands on the land below the arena, and where. Used by make_landscape.py, which
passes itself as `land` (its hills, river, rocks and random numbers).
"""

import math

import numpy as np

# model in models/ -> how many at most, its material, and the height its crown starts at,
# for the long shadow drawn on the ground (0 = a lump without a stem, None = no shadow).
KINDS = {
    "tree_coral": {"limit": 60, "material": "res://models/clay.tres", "crown": 2.3},
    "land_tree_far": {"limit": 250, "material": "res://models/clay.tres", "crown": 2.1},
    "land_tree_bare": {"limit": 14, "material": "res://models/clay.tres", "crown": 2.0},
    "land_rock": {"limit": 70, "material": "res://models/clay.tres", "crown": 0},
    "land_bush": {"limit": 70, "material": "res://models/clay.tres", "crown": None},
}


def plant(land):
    """Where every small thing stands: model -> list of (basis, place, tint)."""
    kinds = {k: [] for k in KINDS}
    limit = {k: what["limit"] for k, what in KINDS.items()}
    taken = np.empty((0, 2))
    for _ in range(9000):
        a, r = land.RNG.uniform(0, math.tau), land.RNG.uniform(38, 235)
        x, z = land.MIDDLE + r * np.array([math.cos(a), math.sin(a)])
        clear = land.from_arena(x, z)
        # The same woods seen from both ends.
        wood = land.noise(abs(x - 11.5), z, 34, 60) + 0.5 * land.smooth(60, 110, r)
        if clear < 30 or land.from_river(x, z) < 3 or np.hypot(x - 11.5, (z + 72) * 0.8) < 13:
            continue
        if any(np.hypot(x - px, z - pz) < 27 * s for _, px, pz, _, s, _ in land.ROCKS):
            continue
        roll = land.RNG.uniform()
        if roll < 0.2:
            kind, size, gap = "land_rock", land.RNG.uniform(0.8, 2.6), 5.0
        elif roll < 0.36:
            kind, size, gap = "land_bush", land.RNG.uniform(1.2, 2.4), 4.0
        elif wood < 0.12:
            continue
        elif roll < 0.4:
            kind, size, gap = "land_tree_bare", land.RNG.uniform(1.6, 2.3), 8.0
        else:
            kind = "tree_coral" if r < 100 else "land_tree_far"
            size, gap = land.RNG.uniform(1.25, 2.1), 6.0
        if kind in ("land_rock", "land_bush") and r > 130 or len(kinds[kind]) >= limit[kind]:
            continue
        if len(taken) and np.hypot(*(taken - [x, z]).T).min() < gap:
            continue
        taken = np.vstack([taken, [x, z]])
        stretch = size * np.array([1, land.RNG.uniform(0.85, 1.2), 1])
        warm = land.RNG.uniform(-1, 1)
        tint = np.array([1.0, 0.95 + 0.12 * warm, 0.93 - 0.05 * warm]) * land.RNG.uniform(0.84, 1.0)
        kinds[kind].append((*land.placed(stretch, land.RNG.uniform(0, math.tau), (x, 0, z)), tint))
    return kinds


def scene_parts(kinds):
    """Lines for landscape.tscn: ext_resources, sub_resources and nodes, a MultiMesh a kind."""
    head, subs, nodes = [], [], []
    materials = sorted({what["material"] for what in KINDS.values()})
    for i, path in enumerate(materials):
        head.append(f'[ext_resource type="Material" path="{path}" id="look{i}"]')
    for kind, all_of in kinds.items():
        head.append(f'[ext_resource type="ArrayMesh" path="res://models/{kind}.obj" id="{kind}"]')
        numbers = [np.hstack([np.hstack([b, at[:, None]]).reshape(-1), tint, 1.0]) for b, at, tint in all_of]
        text = ", ".join(f"{n:.4g}" for n in np.concatenate(numbers))
        subs.append(
            f'[sub_resource type="MultiMesh" id="all_{kind}"]\ntransform_format = 1\nuse_colors = true\n'
            f'mesh = ExtResource("{kind}")\ninstance_count = {len(all_of)}\nbuffer = PackedFloat32Array({text})'
        )
        title = "".join(w.title() for w in kind.removeprefix("land_").split("_"))
        look = materials.index(KINDS[kind]["material"])
        nodes.append(
            f'[node name="{title}" type="MultiMeshInstance3D" parent="."]\n'
            f'material_override = ExtResource("look{look}")\ncast_shadow = 0\nmultimesh = SubResource("all_{kind}")'
        )
    return head, subs, nodes
