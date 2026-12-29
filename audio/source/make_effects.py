"""Makes every sound effect of the game: python make_effects.py OUT_DIR [name ...]

The recipes are in effects_combat.py, effects_world.py and effects_hands.py, their shared parts in
effects_parts.py. The same name and variant always gives the same file.
"""

import sys
import zlib
from pathlib import Path

import numpy as np

import effects_combat  # noqa: F401  (importing a file of recipes lists them in EFFECTS)
import effects_hands  # noqa: F401
import effects_world  # noqa: F401
import sound_kit as kit
from effects_parts import EFFECTS, finish


def make(name: str, k: int) -> np.ndarray:
    """Variant k, from 0."""
    recipe, _, length, lufs, options = EFFECTS[name]
    # Seeded by name, so changing or adding one sound leaves all the others as they were.
    r = kit.rng(zlib.crc32(f"{name}_{k}".encode()))
    return finish(recipe(r, round(length * kit.SR), k), lufs, **options)


def main() -> None:
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    out = Path(sys.argv[1])
    names = sys.argv[2:] or list(EFFECTS)
    unknown = [name for name in names if name not in EFFECTS]
    if unknown:
        sys.exit(f"No such sound: {', '.join(unknown)}. There are: {', '.join(EFFECTS)}")
    out.mkdir(parents=True, exist_ok=True)
    for name in names:
        for k in range(EFFECTS[name][1]):
            kit.write_wav(out / f"{name}_{k + 1}.wav", make(name, k))
    print(f"{len(names)} sounds written to {out}")


if __name__ == "__main__":
    main()
