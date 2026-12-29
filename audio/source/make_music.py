"""Renders the music stems, stingers and ambience: python make_music.py OUT_DIR [name ...]

The stems are one piece split by instrument. They have one length and start together, and the
game fades each in and out. The tune is in music_score.py, the instruments in
music_instruments.py, the short pieces in music_stingers.py, the sky in music_ambience.py.
"""

import sys
from pathlib import Path

import numpy as np

import music_ambience as ambience
import music_instruments as band
import music_score as score
import music_stingers as stingers
import sound_kit as kit

SR = 32000
LOOP = int(score.BARS * score.BEATS * score.BEAT * SR)
TAIL = 9 * SR  # Longer than any note and its room, so the fold below loses nothing.

# Loudest 3 seconds of each stem alone, in LUFS. Set so the combinations land where they should.
LEVELS = {"music_pad": -28.5, "music_bells": -25.0, "music_marimba": -26.5, "music_bass": -29.5, "music_drive": -25.5}


def seconds_at(bar: int, beat: float, gen, loose: float = 0.005) -> float:
    """When a hand would really play it: off the beat a touch late, everything a touch uneven."""
    lazy = 0.009 if beat % 1 else 0.0
    return (bar * score.BEATS + beat) * score.BEAT + lazy + float(np.clip(gen.normal(0, loose), -0.012, 0.012))


def put(stem: np.ndarray, note: np.ndarray, at: float, gain: float = 1.0, pan: float = 0.0) -> None:
    """A note a hair before bar 1 belongs at the end of the loop."""
    band.add_note(stem, note, at % (LOOP / SR), gain, pan, SR)


def play(stem, part, player, gen, gain=1.0, pan=lambda pitch: 0.0, hold=1.0, arc=None) -> None:
    for bar, line in enumerate(part):
        for beat, pitch, beats, vel in score.notes(line):
            vel *= gen.uniform(0.94, 1.06)
            note = player(band.hertz(pitch), vel, (beats or hold) * score.BEAT, gen, SR)
            put(stem, note, seconds_at(bar, beat, gen), gain * (arc[bar] if arc else 1.0), pan(band.midi(pitch)))


def empty(channels: int) -> np.ndarray:
    return np.zeros((LOOP + TAIL, channels)) if channels > 1 else np.zeros(LOOP + TAIL)


def finish(stem: np.ndarray, name: str) -> np.ndarray:
    """What rings past the end is laid over the start, so the loop has no seam."""
    out = stem[:LOOP].copy()
    out[:TAIL] += stem[LOOP:]
    return kit.to_loudness(out, LEVELS[name], -3.0, 3.0, SR)


def pad() -> np.ndarray:
    gen = kit.rng(11)
    stem = empty(2)
    for i, (start, beats, pitch) in enumerate(score.pad_voices()):
        hz = band.hertz(pitch)
        # Starts before the beat, so that the chord has arrived when the beat does.
        early, length = 0.45, beats * score.BEAT
        note = band.bowed(hz, 1.0, length + 0.1, gen, SR, attack=1.2, release=1.5, players=4, top=1100.0)
        at = start * score.BEAT - early
        times = np.arange(-1, score.BARS + 2) * score.BEATS * score.BEAT + score.BEAT
        levels = [score.PAD_ARC[b % score.BARS] for b in range(-1, score.BARS + 2)]
        note *= np.interp((at + kit.seconds(len(note), SR)) % (LOOP / SR), times, levels)
        low = min(1.0, (hz / 150) ** 0.7)  # The bottom voice steps back: that room is the bass's.
        # A note held through many chords sinks behind the ones that move.
        held = (4 / max(beats, 4)) ** 0.3
        put(stem, note, at, low * held, (-0.45, 0.35, -0.15, 0.5, 0.0)[i % 5])
    stem = kit.biquad(stem, "high", 110, 0.6, 0.0, SR)
    stem = kit.biquad(stem, "low", 1800, 0.6, 0.0, SR)
    # A held note finds every peak and hole in a room: this seed is the most even of forty.
    return finish(band.room(stem, 0.9, 2.6, SR, seed=12), "music_pad")


