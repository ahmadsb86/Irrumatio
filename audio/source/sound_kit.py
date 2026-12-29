"""Shared tools for making and measuring the game's sounds. Needs only numpy.

Every filter works on the whole signal in the frequency domain with a real
filter's response (so it rings after a hit, never before it), padded so the tail
does not wrap round to the start.
"""

import wave

import numpy as np

SR = 44100


def seconds(n: int, sr: int = SR) -> np.ndarray:
    return np.arange(n) / sr


def rng(seed: int) -> np.random.Generator:
    return np.random.default_rng(seed)


# --- Filters ------------------------------------------------------------------


def _apply(x: np.ndarray, response, sr: int) -> np.ndarray:
    n = x.shape[0]
    size = int(2 ** np.ceil(np.log2(n + sr // 2)))
    w = np.exp(-2j * np.pi * np.fft.rfftfreq(size))
    h = response(w)
    spectrum = np.fft.rfft(x, size, axis=0)
    out = np.fft.irfft(spectrum * (h if x.ndim == 1 else h[:, None]), size, axis=0)
    return out[:n]


def biquad(x: np.ndarray, kind: str, freq: float, q: float = 0.707, gain_db: float = 0.0, sr: int = SR) -> np.ndarray:
    """kind: low, high, band, peak, lowshelf, highshelf (the Audio EQ Cookbook's)."""
    freq = min(freq, sr * 0.49)
    a = 10 ** (gain_db / 40)
    w0 = 2 * np.pi * freq / sr
    c, alpha = np.cos(w0), np.sin(w0) / (2 * q)
    root = 2 * np.sqrt(a) * alpha
    if kind == "low":
        b, d = [(1 - c) / 2, 1 - c, (1 - c) / 2], [1 + alpha, -2 * c, 1 - alpha]
    elif kind == "high":
        b, d = [(1 + c) / 2, -(1 + c), (1 + c) / 2], [1 + alpha, -2 * c, 1 - alpha]
    elif kind == "band":
        b, d = [alpha, 0, -alpha], [1 + alpha, -2 * c, 1 - alpha]
    elif kind == "peak":
        b, d = [1 + alpha * a, -2 * c, 1 - alpha * a], [1 + alpha / a, -2 * c, 1 - alpha / a]
    elif kind == "lowshelf":
        b = [a * ((a + 1) - (a - 1) * c + root), 2 * a * ((a - 1) - (a + 1) * c), a * ((a + 1) - (a - 1) * c - root)]
        d = [(a + 1) + (a - 1) * c + root, -2 * ((a - 1) + (a + 1) * c), (a + 1) + (a - 1) * c - root]
    elif kind == "highshelf":
        b = [a * ((a + 1) + (a - 1) * c + root), -2 * a * ((a - 1) + (a + 1) * c), a * ((a + 1) + (a - 1) * c - root)]
        d = [(a + 1) - (a - 1) * c + root, 2 * ((a - 1) - (a + 1) * c), (a + 1) - (a - 1) * c - root]
    else:
        raise ValueError(kind)
    return _apply(x, lambda z: (b[0] + b[1] * z + b[2] * z**2) / (d[0] + d[1] * z + d[2] * z**2), sr)


# --- Sources ------------------------------------------------------------------


def modes(n: int, partials, sr: int = SR) -> np.ndarray:
    """A struck body: partials are (frequency Hz, decay to -60 dB in seconds, loudness)."""
    t = seconds(n, sr)
    out = np.zeros(n)
    for freq, decay, amp in partials:
        if freq < sr * 0.45:
            out += amp * np.sin(2 * np.pi * freq * t) * np.exp(-6.91 * t / decay)
    return out


def glide(freqs: np.ndarray, sr: int = SR) -> np.ndarray:
    """A sine whose frequency follows `freqs`, one value a sample."""
    return np.sin(2 * np.pi * np.cumsum(freqs) / sr)


def decay(n: int, attack: float, length: float, sr: int = SR) -> np.ndarray:
    """Rises over `attack` seconds, then falls to -60 dB in `length` seconds."""
    t = seconds(n, sr)
    rise = np.clip(t / max(attack, 1.0 / sr), 0.0, 1.0)
    return np.sin(rise * np.pi / 2) ** 2 * np.exp(-6.91 * np.maximum(t - attack, 0.0) / length)


def fade(x: np.ndarray, start: float = 0.001, end: float = 0.01, sr: int = SR) -> np.ndarray:
    """No click at either end."""
    out = x.copy()
    a, b = max(int(start * sr), 1), max(int(end * sr), 1)
    ramp_in, ramp_out = np.linspace(0, 1, a) ** 2, np.linspace(1, 0, b) ** 2
    if x.ndim == 2:
        ramp_in, ramp_out = ramp_in[:, None], ramp_out[:, None]
    out[:a] *= ramp_in
    out[-b:] *= ramp_out
    return out


def place(into: np.ndarray, x: np.ndarray, at: float, gain: float = 1.0, sr: int = SR) -> None:
    """Adds `x` into a longer sound at `at` seconds; what sticks out is cut."""
    i = int(at * sr)
    n = min(len(x), len(into) - i)
    if n > 0:
        into[i : i + n] += x[:n] * gain


def soft_clip(x: np.ndarray, drive: float = 1.0) -> np.ndarray:
    return np.tanh(x * drive) / np.tanh(drive)


# --- Measuring ----------------------------------------------------------------


def loudness(x: np.ndarray, window: float = 0.4, sr: int = SR) -> float:
    """The loudest `window` seconds, in LUFS (BS.1770 weighting). A sound shorter than
    the window is measured as if silence followed. Use 3 s windows and up for music."""
    if x.ndim == 1:
        x = x[:, None]
    weighted = biquad(x, "highshelf", 1681.97, 0.7072, 4.0, sr)
    weighted = biquad(weighted, "high", 38.13, 0.5003, 0.0, sr)
    power = np.sum(weighted**2, axis=1)
    size = int(window * sr)
    if len(power) < size:
        power = np.pad(power, (0, size - len(power)))
    total = np.concatenate([[0.0], np.cumsum(power)])
    best = np.max(total[size:] - total[:-size]) / size
    return float(-0.691 + 10 * np.log10(max(best, 1e-12)))


def peak_db(x: np.ndarray) -> float:
    return float(20 * np.log10(max(np.max(np.abs(x)), 1e-9)))


def balance(x: np.ndarray, sr: int = SR) -> dict[str, float]:
    """Share of the energy (percent) in each part of the range, and the centre in Hz."""
    mono = x if x.ndim == 1 else x.mean(axis=1)
    power = np.abs(np.fft.rfft(mono)) ** 2
    freqs = np.fft.rfftfreq(len(mono), 1 / sr)
    total = max(power.sum(), 1e-12)
    parts = {"low<150": (0, 150), "body<800": (150, 800), "mid<3k": (800, 3000), "high<8k": (3000, 8000), "air": (8000, sr)}
    out = {k: round(100 * power[(freqs >= a) & (freqs < b)].sum() / total, 1) for k, (a, b) in parts.items()}
    out["centre"] = round(float((power * freqs).sum() / total))
    return out


def to_loudness(x: np.ndarray, lufs: float, ceiling_db: float = -1.5, window: float = 0.4, sr: int = SR) -> np.ndarray:
    """Scaled to this loudness, or as near as the peak ceiling lets it."""
    gain = lufs - loudness(x, window, sr)
    return x * 10 ** (min(gain, ceiling_db - peak_db(x)) / 20)


# --- Files --------------------------------------------------------------------


def write_wav(path, x: np.ndarray, sr: int = SR) -> None:
    """16 bit, with dither so quiet tails stay smooth."""
    channels = 1 if x.ndim == 1 else x.shape[1]
    noise = np.random.default_rng(1)
    dither = (noise.random(x.shape) - noise.random(x.shape)) / 32768
    data = np.clip(np.round((x + dither) * 32767), -32768, 32767).astype("<i2")
    with wave.open(str(path), "wb") as f:
        f.setnchannels(channels)
        f.setsampwidth(2)
        f.setframerate(sr)
        f.writeframes(data.tobytes())


def read_wav(path) -> tuple[np.ndarray, int]:
    with wave.open(str(path), "rb") as f:
        data = np.frombuffer(f.readframes(f.getnframes()), "<i2").astype(float) / 32768
        channels = f.getnchannels()
        return (data if channels == 1 else data.reshape(-1, channels)), f.getframerate()
