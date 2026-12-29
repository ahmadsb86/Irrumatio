"""Turns models/src/*.scad into models/*.obj, low poly clay meshes.

    python models/build.py            every model that changed
    python models/build.py bat ramp   just these (always)

A .scad file is rendered by OpenSCAD once for each colour it uses (part("name") in
src/clay.scad, colours in palette.json). The pieces become one mesh: flat shaded,
coloured by vertex, with soft shade baked into the corners (the game's renderer has
no ambient occlusion) and every facet a hair lighter or darker, like pressed clay.
Colours ending in _glow go to NAME_glow.obj instead, without shade, for a glowing
material. Centimetres, Z up -> metres, Y up.

Files starting with _ are only for including. First lines of a .scad file may set:  // shade: 0.6   (0 = none, 1 = strongest)
                                      // facets: 0.03 (how much facets differ)
                                      // smooth: 30   (blend facets under this angle)
                                      // weighted: 1  (blend by whole facets, so big ones
                                      //              stay flat and bevels look round)
                                      // wear: 0.5    (how rubbed the edges are, 0 to 1)
                                      // worn: 0.8    (cm; bevels about this wide or less count)
                                      // colour: moss #5a8a4a   (one only it uses)
"""

import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
SCAD = os.environ.get("OPENSCAD", r"C:\Program Files\OpenSCAD\openscad.com")
SCALE = 0.01
RAYS = 96
PALETTE = {k: v for k, v in json.loads((HERE / "palette.json").read_text()).items() if k != "_"}


def render(scad: Path, colour: str) -> np.ndarray:
    """Triangles (n, 3, 3) of one colour, in Godot's axes and metres."""
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "part.stl"
        run = subprocess.run(
            [SCAD, "-o", str(out), "-D", f'only="{colour}"', str(scad)], capture_output=True, text=True
        )
        if run.returncode or not out.exists():
            sys.exit(f"{scad.name} [{colour}]: OpenSCAD failed\n{run.stderr}")
        for line in run.stderr.splitlines():
            if "WARNING" in line or "ERROR" in line:
                print(f"  {scad.name} [{colour}]: {line}")
        found = re.findall(r"vertex\s+(\S+)\s+(\S+)\s+(\S+)", out.read_text())
    tris = np.array(found, dtype=float).reshape(-1, 3, 3) * SCALE
    return np.stack([tris[..., 0], tris[..., 2], -tris[..., 1]], axis=-1)


def normals_of(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-20)


def ball(count: int) -> np.ndarray:
    i = np.arange(count) + 0.5
    z, a = 1 - 2 * i / count, i * 2.399963
    s = np.sqrt(1 - z * z)
    return np.stack([np.cos(a) * s, z, np.sin(a) * s], axis=1)


def hits(origins: np.ndarray, dirs: np.ndarray, tris: np.ndarray, reach: float) -> np.ndarray:
    """How near each ray's first hit is: 1 = touching, 0 = none within reach."""
    e1, e2 = tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    near = np.zeros(len(origins))
    step = 128  # small enough to stay in the processor's cache

    def some(lo: int) -> None:
        o, d = origins[lo : lo + step, None], dirs[lo : lo + step, None]
        p = np.cross(d, e2[None])
        det = np.einsum("ijk,jk->ij", p, e1)
        inv = np.where(np.abs(det) > 1e-14, 1 / np.where(det == 0, 1, det), 0)
        t0 = o - tris[None, :, 0]
        u = np.einsum("ijk,ijk->ij", t0, p) * inv
        q = np.cross(t0, e1[None])
        v = np.einsum("ijk,ijk->ij", np.broadcast_to(d, q.shape), q) * inv
        t = np.einsum("ijk,jk->ij", q, e2) * inv
        ok = (inv != 0) & (u >= 0) & (v >= 0) & (u + v <= 1) & (t > 0) & (t < reach)
        near[lo : lo + step] = 1 - np.where(ok, t, reach).min(axis=1) / reach

    with ThreadPoolExecutor(6) as pool:
        list(pool.map(some, range(0, len(origins), step)))
    return near


