"""The small band that plays the game's music, each instrument built from sine partials.

Every player function takes (hz, velocity 0-1, hold in seconds, generator, sample rate) and
returns one mono note. Playing harder brightens the sound, it does not only raise it, and the
generator makes each repeat of a note slightly different, as a hand would.
"""

import numpy as np

import sound_kit as kit

STEPS = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def midi(name: str) -> int:
    """'Bb3' -> 58."""
    step = STEPS[name[0]] + name.count("#") - name[1:].count("b")
    return 12 * (int(name[-1]) + 1) + step


def hertz(name: str) -> float:
    return 440.0 * 2 ** ((midi(name) - 69) / 12)


def _soften(x: np.ndarray, attack: float, sr: int) -> np.ndarray:
    """Rounds the first instant of a struck note: flesh and felt, not a click."""
    n = min(max(int(attack * sr), 2), len(x))
    x[:n] *= np.sin(np.linspace(0, np.pi / 2, n)) ** 2
    return x


def _damp(x: np.ndarray, hold: float, release: float, sr: int) -> np.ndarray:
    """A finger or damper stops the note after `hold`."""
    i = int(hold * sr)
    if i < len(x):
        x[i:] *= np.exp(-6.91 * np.arange(len(x) - i) / (release * sr))
    return kit.fade(x, 1.0 / sr, 0.02, sr)


def _thud(n: int, hz: float, length: float, gen, sr: int) -> np.ndarray:
    """The dull noise of a hand, mallet or hammer landing. Low-passed, so it never hisses."""
    m = min(int(length * 2 * sr), n)
    noise = kit.biquad(gen.standard_normal(m), "low", hz, 0.6, 0.0, sr)
    out = np.zeros(n)
    out[:m] = noise * kit.decay(m, 0.002, length, sr) / (np.std(noise) + 1e-9)
    return out


def kalimba(hz, vel, hold, gen, sr):
    """A steel tine on a wooden box: a nearly pure note, a short glassy partial near six times
    its pitch, and two almost equal fundamentals that beat slowly against each other."""
    ring = 2.6 * (440 / hz) ** 0.55 * gen.uniform(0.9, 1.1)
    n = int(min(ring, 3.6) * sr)
    bright = vel**1.6
    beat = gen.uniform(0.25, 0.7)
    partials = [
        (hz, ring, 0.82),
        (hz + beat, ring * 0.8, 0.18),
        (hz * 2.005, ring * 0.35, 0.05 + 0.06 * bright),
        (hz * gen.uniform(5.75, 5.95), 0.22, 0.10 * bright * min(1.0, 500 / hz)),
        (gen.uniform(205, 225), 0.09, 0.14 * vel),
    ]
    out = kit.modes(n, partials, sr) + 0.05 * vel * _thud(n, 1100, 0.018, gen, sr)
    return vel * kit.fade(_soften(out, 0.0025, sr), 1.0 / sr, 0.3, sr)


def felt_piano(hz, vel, hold, gen, sr):
    """A soft upright with felt over the strings: two strings a note, dark, slightly stretched."""
    ring = 4.5 * (220 / hz) ** 0.5
    n = int(min(ring, hold + 0.45) * sr)
    top = 450 + 1500 * vel**1.3
    partials = []
    for k in range(1, 9):
        pitch = k * hz * np.sqrt(1 + 0.0004 * k * k)
        amp = k**-1.0 * np.exp(-pitch / top) * np.exp(hz / top) * gen.uniform(0.85, 1.15)
        cents = gen.uniform(0.6, 1.4)
        partials.append((pitch, ring * 0.45 / k**0.7, 0.6 * amp))
        partials.append((pitch * 2 ** (cents / 1200), ring / k**0.7, 0.4 * amp))
    out = kit.modes(n, partials, sr) + 0.10 * vel * _thud(n, 260, 0.05, gen, sr)
    return vel * _damp(_soften(out, 0.006, sr), hold, 0.35, sr)


def marimba(hz, vel, hold, gen, sr):
    """A wooden bar tuned like the real one: the second partial two octaves up, soon gone."""
    ring = 1.5 * (220 / hz) ** 0.6 * gen.uniform(0.92, 1.08)
    n = int(ring * sr)
    bright = vel**1.5 * gen.uniform(0.8, 1.2)
    partials = [
        (hz, ring, 0.9),
        (hz * 3.96, 0.26, 0.32 * bright),
        (hz * 9.4, 0.05, 0.05 * bright),
        (hz * 0.5 + 60, 0.05, 0.12),
    ]
    out = kit.modes(n, partials, sr) + 0.10 * vel * _thud(n, 1000, 0.022, gen, sr)
    return vel * kit.fade(_soften(out, 0.003, sr), 1.0 / sr, 0.15, sr)


