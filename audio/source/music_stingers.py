"""Short musical answers to what happens in a match, played by the same band as the music.

Each is a list of (seconds, player, pitches, hold in seconds, velocity, pan). Good news climbs
in the kalimba; bad news falls in the low wood and piano, so the ear sorts them before the mind.
"""

import numpy as np

import music_instruments as band
import sound_kit as kit

SR = 44100
K, P, M, B = band.kalimba, band.felt_piano, band.marimba, band.upright_bass
D, T, S, C = band.frame_drum, band.finger_tap, band.bowed, band.coin

# name: (length, loudness, notes)
STINGERS = {
    # The motif's leap, hurried, and it lands a step higher than it began to fall.
    "flag_taken_ours": (1.2, -20.0, [
        (0.00, K, "A4", 1, 0.70, -0.2), (0.00, M, "F3", 1, 0.55, 0.1), (0.00, T, "A3", 1, 0.4, 0.2),
        (0.11, K, "C5", 1, 0.78, 0.2), (0.11, M, "C4", 1, 0.55, 0.2),
        (0.22, K, "G5", 1, 0.95, -0.1), (0.22, M, "G4", 1, 0.65, 0.3), (0.22, D, "F2", 1, 0.6, 0),
        (0.44, K, "A5", 1, 0.95, 0.15), (0.44, K, "C5", 1, 0.55, -0.2), (0.44, M, "F4", 1, 0.6, 0.2),
        (0.44, B, "F2", 0.5, 0.6, 0),
    ]),
    # Two knocks and a fall, low, onto B flat minor with its tritone: no kalimba, no climb.
    "flag_taken_theirs": (1.2, -19.0, [
        (0.00, D, "F2", 1, 0.95, 0), (0.00, M, "F3 Bb2", 1, 0.85, -0.15), (0.00, P, "F3 Db3", 0.15, 0.7, 0.1),
        (0.17, D, "F2", 1, 0.75, 0), (0.17, M, "F3 Bb2", 1, 0.75, -0.15), (0.17, P, "F3 Db3", 0.2, 0.65, 0.1),
        (0.50, D, "D2", 1, 1.0, 0), (0.50, M, "Db3 G3", 1, 0.95, -0.15), (0.50, P, "Db3 G3", 0.55, 0.8, 0.1),
        (0.50, B, "Bb1", 0.6, 0.9, 0),
    ]),
    # A small stumble: down a fourth, then the wood bounces twice.
    "flag_dropped": (0.8, -23.0, [
        (0.00, K, "D5", 1, 0.6, -0.1), (0.00, M, "D4", 1, 0.6, 0.1),
        (0.13, K, "A4", 1, 0.55, 0.1), (0.13, M, "A3", 1, 0.65, 0.1),
        (0.29, T, "D3", 1, 0.5, 0.1), (0.40, T, "D3", 1, 0.3, 0.1), (0.47, T, "D3", 1, 0.18, 0.1),
    ]),
    # A held note lets go into the home chord.
    "flag_home": (1.0, -22.0, [
        (0.00, K, "G4", 1, 0.62, 0.1), (0.00, M, "Bb3", 1, 0.5, -0.1), (0.00, P, "C3", 0.2, 0.45, 0),
        (0.21, K, "F4", 1, 0.72, 0.1), (0.21, K, "C5", 1, 0.40, -0.2), (0.21, M, "A3", 1, 0.55, -0.1),
        (0.21, P, "F3 C4", 0.6, 0.5, 0), (0.21, D, "F2", 1, 0.45, 0),
    ]),
    "capture_ours": (2.5, -18.0, [
        (0.00, K, "A4", 1, 0.72, -0.2), (0.00, M, "A3", 1, 0.6, 0.2),
        (0.14, K, "C5", 1, 0.80, 0.2), (0.14, M, "C4", 1, 0.6, 0.2),
        (0.28, K, "G5", 1, 1.0, -0.1), (0.28, P, "Bb3 D4", 0.5, 0.65, 0), (0.28, B, "Bb1", 0.5, 0.85, 0),
        (0.28, D, "F2", 1, 0.85, 0), (0.28, M, "G4", 1, 0.65, 0.3),
        (0.56, K, "F5", 1, 0.75, 0.1), (0.56, M, "D4", 1, 0.55, 0.2), (0.56, T, "A3", 1, 0.5, 0.2),
        (0.70, K, "G5", 1, 0.82, -0.1), (0.70, M, "E4", 1, 0.6, 0.2), (0.70, T, "A3", 1, 0.6, 0.2),
        (0.84, K, "A5", 1, 1.0, 0.1), (0.85, K, "C5", 1, 0.6, -0.2), (0.84, P, "F3 C4 A4", 1.2, 0.7, 0),
        (0.84, B, "F2", 1.0, 0.85, 0), (0.84, D, "F2", 1, 0.9, 0), (0.84, S, "F3 C4 A4", 1.0, 0.10, 0),
        (1.12, M, "F4", 1, 0.5, 0.3), (1.26, M, "A4", 1, 0.5, 0.3), (1.40, K, "C6", 1, 0.5, 0.2),
    ]),
    # Falls through the minor subdominant and still lands on its feet.
    "capture_theirs": (2.2, -20.0, [
        (0.00, P, "A4", 0.3, 0.65, 0), (0.00, M, "A3", 1, 0.55, -0.2), (0.00, D, "F2", 1, 0.6, 0),
        (0.24, P, "F4", 0.3, 0.6, 0), (0.24, M, "F3", 1, 0.55, -0.2),
        (0.48, P, "Db4 G3", 0.55, 0.72, 0), (0.48, B, "Bb1", 0.5, 0.8, 0), (0.48, M, "G3", 1, 0.6, -0.2),
        (0.48, S, "Bb2 F3 Db4", 0.5, 0.10, 0), (0.48, D, "D2", 1, 0.7, 0),
        (1.02, P, "C4 F3 A3", 0.9, 0.5, 0), (1.02, B, "A1", 0.8, 0.6, 0), (1.02, M, "C4", 1, 0.4, -0.2),
    ]),
    # The whole motif, its climb from bar 11, and the ending the music itself never gives.
    "win": (5.0, -17.0, [
        (0.00, K, "A4", 1, 0.70, -0.2), (0.00, P, "F3", 0.4, 0.5, 0), (0.24, K, "C5", 1, 0.78, 0.2),
        (0.48, K, "G5", 1, 0.95, -0.1), (0.48, B, "F2", 0.9, 0.8, 0), (0.48, D, "F2", 1, 0.75, 0),
        (0.48, P, "A3 C4", 0.8, 0.55, 0), (0.72, M, "C4", 1, 0.5, 0.3), (0.96, M, "F4", 1, 0.55, 0.3),
        (1.09, K, "F5", 1, 0.72, 0.1), (1.21, M, "A4", 1, 0.55, 0.3),
        (1.33, K, "D5", 1, 0.80, -0.1), (1.33, B, "Bb1", 0.9, 0.85, 0), (1.33, P, "Bb3 D4", 0.5, 0.55, 0),
        (1.33, D, "F2", 1, 0.7, 0), (1.33, S, "Bb2 F3 D4", 0.75, 0.10, 0), (1.57, K, "F5", 1, 0.85, 0.2),
        (1.81, K, "C6", 1, 1.0, -0.1), (1.81, M, "D4 F4", 1, 0.6, 0.3), (1.81, T, "A3", 1, 0.5, 0.2),
        (2.17, B, "C2", 0.6, 0.8, 0), (2.17, S, "C3 E3 Bb3", 0.55, 0.10, 0), (2.17, P, "Bb3 E4", 0.5, 0.55, 0),
        (2.17, K, "Bb5", 1, 0.80, 0.1), (2.17, D, "F2", 1, 0.6, 0), (2.44, K, "G5", 1, 0.76, -0.1),
        (2.44, T, "A3", 1, 0.45, 0.2), (2.58, T, "A3", 1, 0.6, 0.2),
        # Broadens, then the last chord is rolled from the bottom.
        (2.76, B, "F2", 1.6, 0.9, 0), (2.76, D, "F2", 1, 0.95, 0), (2.76, S, "F3 C4 A4", 1.3, 0.13, 0),
        (2.76, P, "F3", 1.7, 0.7, 0), (2.79, P, "C4", 1.7, 0.65, 0), (2.82, P, "A4", 1.7, 0.6, 0),
        (2.85, K, "C5", 1, 0.7, -0.2), (2.88, K, "A5", 1, 0.95, 0.1),
        (3.36, M, "G4", 1, 0.45, 0.3), (3.60, K, "C6", 1, 0.55, 0.2), (3.88, K, "F5", 1, 0.45, -0.2),
    ]),
    # The motif slowly, alone; the leap no longer reaches, and the chord is kind about it.
    "lose": (4.5, -20.0, [
        (0.00, P, "A4", 0.5, 0.52, 0), (0.00, P, "F3", 0.9, 0.4, 0), (0.36, P, "C5", 0.5, 0.55, 0),
        (0.72, P, "F4", 0.9, 0.60, 0), (0.72, P, "Bb2 Db4", 1.1, 0.46, 0), (0.72, S, "Bb2 G3 Db4", 0.9, 0.09, 0),
        (0.72, B, "Bb1", 1.0, 0.55, 0), (1.34, P, "G4", 0.5, 0.5, 0),
        (1.86, P, "A4", 1.9, 0.56, 0), (1.86, P, "A2 F3 C4", 1.9, 0.44, 0), (1.86, S, "A2 F3 C4", 1.3, 0.09, 0),
        (1.86, B, "A1", 1.5, 0.5, 0), (2.60, K, "G4", 1, 0.36, 0.2), (2.96, K, "C5", 1, 0.34, -0.2),
    ]),
    "mint_taken": (0.9, -24.0, [
        (0.00, C, "C7", 1, 0.42, 0.1), (0.00, K, "D5", 1, 0.6, -0.1), (0.075, C, "F7", 1, 0.32, 0.2),
        (0.09, K, "G5", 1, 0.7, 0.1), (0.18, K, "C6", 1, 0.8, 0),
    ]),
    "mint_lost": (0.8, -26.0, [
        (0.00, C, "G6", 1, 0.25, 0.1), (0.00, K, "G4", 1, 0.55, -0.1), (0.00, M, "G3", 1, 0.4, 0),
        (0.14, K, "D4", 1, 0.55, 0.1), (0.14, M, "D3", 1, 0.5, 0),
    ]),
}  # fmt: skip


def render(name: str) -> np.ndarray:
    length, lufs, events = STINGERS[name]
    gen = kit.rng(sum(map(ord, name)))
    n = int(length * SR)
    out = np.zeros((n, 2))
    for at, player, pitches, hold, vel, pan in events:
        for pitch in pitches.split():
            extra = {"attack": 0.12, "release": 0.5} if player is S else {}
            note = player(band.hertz(pitch), vel, hold, gen, SR, **extra)
            late = abs(gen.normal(0, 0.003)) if at else 0.0
            band.add_note(out, note, at + late, 1.0, pan, SR)
    out = band.room(out, 0.30, 1.1, SR)
    out = kit.biquad(out, "high", 45, 0.7, 0.0, SR)
    # The ring dies away over the last part, sooner than it would, so nothing is cut off.
    out = kit.fade(out, 1.0 / SR, 0.3 * length, SR)
    return kit.to_loudness(out, lufs, -1.6, 0.4, SR)