def shade_of(tris: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """Open sky at each corner, 1 = open. Corners in one plane share a value."""
    size = np.linalg.norm(tris.reshape(-1, 3).max(0) - tris.reshape(-1, 3).min(0))
    corners, n = tris.reshape(-1, 3), np.repeat(normals, 3, axis=0)
    inward = np.repeat(tris.mean(1), 3, axis=0) - corners
    keys, back = np.unique(
        np.round(np.hstack([corners / size * 2000, n * 20])).astype(int), axis=0, return_inverse=True
    )
    back = back.reshape(-1)
    count = np.bincount(back)[:, None]

    def mean(values: np.ndarray) -> np.ndarray:
        out = np.zeros((len(keys), 3))
        np.add.at(out, back, values)
        return out / count

    kn = mean(n)
    at = mean(corners + inward * 0.04) + kn * size * 0.002
    dirs = ball(RAYS)
    facing = kn @ dirs.T
    who, ray = np.nonzero(facing > 0.05)
    weight = facing[who, ray]
    near = hits(at[who], dirs[ray], tris, size * 0.4)
    total = np.bincount(who, weight, len(keys))
    return (1 - np.bincount(who, weight * near, len(keys)) / np.maximum(total, 1e-9))[back].reshape(-1, 3)


def smoothed(tris: np.ndarray, normals: np.ndarray, angle: float) -> np.ndarray:
    corner_n = np.repeat(normals[:, None], 3, axis=1)
    if angle <= 0:
        return corner_n
    _, back = np.unique(np.round(tris.reshape(-1, 3), 5), axis=0, return_inverse=True)
    back = back.reshape(-1)
    flat, out = corner_n.reshape(-1, 3), np.empty((len(back), 3))
    area = np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1).repeat(3)
    order = np.argsort(back)
    for group in np.split(order, np.flatnonzero(np.diff(back[order])) + 1):
        close = flat[group] @ flat[group].T > np.cos(np.radians(angle))
        summed = close @ (flat[group] * area[group, None])
        out[group] = summed / np.maximum(np.linalg.norm(summed, axis=1, keepdims=True), 1e-20)
    return out.reshape(-1, 3, 3)


