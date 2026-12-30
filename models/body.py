"""Turns models/src/_body.scad into the player's skinned meshes.

    python models/body.py      -> models/player_body.res
    python models/body.py arm  -> models/player_arm.res, the first-person arm, from src/_arm.scad

Each limb is rendered and shaded like any clay model (models/build.py), then
models/body_skin.gd hangs it stiffly on the bone it is named after and saves them
all as one mesh.
Needs the engine: set SUMMER to its path if it isn't where models/import.sh looks.
"""

import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import build
import numpy as np

ARM = sys.argv[1:2] == ["arm"]
# A name after "arm" tries another arm: src/_NAME.scad.
SOURCE = build.HERE / "src" / f"_{(sys.argv[2:] or ['arm'])[0] if ARM else 'body'}.scad"
ENGINE = os.environ.get("SUMMER") or str(
    Path(os.environ["LOCALAPPDATA"])
    / "Packages/Claude_pzs8sxrjxfjjc/LocalCache/Local/SummerEngine/current/Summer.exe"
)
# Limbs are shaded alone, as they move against each other; only the head always sits
# over the collar, so it may throw soft shade on it.
TOGETHER = ("head", "chest")


def render(tmp: Path, text: str, limb: str) -> tuple[np.ndarray, np.ndarray]:
    """A limb's triangles and their plain colours."""
    block = re.split(r"^at_limb\(", text.split(f'at_limb("{limb}")')[1], maxsplit=1, flags=re.M)[0]
    names = list(dict.fromkeys(re.findall(r'part\("(\w+)"\)', block)))
    scad = tmp / f"{limb}.scad"
    scad.write_text(f'include <{SOURCE.as_posix()}>\nlimb = "{limb}";\n')
    parts = [build.render(scad, name) for name in names]
    palette = build.colours_of(text)
    colours = [np.tile(build.rgb(palette[n]), (len(t), 3, 1)) for n, t in zip(names, parts)]
    return np.concatenate(parts), np.concatenate(colours)


def shaded(text: str, tris: np.ndarray, colours: np.ndarray, seed: int) -> tuple[np.ndarray, np.ndarray]:
    normals = build.normals_of(tris)
    shade = build.shade_of(tris, normals)
    deep = (1 - shade[..., None]) * build.option(text, "shade", 0.75) * np.array([0.8, 1.0, 0.92])
    plane = np.round(np.hstack([normals, (normals * tris[:, 0]).sum(1, keepdims=True) * 20]), 2) + 0.0
    _, facet = np.unique(plane, axis=0, return_inverse=True)
    wobble = np.random.default_rng(seed).uniform(-1, 1, facet.max() + 1)[facet.reshape(-1)]
    colours = colours * (1 - deep) * (1 + wobble * build.option(text, "facets", 0.03))[:, None, None]
    return normals, np.clip(colours, 0, 1)


def main() -> None:
    text = SOURCE.read_text(encoding="utf-8")
    limbs = re.findall(r'^at_limb\("([\w.]+)"\)', text, re.M)
    with tempfile.TemporaryDirectory() as folder:
        tmp = Path(folder)
        with ThreadPoolExecutor(4) as pool:
            made = dict(zip(limbs, pool.map(lambda limb: render(tmp, text, limb), limbs)))
        out = {}
        for seed, group in enumerate(([] if ARM else [TOGETHER]) + [(limb,) for limb in limbs if ARM or limb not in TOGETHER]):
            tris = np.concatenate([made[limb][0] for limb in group])
            normals, colours = shaded(text, tris, np.concatenate([made[limb][1] for limb in group]), seed)
            start = 0
            for limb in group:
                end = start + len(made[limb][0])
                out[limb] = {
                    "points": np.round(tris[start:end], 5).reshape(-1).tolist(),
                    "normals": np.round(np.repeat(normals[start:end], 3, axis=0), 4).reshape(-1).tolist(),
                    "colours": np.round(colours[start:end], 4).reshape(-1).tolist(),
                }
                print(f"{limb}: {end - start} triangles")
                start = end
        limbs_file = tmp / "limbs.json"
        limbs_file.write_text(json.dumps(out))
        script = ["--script", "res://models/body_skin.gd", "--", limbs_file.as_posix(), "arm" if ARM else "body"]
        subprocess.run([ENGINE, "--headless", "--path", str(build.HERE.parent), *script], timeout=100, check=False)


if __name__ == "__main__":
    main()