def bells() -> np.ndarray:
    gen = kit.rng(12)
    stem = empty(2)
    # A kalimba's long tines sit in the middle and the scale climbs left and right in turn.
    play(stem, score.KALIMBA, band.kalimba, gen, 1.0, lambda m: 0.06 + 0.22 * (1 if m % 2 else -1))
    play(stem, score.PIANO, band.felt_piano, gen, 0.62, lambda m: (m - 60) / 60 - 0.05)
    return finish(band.room(stem, 0.38, 1.9, SR), "music_bells")


def marimba() -> np.ndarray:
    gen = kit.rng(13)
    stem = empty(2)
    play(stem, score.MARIMBA, band.marimba, gen, 1.0, lambda m: float(np.clip((m - 60) / 30 + 0.1, -0.4, 0.55)))
    return finish(band.room(stem, 0.30, 1.6, SR), "music_marimba")


def bass() -> np.ndarray:
    gen = kit.rng(14)
    stem = empty(1)
    play(stem, score.BASS, band.upright_bass, gen)
    for bar, line in enumerate(score.HEART):
        for beat, _, _, vel in score.notes(line):
            note = band.frame_drum(74.0, vel * gen.uniform(0.93, 1.07), 1, gen, SR)
            put(stem, note, seconds_at(bar, beat, gen, 0.004), 0.5)
    stem = kit.biquad(stem, "high", 36, 0.7, 0.0, SR)
    return finish(band.room(stem, 0.12, 0.9, SR), "music_bass")


def drive() -> np.ndarray:
    gen = kit.rng(15)
    stem = empty(2)
    for bar, kind in enumerate(score.DRIVE_PLAN):
        arc = score.DRIVE_ARC[bar]
        pitches = dict(zip("lmc", score.DRIVE_NOTES[bar].split()))
        for item in score.DRIVE_FIGURES[kind].split(", "):
            beat, which = float(item.split()[0]) - 1, item.split()[1]
            hz, leaned = band.hertz(pitches[which.lower()]), which.isupper()
            vel = arc * (0.85 if leaned else 0.45) * gen.uniform(0.93, 1.07)
            at = seconds_at(bar, beat, gen, 0.004)
            # A short bow and a muted mallet on one note: the bow pushes, the wood gives it an edge.
            bow = band.bowed(hz, vel, 0.17 if leaned else 0.09, gen, SR, 0.022, 0.12, 2, 1000.0)
            put(stem, bow, at - 0.012, 0.55, -0.25)
            muted = band.marimba(hz, vel, 1, gen, SR)[: int(0.35 * SR)]
            put(stem, muted * kit.decay(len(muted), 0.001, 0.4, SR), at, 0.5, 0.2)
        for step in range(16):
            palm, tips = (int(line[step]) / 9 for line in score.DRIVE_DRUM[kind])
            seeds = int(score.DRIVE_SHAKER[kind][step]) / 9
            at = seconds_at(bar, step / 4, gen, 0.004)
            if palm:
                put(stem, band.frame_drum(98.0, palm * arc * gen.uniform(0.92, 1.08), 1, gen, SR), at, 0.5, -0.05)
            if tips:
                put(stem, band.finger_tap(235.0, tips * arc * gen.uniform(0.9, 1.1), 1, gen, SR), at, 0.55, -0.3)
            if seeds:
                put(stem, band.shaker(5200.0, seeds * arc * gen.uniform(0.88, 1.12), 1, gen, SR), at - 0.02, 2.5, 0.35)
    stem = kit.biquad(stem, "high", 60, 0.7, 0.0, SR)
    return finish(band.room(stem, 0.18, 1.1, SR), "music_drive")


SOUNDS = {"music_pad": pad, "music_bells": bells, "music_marimba": marimba, "music_bass": bass, "music_drive": drive}


def main(out_dir: str, *names: str) -> None:
    makers = {name: (make, SR) for name, make in (SOUNDS | ambience.SOUNDS).items()}
    makers |= {name: (lambda name=name: stingers.render(name), stingers.SR) for name in stingers.STINGERS}
    unknown = [name for name in names if name not in makers]
    if unknown:
        sys.exit(f"No such sound: {', '.join(unknown)}. There are: {', '.join(makers)}")
    folder = Path(out_dir)
    folder.mkdir(parents=True, exist_ok=True)
    for name in names or makers:
        make, sr = makers[name]
        kit.write_wav(folder / f"{name}.wav", make(), sr)
        print(name, flush=True)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(*sys.argv[1:])