def upright_bass(hz, vel, hold, gen, sr):
    """Plucked with the side of the finger: the pitch settles a few cents as it speaks.
    The second and third partials are strong, so small speakers still show the line."""
    n = int((hold + 0.3) * sr)
    t = kit.seconds(n, sr)
    phase = 2 * np.pi * hz * (t + 0.006 * 0.05 * (1 - np.exp(-t / 0.05)))
    out = np.zeros(n)
    for k, amp in enumerate((0.8, 0.70, 0.46, 0.20, 0.10, 0.05), 1):
        amp *= gen.uniform(0.88, 1.12) * (1.0 if k < 3 else 0.5 + vel)
        out += amp * np.sin(k * phase) * np.exp(-6.91 * t / (3.4 / k**0.85))
    out += 0.12 * vel * _thud(n, 420, 0.03, gen, sr)
    return 0.7 * vel * _damp(_soften(out, 0.008, sr), hold, 0.22, sr)


def bowed(hz, vel, hold, gen, sr, attack=0.03, release=0.12, players=2, top=900.0):
    """Bowed strings, warm, no rasp. Long attack: the airy pad.
    Each player drifts in pitch and pressure alone, so the sound moves without a chorus effect."""
    n = int((hold + release) * sr)
    t = kit.seconds(n, sr)
    slow = np.linspace(0, 1, max(int(n / sr * 3), 2) + 2)
    out = np.zeros(n)
    for _ in range(players):
        cents = gen.normal(0, 3.0) + np.interp(t / t[-1], slow, gen.normal(0, 2.0, len(slow)))
        vibrato = 3.0 * np.sin(2 * np.pi * gen.uniform(4.2, 5.2) * t + gen.uniform(0, 6)) * np.clip(t - 0.5, 0, 1)
        angle = 2 * np.pi * np.cumsum(hz * 2 ** ((cents + vibrato) / 1200)) / sr + gen.uniform(0, 6)
        pressure = 1 + 0.22 * np.interp(t / t[-1], slow, gen.standard_normal(len(slow)))
        # sin(k a) comes from the two before it, far cheaper than a sine for every partial.
        before, now, twice = np.zeros(n), np.sin(angle), 2 * np.cos(angle)
        for k in range(1, 8):
            level = k**-1.25 * np.exp(-(k - 1) * hz / top)
            out += level * now * (pressure if k == 1 else pressure**1.5)
            before, now = now, twice * now - before
        # Breath: noise too slow to hiss, riding on the octave.
        wobble = np.interp(t, np.arange(0, t[-1] + 0.05, 0.02), gen.standard_normal(int((t[-1] + 0.05) / 0.02) + 1))
        out += 0.07 * wobble * np.sin(2 * angle)
    # Players near one pitch cancel for seconds at a time. Good ones hear it and lean in, so
    # most of that swell is taken back out, measured over half a second.
    window = min(int(0.5 * sr), n)
    power = np.concatenate([[0.0], np.cumsum(out**2)])
    ends = np.clip(np.arange(n) + window // 2, window, n)
    level = np.sqrt((power[ends] - power[ends - window]) / window)
    out *= (np.mean(level) / (level + 0.05 * np.mean(level))) ** 0.8 / np.mean(level) * players**0.5
    shape = np.sin(np.clip(t / attack, 0, 1) * np.pi / 2) ** 2
    shape *= np.cos(np.clip((t - hold) / release, 0, 1) * np.pi / 2) ** 2
    return vel * out * shape / players**0.5


def frame_drum(hz, vel, hold, gen, sr):
    """A palm on a loose skin. `hz` is the skin's note; it sags as the skin relaxes."""
    length = 0.42 * (90 / hz) ** 0.4
    n = int(length * sr)
    t = kit.seconds(n, sr)
    hz *= gen.uniform(0.985, 1.015)
    out = kit.glide(hz * (1 + 0.16 * vel * np.exp(-t / 0.03)), sr) * np.exp(-6.91 * t / length)
    out += kit.modes(n, [(hz * 1.59, 0.16, 0.30 * vel), (hz * 2.14, 0.11, 0.20 * vel)], sr)
    out += 0.12 * vel * _thud(n, 350 + 500 * vel, 0.025, gen, sr)
    return vel * kit.fade(_soften(out, 0.004, sr), 1.0 / sr, 0.05, sr)


def finger_tap(hz, vel, hold, gen, sr):
    """Fingertips near the rim of the same drum: short, woody, still soft."""
    n = int(0.14 * sr)
    hz *= gen.uniform(0.97, 1.03)
    out = kit.modes(n, [(hz, 0.11, 0.7), (hz * 1.52, 0.07, 0.4), (hz * 2.3, 0.04, 0.2 * vel)], sr)
    out += 0.16 * vel * _thud(n, 1300, 0.014, gen, sr)
    return 0.8 * vel * kit.fade(_soften(out, 0.002, sr), 1.0 / sr, 0.03, sr)


def shaker(hz, vel, hold, gen, sr):
    """Seeds in a gourd: many tiny landings under one stroke, not a burst of plain noise."""
    n = int(0.13 * sr)
    grains = gen.standard_normal(n) * (gen.random(n) < 0.10)
    out = kit.biquad(grains, "band", hz * gen.uniform(0.94, 1.06), 0.9, 0.0, sr)
    out = kit.biquad(out, "low", hz * 1.5, 0.6, 0.0, sr)
    t = kit.seconds(n, sr)
    middle = 0.035 - 0.015 * vel
    out *= np.exp(-(((t - middle) / np.where(t < middle, 0.016, 0.030)) ** 2))
    return vel * kit.fade(out, 0.002, 0.02, sr)


def coin(hz, vel, hold, gen, sr):
    """A fired clay coin: bar-like partials, short, no metal glare."""
    n = int(0.5 * sr)
    partials = [(hz, 0.34, 0.8), (hz * 1.51, 0.2, 0.35), (hz * 2.42, 0.09, 0.2 * vel)]
    return vel * kit.fade(_soften(kit.modes(n, partials, sr), 0.0015, sr), 1.0 / sr, 0.05, sr)


def clay_chime(hz, vel, hold, gen, sr):
    n = int(1.6 * sr)
    partials = [(hz, 1.3, 0.8), (hz * 1.006, 0.9, 0.3), (hz * 2.71, 0.35, 0.22 * vel), (hz * 5.1, 0.1, 0.06 * vel)]
    return vel * kit.fade(_soften(kit.modes(n, partials, sr), 0.003, sr), 1.0 / sr, 0.2, sr)


# --- The room -----------------------------------------------------------------


def add_note(into: np.ndarray, note: np.ndarray, at: float, gain: float, pan: float, sr: int) -> None:
    """Pan -1 left to 1 right: level, plus the fraction of a millisecond the far ear waits."""
    if into.ndim == 1:
        kit.place(into, note, at, gain, sr)
        return
    angle = (pan + 1) * np.pi / 4
    late = 0.0003 * pan
    kit.place(into[:, 0], note, at + max(late, 0), gain * np.cos(angle), sr)
    kit.place(into[:, 1], note, at + max(-late, 0), gain * np.sin(angle), sr)


def room(x: np.ndarray, wet: float, length: float, sr: int, dark: float = 2400.0, seed: int = 7) -> np.ndarray:
    """A small wooden room: a tail of noise that fades sooner the higher it is. Left and right
    get their own tail, which is what makes it wide. Keeps the input's length."""
    n = int(length * sr)
    gen = kit.rng(seed)
    sides = 1 if x.ndim == 1 else 2
    t = kit.seconds(n, sr)
    tail = np.zeros((n, sides))
    for low, high, share in ((160, 500, 1.0), (500, 1300, 0.7), (1300, dark, 0.4)):
        for side in range(sides):
            band = kit.biquad(kit.biquad(gen.standard_normal(n), "high", low, 0.7, 0.0, sr), "low", high, 0.7, 0.0, sr)
            tail[:, side] += band / np.std(band) * np.exp(-6.91 * t / (length * share)) * share
    tail *= np.clip(t / 0.02, 0, 1)[:, None]
    # Scaled so that `wet` is the echo's level against the note itself, where the notes are.
    heard = np.abs(np.fft.rfft(tail, axis=0)) ** 2
    pitches = np.fft.rfftfreq(n, 1 / sr)
    tail /= np.sqrt(heard[(pitches > 200) & (pitches < 1000)].mean(axis=0))
    size = int(2 ** np.ceil(np.log2(len(x) + n)))
    dry = x[:, None] if x.ndim == 1 else x
    # The two sides feed each other a little, as walls do.
    feed = dry if sides == 1 else 0.75 * dry + 0.25 * dry[:, ::-1]
    out = np.fft.irfft(np.fft.rfft(feed, size, axis=0) * np.fft.rfft(tail, size, axis=0), size, axis=0)
    out = dry + wet * out[: len(x)]
    return out[:, 0] if x.ndim == 1 else out
