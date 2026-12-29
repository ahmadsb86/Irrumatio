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
    for lo in range(0, len(origins), 512):
        o, d = origins[lo : lo + 512, None], dirs[lo : lo + 512, None]
        p = np.cross(d, e2[None])
        det = np.einsum("ijk,jk->ij", p, e1)
        inv = np.where(np.abs(det) > 1e-14, 1 / np.where(det == 0, 1, det), 0)
        t0 = o - tris[None, :, 0]
        u = np.einsum("ijk,ijk->ij", t0, p) * inv
        q = np.cross(t0, e1[None])
        v = np.einsum("ijk,ijk->ij", np.broadcast_to(d, q.shape), q) * inv
        t = np.einsum("ijk,jk->ij", q, e2) * inv
        ok = (inv != 0) & (u >= 0) & (v >= 0) & (u + v <= 1) & (t > 0) & (t < reach)
        near[lo : lo + 512] = 1 - np.where(ok, t, reach).min(axis=1) / reach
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
        write(path, tris, smoothed(tris, normals, option(text, "smooth", 0)), np.clip(colours, 0, 1))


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
