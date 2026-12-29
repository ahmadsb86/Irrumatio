"""What the sky sounds like when nobody plays: wind, dry grass, far birds, clay chimes."""

import numpy as np

import music_instruments as band
import sound_kit as kit

SR = 32000


def _wander(n: int, gen, slowest: int, fastest: int) -> np.ndarray:
    """A slow random curve, about -1 to 1, that repeats after n samples: whole cycles only."""
    # So slow that a coarse curve, joined by lines, is as good and a hundred times quicker.
    t = np.linspace(0, 1, 4097)
    out = np.zeros(len(t))
    for cycles in range(slowest, fastest + 1):
        out += gen.normal() * cycles**-0.5 * np.sin(2 * np.pi * (cycles * t + gen.random()))
    return np.interp(np.arange(n) / n, t, out / np.max(np.abs(out)))


def _looping_noise(n: int, gen, centre: float, octaves: float) -> np.ndarray:
    """Noise drawn straight in the spectrum of the loop, so its end runs into its start."""
    freqs = np.maximum(np.fft.rfftfreq(n, 1 / SR), 1e-3)
    shape = np.exp(-0.5 * (np.log2(freqs / centre) / octaves) ** 2) / np.sqrt(freqs)
    out = np.fft.irfft(shape * np.exp(2j * np.pi * gen.random(len(freqs))), n)
    return out / np.std(out)


def wind() -> np.ndarray:
    gen = kit.rng(41)
    n = 32 * SR
    gust = 0.5 + 0.5 * _wander(n, gen, 2, 7)
    out = np.zeros((n, 2))
    # The higher the band the more it belongs to the gusts: wind brightens as it rises.
    bands = ((130, 0.8, 0.55, 0.6), (260, 0.6, 0.6, 1.1), (480, 0.5, 0.36, 1.8), (900, 0.5, 0.12, 2.6))
    for centre, octaves, level, power in bands:
        for _ in range(2):
            swell = (0.12 + 0.88 * gust) ** power * (0.75 + 0.25 * _wander(n, gen, 5, 24))
            angle = (1 + 0.8 * _wander(n, gen, 1, 5)) * np.pi / 4
            air = _looping_noise(n, gen, centre, octaves) * swell * level
            other = _looping_noise(n, gen, centre, octaves) * swell * level * 0.35
            out += np.stack([air * np.cos(angle) + other, air * np.sin(angle) - other], axis=1)
    return kit.to_loudness(out, -34.0, -1.6, 3.0, SR)


def leaves(k: int) -> np.ndarray:
    gen = kit.rng(60 + k)
    length = (3.6, 4.8, 4.1)[k - 1]
    n = int(length * SR)
    t = kit.seconds(n, SR)
    breath = np.zeros(n)
    for _ in range(3 + k % 2):
        middle = gen.uniform(0.2, 0.6) * length
        breath += gen.uniform(0.4, 1.0) * np.exp(-0.5 * ((t - middle) / gen.uniform(0.3, 0.7)) ** 2)
    breath /= breath.max()
    out = np.zeros(n)
    # Blades touching one by one; more of them, and harder, as the breath passes.
    for low, high, rate, level in ((900, 2200, 900, 1.0), (1800, 4200, 1500, 0.55)):
        hits = np.minimum(gen.exponential(1.0, n), 2.5) * np.sign(gen.standard_normal(n))
        hits *= gen.random(n) < rate / SR * breath**1.5
        m = int(0.012 * SR)
        blade = gen.standard_normal(m) * kit.decay(m, 0.002, 0.012, SR)
        dry = np.convolve(hits, blade)[:n]
        out += level * kit.biquad(kit.biquad(dry, "high", low, 0.6, 0.0, SR), "low", high, 0.6, 0.0, SR)
    hush = kit.biquad(gen.standard_normal(n), "band", 700, 0.5, 0.0, SR)
    out = out / np.std(out) + 0.45 * hush / np.std(hush) * breath
    out = kit.biquad(out, "low", 3800, 0.6, 0.0, SR) * np.clip(breath * 4, 0, 1)
    return kit.to_loudness(kit.fade(out, 0.2, 0.6, SR), -38.0, -1.6, 0.4, SR)


