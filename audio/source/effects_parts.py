"""The building blocks the effects share: bodies being struck, moving air, rubbing and falling bits.

Every sound is put together the way the event itself is: something touches (its softness decides how much
treble gets in), a body rings and dies away, bits fall, air moves. All layers come out at peak 1, so the
numbers in the recipes are plain mixing levels.
"""

import numpy as np

import sound_kit as kit
from sound_kit import SR

# Overtones of real shapes as multiples of the lowest one. None are harmonic, which is what keeps them from
# sounding like notes.
PLATE = (1.0, 1.52, 1.93, 2.71, 3.52, 4.6, 5.9)
POT = (1.0, 1.47, 2.09, 2.56, 3.4, 4.5)
LUMP = (1.0, 1.35, 1.82, 2.4, 3.1)
WOOD = (1.0, 2.76, 5.4)
COIN = (1.0, 1.72, 2.41, 3.05)

# The notes of the music's scale that tuned sounds may use.
C4, D4, F4, G4, A4, C5, F5, A5 = 261.63, 293.66, 349.23, 392.0, 440.0, 523.25, 698.46, 880.0
F3, C6, F6, A6, C7 = 174.61, 1046.5, 1396.91, 1760.0, 2093.0

EFFECTS = {}


def effect(name: str, variants: int, length: float, lufs: float, **finish):
    """Lists a recipe: a function of (random generator, samples, variant from 0) that returns the sound."""

    def add(recipe):
        EFFECTS[name] = (recipe, variants, length, lufs, finish)
        return recipe

    return add


# --- Small helpers --------------------------------------------------------------


def unit(x: np.ndarray) -> np.ndarray:
    return x / max(np.max(np.abs(x)), 1e-9)


def vary(r, value: float, amount: float = 0.05) -> float:
    """The value, up to `amount` higher or lower."""
    return value * (1 + r.uniform(-amount, amount))


def curve(n: int, *points) -> np.ndarray:
    """A smooth line through (seconds, value) points."""
    t = kit.seconds(n)
    out = np.full(n, float(points[-1][1]))
    out[t < points[0][0]] = points[0][1]
    for (t0, a), (t1, b) in zip(points, points[1:]):
        inside = (t >= t0) & (t < t1)
        out[inside] = a + (b - a) * (0.5 - 0.5 * np.cos(np.pi * (t[inside] - t0) / (t1 - t0)))
    return out


def layers(n: int, *parts) -> np.ndarray:
    """Mixes (sound, level) or (sound, level, start in seconds)."""
    out = np.zeros(n)
    for sound, level, *at in parts:
        kit.place(out, sound, at[0] if at else 0.0, level)
    return out


