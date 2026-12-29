"""Makes the surface of pressed clay: models/clay_print_normal.png and clay_print_tone.png.

    python models/make_print.py     (then: sh models/import.sh)

Both tile without a seam. The first is bumps: finger marks (dents with curved ridges
in them) over soft lumps. The second is a colour to multiply with, near white, a
little darker in the dents. From afar both average out to nothing, so the plain clay
look stays. Used by clay_print.tres (things) and clay_tile.tres (builds).
"""

import struct
import zlib
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
SIZE = 512
MARKS = 26  # finger marks on the whole square
RIDGES = 9.0  # ridges across one mark
RIDGE_DEPTH = 0.00075  # all heights are shares of the square's side
DENT_DEPTH = 0.0042
LUMP_DEPTH = 0.0075
RNG = np.random.default_rng(3)


def lumps(waves, count):
    """Soft noise that tiles: a sum of whole waves with random turns, between -1 and 1."""
    y, x = np.mgrid[0:SIZE, 0:SIZE] / SIZE * 2 * np.pi
    out = np.zeros((SIZE, SIZE))
    for _ in range(count):
        a, r = RNG.uniform(0, 2 * np.pi), RNG.uniform(*waves)
        out += np.sin(round(r * np.cos(a)) * x + round(r * np.sin(a)) * y + RNG.uniform(0, 2 * np.pi))
    return out / np.abs(out).max()


def heights():
    y, x = np.mgrid[0:SIZE, 0:SIZE] / SIZE
    h = LUMP_DEPTH * lumps((1, 4), 14) + 0.25 * LUMP_DEPTH * lumps((5, 11), 24)
    bend = lumps((2, 5), 10)
    for _ in range(MARKS):
        cx, cy, turn = RNG.uniform(), RNG.uniform(), RNG.uniform(0, 2 * np.pi)
        wide = RNG.uniform(0.065, 0.095)
        dx, dy = (x - cx + 0.5) % 1 - 0.5, (y - cy + 0.5) % 1 - 0.5
        u = (dx * np.cos(turn) + dy * np.sin(turn)) / wide
        v = (-dx * np.sin(turn) + dy * np.cos(turn)) / (wide * 1.35)
        inside = np.clip(1 - u * u - v * v, 0, 1)
        soft = inside * inside * (3 - 2 * inside)
        # Loops round a point below the middle, like the lines on a finger.
        loop = np.hypot(u, (v + 0.45) * 0.8) + 0.10 * bend
        h -= soft * DENT_DEPTH * RNG.uniform(0.5, 1.0)
        h += soft * RIDGE_DEPTH * RNG.uniform(0.35, 1.0) * np.sin(loop * RIDGES * 2 * np.pi)
    return h


def png(name, rgb):
    rows = np.hstack([np.zeros((SIZE, 1), np.uint8), np.round(rgb * 255).astype(np.uint8).reshape(SIZE, -1)])
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))  # noqa: E731
    head = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)
    body = chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(rows.tobytes(), 9)) + chunk(b"IEND", b"")
    (HERE / name).write_bytes(b"\x89PNG\r\n\x1a\n" + body)


def main():
    h = heights()
    across = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * SIZE / 2
    down = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * SIZE / 2
    n = np.stack([-across, down, np.ones_like(h)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    png("clay_print_normal.png", n * 0.5 + 0.5)
    tone = np.clip((h - h.min()) / np.ptp(h), 0, 1)
    warm = lumps((1, 3), 9)
    grey = 0.93 + 0.07 * tone
    png("clay_print_tone.png", np.clip(np.stack([grey, grey - 0.008 * warm, grey + 0.012 * warm], -1), 0, 1))
    print("steepest slope", np.degrees(np.arctan(np.hypot(across, down).max())).round(1), "degrees")


if __name__ == "__main__":
    main()