def across_edges(tris: np.ndarray, normals: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Triangle pairs that share an edge, the edges' lengths, and how far each one bends
    (radians, + where it sticks out, - in a hollow)."""
    _, at = np.unique(np.round(tris.reshape(-1, 3), 5), axis=0, return_inverse=True)
    at = at.reshape(-1, 3)
    starts, ends = at.reshape(-1), np.roll(at, -1, axis=1).reshape(-1)
    of = np.repeat(np.arange(len(tris)), 3)
    there = {(a, b): t for a, b, t in zip(starts.tolist(), ends.tolist(), of.tolist())}
    found = [
        (t, there[b, a], i)
        for i, (a, b, t) in enumerate(zip(starts.tolist(), ends.tolist(), of.tolist()))
        if a < b and (b, a) in there
    ]
    if not found:
        return np.zeros((0, 2), int), np.zeros(0), np.zeros(0)
    one, two, corner = np.array(found).T
    along = (np.roll(tris, -1, axis=1) - tris).reshape(-1, 3)[corner]
    long = np.linalg.norm(along, axis=1)
    turn = np.einsum("ij,ij->i", np.cross(normals[one], normals[two]), along / np.maximum(long, 1e-12)[:, None])
    return np.stack([one, two], axis=1), long, np.arctan2(turn, np.einsum("ij,ij->i", normals[one], normals[two]))


def facets_of(count: int, pairs: np.ndarray, bend: np.ndarray) -> np.ndarray:
    """A number for each triangle, the same for neighbours lying in one plane."""
    label = np.arange(count)
    flat = pairs[np.abs(bend) < 0.01]
    while True:
        low = np.minimum(label[flat[:, 0]], label[flat[:, 1]])
        after = label.copy()
        np.minimum.at(after, flat[:, 0], low)
        np.minimum.at(after, flat[:, 1], low)
        if (after == label).all():
            return label
        label = after


def patches(points: np.ndarray, size: float) -> np.ndarray:
    """Soft random blotches about `size` across, 0 to 1: nothing is rubbed evenly."""
    cell = np.floor(points / size).astype(int)
    f = points / size - cell
    f = f * f * (3 - 2 * f)
    total = np.zeros(len(points))
    for corner in np.ndindex(2, 2, 2):
        c = cell + corner
        dice = np.modf(np.sin(c @ np.array([127.1, 311.7, 74.7])) * 43758.5453)[0] % 1.0
        total += dice * np.prod(np.where(np.array(corner), f, 1 - f), axis=1)
    return total


def wear_of(tris: np.ndarray, normals: np.ndarray, width: float) -> np.ndarray:
    """How rubbed each corner is, 1 = a worn bevel, -1 = the bottom of a crease.

    A facet's bend per area is large on a narrow bevel and next to nothing on a broad
    side, so sides keep their colour right up to the edge and bevels catch the light."""
    pairs, long, bend = across_edges(tris, normals)
    facet = facets_of(len(tris), pairs, bend)
    area = np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1) / 2
    curved = np.zeros(len(tris))
    for side in (0, 1):
        np.add.at(curved, facet[pairs[:, side]], bend * long / 2)
    density = (curved / np.maximum(np.bincount(facet, area, len(tris)), 1e-12))[facet] * width
    amount = np.sign(density) * np.clip((np.abs(density) - 0.25) / 0.55, 0, 1)
    return amount[:, None] * (0.45 + 0.75 * patches(tris.reshape(-1, 3), 0.045)).reshape(-1, 3)


def rubbed(colours: np.ndarray, wear: np.ndarray, strength: float) -> np.ndarray:
    """Lighter and warmer where hands and falls rubbed it, deeper in the creases."""
    out = (np.maximum(wear, 0) * strength)[..., None]
    into = (np.maximum(-wear, 0) * strength)[..., None]
    # Mostly brighter paint, not whitewash: a dark blue edge must stay blue.
    light = np.minimum(colours * np.array([1.34, 1.25, 1.12]) + np.array([0.1, 0.07, 0.03]), 1)
    return (colours + (light - colours) * out) * (1 - into * np.array([0.3, 0.38, 0.36]))


def weighted(tris: np.ndarray, normals: np.ndarray, angle: float) -> np.ndarray:
    """Like `smoothed`, but every facet pulls with its whole area and its angle at the
    corner, however OpenSCAD cut it into triangles."""
    pairs, _, bend = across_edges(tris, normals)
    facet = facets_of(len(tris), pairs, bend)
    e = [np.roll(tris, -k, axis=1) - tris for k in (1, 2)]
    e = [x / np.maximum(np.linalg.norm(x, axis=-1, keepdims=True), 1e-12) for x in e]
    opening = np.arccos(np.clip((e[0] * e[1]).sum(-1), -1, 1)).reshape(-1)
    area = np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    pull = opening * np.bincount(facet, area, len(tris))[facet].repeat(3)
    _, at = np.unique(np.round(tris.reshape(-1, 3), 5), axis=0, return_inverse=True)
    at = at.reshape(-1)
    flat, out = np.repeat(normals, 3, axis=0), np.empty((len(at), 3))
    order = np.argsort(at)
    for group in np.split(order, np.flatnonzero(np.diff(at[order])) + 1):
        close = flat[group] @ flat[group].T > np.cos(np.radians(angle))
        summed = close @ (flat[group] * pull[group, None])
        out[group] = summed / np.maximum(np.linalg.norm(summed, axis=1, keepdims=True), 1e-20)
    return out.reshape(-1, 3, 3)


def option(text: str, name: str, default: float) -> float:
    found = re.search(rf"^//\s*{name}:\s*([\d.]+)", text, re.M)
    return float(found[1]) if found else default


def colours_of(text: str) -> dict[str, str]:
    own = dict(re.findall(r"^//\s*colour:\s*(\w+)\s+(#[0-9a-fA-F]{6})", text, re.M))
    return PALETTE | own


def rgb(hexa: str) -> np.ndarray:
    return np.array([int(hexa[i : i + 2], 16) / 255 for i in (1, 3, 5)])


def write(path: Path, tris: np.ndarray, normals: np.ndarray, colours: np.ndarray) -> None:
    """An .obj with colours after the positions, which Godot reads as vertex colours."""
    points = np.round(np.concatenate([tris, colours], axis=-1).reshape(-1, 6), 5) + 0.0
    points, vi = np.unique(points, axis=0, return_inverse=True)
    norms, ni = np.unique(np.round(normals.reshape(-1, 3), 4) + 0.0, axis=0, return_inverse=True)
    lines = [f"# Made by models/build.py from models/src/{path.stem.removesuffix('_glow')}.scad", f"o {path.stem}"]
    lines += ["v " + " ".join(f"{x:.5g}" for x in p) for p in points]
    lines += ["vn " + " ".join(f"{x:.4g}" for x in p) for p in norms]
    faces = np.stack([vi.reshape(-1, 3), ni.reshape(-1, 3)], axis=-1) + 1
    lines += ["f " + " ".join(f"{v}//{n}" for v, n in face) for face in faces]
    path.write_text("\n".join(lines) + "\n", newline="\n")
    low, high = tris.reshape(-1, 3).min(0), tris.reshape(-1, 3).max(0)
    print(f"{path.name}: {len(tris)} triangles, {np.round(low, 3).tolist()} to {np.round(high, 3).tolist()}")


def build(scad: Path) -> None:
    text = scad.read_text(encoding="utf-8")
    names = list(dict.fromkeys(re.findall(r'part\(\s*"(\w+)"\s*\)', text)))
    palette = colours_of(text)
    unknown = [n for n in names if n not in palette]
    if unknown or not names:
        sys.exit(f"{scad.name}: colours not in palette.json: {unknown}" if names else f'{scad.name}: no part("...")')
    with ThreadPoolExecutor(4) as pool:
        parts = list(pool.map(lambda n: render(scad, n), names))
    for glow in (False, True):
        chosen = [(n, t) for n, t in zip(names, parts) if n.endswith("_glow") == glow and len(t)]
        path = HERE / f"{scad.stem}{'_glow' if glow else ''}.obj"
        if not chosen:
            path.unlink(missing_ok=True)
            continue
        tris = np.concatenate([t for _, t in chosen])
        colours = np.concatenate([np.tile(rgb(palette[n]), (len(t), 3, 1)) for n, t in chosen])
        normals = normals_of(tris)
        if not glow:
            shade = shade_of(tris, normals)
            # Shaded corners go warmer and richer, not grey.
            deep = (1 - shade[..., None]) * option(text, "shade", 0.75) * np.array([0.8, 1.0, 0.92])
            # Triangles in one plane count as one facet.
            plane = np.round(np.hstack([normals, (normals * tris[:, 0]).sum(1, keepdims=True) * 20]), 2) + 0.0
            _, facet = np.unique(plane, axis=0, return_inverse=True)
            wobble = np.random.default_rng(7).uniform(-1, 1, facet.max() + 1)[facet.reshape(-1)]
            colours = colours * (1 - deep) * (1 + wobble * option(text, "facets", 0.03))[:, None, None]
            wear = option(text, "wear", 0)
            if wear > 0:
                rub = wear_of(tris, normals, option(text, "worn", 0.8) * SCALE)
                colours = rubbed(np.clip(colours, 0, 1), rub, wear)
        blend = weighted if option(text, "weighted", 0) else smoothed
        write(path, tris, blend(tris, normals, option(text, "smooth", 0)), np.clip(colours, 0, 1))


def main() -> None:
    wanted = sys.argv[1:]
    shared = max((HERE / p).stat().st_mtime for p in ("src/clay.scad", "palette.json", "build.py"))
    for scad in sorted((HERE / "src").glob("*.scad")):
        if scad.stem == "clay" or scad.stem.startswith("_") or (wanted and scad.stem not in wanted):
            continue
        made = [p for p in (HERE / f"{scad.stem}.obj", HERE / f"{scad.stem}_glow.obj") if p.exists()]
        if wanted or not made or made[0].stat().st_mtime < max(shared, scad.stat().st_mtime):
            build(scad)


if __name__ == "__main__":
    main()