# Each call: (start, length, [pitch in Hz along the way], loudness, trill in Hz, trill depth)
CALLS = {
    1: (1.5, [(0.0, 0.20, [2900, 3150, 3050], 0.9, 0, 0), (0.30, 0.34, [2450, 2420, 2330], 1.0, 0, 0)]),
    2: (1.7, [(0.085 * i + 0.004 * i * (i % 2), 0.055, [3500 - 95 * i, 3050 - 80 * i, 2700 - 70 * i],
               min(0.4 + 0.12 * i, 1.0) * (1 - 0.05 * i), 0, 0) for i in range(10)]),
    3: (1.1, [(0.0, 0.07, [2500, 3300, 2900], 0.7, 0, 0), (0.13, 0.06, [2600, 3400, 2950], 0.8, 0, 0),
              (0.25, 0.20, [3100, 2500, 2250], 1.0, 34, 90)]),
    4: (2.0, [(0.0, 0.13, [2600, 3000, 2850], 0.7, 0, 0), (0.17, 0.09, [3300, 2700], 0.8, 0, 0),
              (0.31, 0.28, [2300, 2380, 2300], 1.0, 21, 130), (0.68, 0.07, [2900, 3500], 0.6, 0, 0),
              (0.80, 0.07, [2850, 3400], 0.7, 0, 0), (0.95, 0.30, [2750, 2350, 2050], 0.9, 0, 0)]),
    5: (0.9, [(0.0, 0.32, [2200, 2350, 2850], 1.0, 0, 0)]),
}  # fmt: skip


def bird(k: int) -> np.ndarray:
    gen = kit.rng(80 + k)
    length, calls = CALLS[k]
    out = np.zeros(int(length * SR))
    for at, long, path, level, trill, depth in calls:
        n = int(long * gen.uniform(0.94, 1.06) * SR)
        t = kit.seconds(n, SR)
        # A smooth curve through the pitches, off a little each time, with a throat's tremble.
        path = np.array(path) * gen.uniform(0.985, 1.015)
        where = np.linspace(0, 1, len(path))
        hz = np.polyval(np.polyfit(where, path, len(path) - 1), t / t[-1])
        hz += depth * np.sin(2 * np.pi * trill * t)
        hz += np.interp(t, np.linspace(0, t[-1], 8 + int(long * 60)), gen.normal(0, 14, 8 + int(long * 60)))
        angle = 2 * np.pi * np.cumsum(hz) / SR
        shape = np.sin(np.linspace(0, np.pi, n)) ** 0.8 * (1 - 0.35 * t / t[-1])
        shape *= 1 + 0.15 * np.sin(2 * np.pi * gen.uniform(24, 40) * t)
        kit.place(out, (np.sin(angle) + 0.10 * np.sin(2 * angle)) * shape, at + gen.uniform(0, 0.012), level, SR)
    # Far away: the top is lost in the air and the echo is nearly as loud as the bird.
    out = kit.biquad(out, "low", 2600, 0.6, 0.0, SR)
    out = band.room(out, 1.0, 0.9, SR, 3600.0, 90 + k)
    return kit.to_loudness(kit.fade(out, 0.004, 0.25 * length, SR), -36.0, -1.6, 0.4, SR)


CHIMES = {
    1: [(0.05, "C5", 0.8), (0.42, "A4", 0.5), (1.15, "D5", 0.6)],
    2: [(0.05, "G4", 0.7), (0.21, "D5", 0.4), (0.95, "F4", 0.6), (1.52, "C5", 0.35)],
    3: [(0.05, "A4", 0.6), (0.78, "F5", 0.45), (0.93, "C5", 0.7)],
}


def chime(k: int) -> np.ndarray:
    gen = kit.rng(100 + k)
    out = np.zeros(3 * SR)
    for at, pitch, vel in CHIMES[k]:
        note = band.clay_chime(band.hertz(pitch) * gen.uniform(0.996, 1.004), vel, 1, gen, SR)
        kit.place(out, note, at, 1.0, SR)
    out = band.room(kit.biquad(out, "low", 1500, 0.6, 0.0, SR), 0.9, 1.4, SR, 2400.0, 110 + k)
    return kit.to_loudness(kit.fade(out, 0.004, 0.8, SR), -38.0, -1.6, 0.4, SR)


SOUNDS = {"ambience_wind": wind}
SOUNDS |= {f"ambience_leaves_{k}": lambda k=k: leaves(k) for k in (1, 2, 3)}
SOUNDS |= {f"ambience_bird_{k}": lambda k=k: bird(k) for k in CALLS}
SOUNDS |= {f"ambience_chime_{k}": lambda k=k: chime(k) for k in CHIMES}