def convolve(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    size = int(2 ** np.ceil(np.log2(len(a) + len(b))))
    return np.fft.irfft(np.fft.rfft(a, size) * np.fft.rfft(b, size), size)[: len(a)]


# --- Struck bodies --------------------------------------------------------------


def shape(r, freq: float, ratios, ring: float, damp: float = 0.8, tilt: float = 0.8, spread: float = 0.04):
    """The partials of one object. Higher ones die sooner (damp) and are weaker (tilt); the lowest stays on
    `freq`, the others move a little so no two objects match."""
    out = []
    for i, ratio in enumerate(ratios):
        f = freq * ratio * (1 + (spread * r.normal() if i else 0.0))
        out.append((f, ring * ratio**-damp, ratio**-tilt * np.exp(0.42 * r.normal())))
    return out


def strike(r, n: int, partials, touch: float, grit: float = 0.4, settle: float = 0.03, settle_time: float = 0.015):
    """A body hit once. `touch` is how long the two things stay in contact: long and soft lets no treble in.
    `settle` is how much sharp the pitch starts, as it does when something bends under a hard hit."""
    t = kit.seconds(n)
    bent = 2 * np.pi * (t + settle * settle_time * (1 - np.exp(-t / settle_time)))
    out = np.zeros(n)
    for freq, ring, level in partials:
        # A second mode close by, because no real object is perfectly even. The two beat slowly.
        twin = freq * (1 + r.uniform(0.006, 0.02))
        tone = np.sin(freq * bent) + 0.5 * np.sin(twin * bent + r.uniform(0, 1.0))
        out += level * tone * np.exp(-6.91 * t / ring)
    m = max(int(touch * SR), 2)
    push = np.hanning(m + 2)[1:-1] * np.maximum(1 + grit * r.normal(size=m), 0.0)
    return unit(convolve(out, push))


def tick(r, n: int, freq: float, length: float, q: float = 0.6) -> np.ndarray:
    """The rough noise of two surfaces meeting."""
    noise = r.normal(size=n) * kit.decay(n, 0.0004, length)
    return unit(kit.biquad(kit.biquad(noise, "band", freq, q), "low", freq * 2.5))


def thud(r, n: int, start: float, end: float, drop: float, ring: float, touch: float = 0.004) -> np.ndarray:
    """Weight: a low body whose pitch falls quickly as it takes the load. Half of it is low noise, since a bare
    falling tone sounds like a drum machine."""
    end = vary(r, end, 0.07)
    parts = [(end, ring, 1.0), (end * 1.58, ring * 0.6, 0.5), (end * 2.3, ring * 0.4, 0.3)]
    tone = strike(r, n, parts, touch, 0.3, start / end - 1, drop)
    return unit(0.7 * tone + 0.6 * pack(r, n, end * 1.9, ring * 0.9))


def pack(r, n: int, freq: float, length: float) -> np.ndarray:
    """Dense clay giving a little under a blow: grainy noise whose treble dies first. It has no pitch, which is
    the difference between a lump of clay and a drum."""
    fall = curve(n, (0, freq * 1.9), (length * 0.35, freq), (length, freq * 0.65))
    return unit(moving_air(r, n, fall, 0.5, 0.35) * kit.decay(n, 0.0012, length))


def debris(r, n: int, count: int, start: float, span: float, low: float, high: float, ring: float = 0.02,
           bounces: int = 2, touch: float = 0.0008, early: float = 2.5) -> np.ndarray:
    """Many small bits landing. Most come early, small bits are high and quiet, and each may bounce with
    shorter and shorter gaps."""
    out = np.zeros(n)
    for _ in range(count):
        at = start + span * r.beta(1.0, early)
        size = r.random()
        freq = high * (low / high) ** size
        level = (0.15 + 0.85 * size**1.5) * np.exp(0.5 * r.normal()) * (1 - 0.5 * (at - start) / span)
        life = ring * (0.5 + size) * np.exp(0.2 * r.normal())
        bits = shape(r, freq, LUMP[:4], life, 0.6, 0.7, 0.08)
        gap = r.uniform(0.03, 0.05) * (1 + 1.5 * size)
        for _ in range(1 + r.integers(0, bounces + 1)):
            kit.place(out, strike(r, int(min(life * 1.3, 0.2) * SR) + 64, bits, touch * (1 + size)), at, level)
            at += gap
            gap *= r.uniform(0.5, 0.75)
            level *= r.uniform(0.35, 0.6)
    return unit(out)


# --- Air and rubbing --------------------------------------------------------------


def wander(r, n: int, rate: float) -> np.ndarray:
    """A smooth random line, average size 1, changing about `rate` times a second. It joins up end to end."""
    freqs = np.fft.rfftfreq(n, 1 / SR)
    spectrum = np.fft.rfft(r.normal(size=n)) * np.exp(-0.5 * (freqs / rate) ** 2)
    spectrum[0] = 0
    line = np.fft.irfft(spectrum, n)
    return line / max(np.std(line), 1e-9)


def moving_air(r, n: int, centre: np.ndarray, width: float = 0.7, rough: float = 0.25) -> np.ndarray:
    """Noise whose colour follows `centre` (Hz, one value a sample), `width` in octaves. Joins up end to end
    when `centre` does, so it can be looped."""
    freqs = np.fft.rfftfreq(n, 1 / SR)
    octave = np.log2(np.maximum(freqs, 1.0))
    source = np.fft.rfft(r.normal(size=n))
    out, power = np.zeros(n), np.zeros(n)
    where = np.log2(centre)
    for band in np.arange(np.log2(50), np.log2(9000), 0.4):
        window = np.exp(-0.5 * ((octave - band) / 0.28) ** 2) / 2 ** (band / 2)
        weight = np.exp(-0.5 * ((band - where) / width) ** 2)
        out += np.fft.irfft(source * window, n) * weight
        power += weight**2
    # Turbulence: the strength is never steady.
    return unit(out / np.sqrt(power) * np.maximum(1 + rough * wander(r, n, 28), 0.1))


def scrape(r, n: int, speed: np.ndarray, low: float, high: float, body, rate: float = 900) -> np.ndarray:
    """Dry clay rubbed over clay. Grains catch at random, more of them the faster it goes (speed 0 to 1),
    and each one knocks the body; the hiss between them brightens with speed."""
    catches = (r.random(n) < speed * rate / SR) * r.exponential(1.0, n) * r.choice([-1.0, 1.0], n) * speed
    knocks = convolve(catches, strike(r, int(0.08 * SR), body, 0.0007))
    rub = moving_air(r, n, low * (high / low) ** speed, 0.65, 0.4) * speed**1.3
    return unit(0.55 * unit(knocks) + 0.6 * unit(rub * np.maximum(1 + 0.45 * wander(r, n, 90), 0.1)))


def breath_tone(r, n: int, notes, width: float = 0.006) -> np.ndarray:
    """Air singing softly through something glassy: very narrow noise on each note, so it shimmers and never
    turns into a plain sine."""
    freqs = np.fft.rfftfreq(n, 1 / SR)
    out = np.zeros(n)
    for freq, level in notes:
        window = np.exp(-0.5 * ((freqs - freq) / (freq * width)) ** 2)
        band = np.fft.irfft(np.fft.rfft(r.normal(size=n)) * window, n)
        out += level * band / max(np.std(band), 1e-9)
    return unit(out)


# --- Finishing --------------------------------------------------------------------


def finish(x: np.ndarray, lufs: float, loop: bool = False, tail: float = 0.3, top: float = 7500.0,
           clear: float = 6.0) -> np.ndarray:
    """Clears rumble and hiss, closes the ends and sets the loudness. Loops are left alone at the ends.
    `clear` lifts the contact detail (dB above about 1.5 kHz), so small speakers still show what was hit."""
    if not loop:
        x = kit.biquad(x, "highshelf", 1500, 0.6, clear)
        x = kit.biquad(kit.biquad(x, "high", 38, 0.6), "low", top, 0.6)
        x = kit.fade(x, 0.0003, len(x) / SR * tail)
    x = unit(x)
    # Short hits have peaks far above their loudness. Rounding the peaks, only as much as needed, gets them
    # to their place in the mix and sounds like weight instead of a click.
    for drive in np.concatenate([[0.0], np.geomspace(0.4, 12, 30)]):
        shaped = kit.soft_clip(x, drive) if drive else x
        if kit.peak_db(shaped) + lufs - kit.loudness(shaped) <= -1.6:
            break
    finish.drive = float(drive)
    return kit.to_loudness(shaped, lufs, -1.6)
