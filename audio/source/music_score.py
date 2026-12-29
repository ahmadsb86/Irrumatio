"""The tune, written out. F major, 4/4, 80 beats a minute, 16 bars.

The motif is five notes: A C G - F D. Up a third, a leap of a fifth onto a note that leans,
then it lets go. It is stated (bar 1), answered higher (3), climbs (5-7), turns upside down in
the low piano (9), peaks a fourth higher (11), and comes home quietly (13).

  1 F add9    2 Am7/E    3 Dm9      4 Bb add9
  5 F/A       6 Gm9      7 Ebmaj7   8 C9sus - C9      (Eb: borrowed, the first surprise)
  9 Dm9      10 G7/B    11 Bbmaj7  12 Bbm6            (B natural lifts, D flat darkens)
 13 F/A      14 Dm7     15 Gm9     16 C9sus - C9

One string a bar. A note is "beat pitch[/hold in beats] velocity"; + joins pitches struck
together. No hold means it rings by itself.
"""

BARS, BEATS, BPM = 16, 4, 80
BEAT = 60.0 / BPM

# Voices listed low to high. Where a pitch stays from one chord to the next it is held, not
# played again: most bars move only one or two voices. A bar may change at beat 3.
PAD = [
    ["F3 A3 C4 G4"], ["E3 A3 C4 G4"], ["D3 F3 C4 E4"], ["Bb2 F3 C4 D4"],
    ["A2 F3 C4 G4"], ["G2 F3 Bb3 D4 G4"], ["G2 Eb3 Bb3 D4 G4"], ["C3 F3 Bb3 D4 G4", "C3 E3 Bb3 D4 G4"],
    ["D3 F3 A3 C4"], ["B2 F3 G3 D4"], ["Bb2 F3 A3 D4 F4"], ["Bb2 F3 G3 Db4 F4"],
    ["A2 F3 G3 C4"], ["D3 F3 A3 C4"], ["D3 F3 G3 Bb3"], ["C3 F3 G3 Bb3 D4", "C3 E3 G3 Bb3 D4"],
]  # fmt: skip
PAD_ARC = [0.80, 0.82, 0.88, 0.92, 0.95, 1.05, 1.08, 0.86, 0.70, 0.80, 1.10, 1.0, 0.82, 0.78, 0.78, 0.74]

KALIMBA = [
    "1 A4 .62, 1.5 C5 .70, 2 G5 .88, 3.5 F5 .66, 4 D5 .72",
    "2 C5 .58",
    "1 A4 .64, 1.5 D5 .72, 2 A5 .92, 3.5 G5 .70, 4 E5 .74",
    "2 D5 .60",
    "2 C5 .60, 2.5 F5 .70, 3 A5 .84, 4.5 C6 .72",
    "1 Bb5 .90, 2.5 A5 .74, 3 F5 .72, 4 D5 .60",
    "1 G5 .82, 2.5 F5 .64, 3 D5 .66, 4 Bb4 .54",
    "1.5 C5 .56",
    "",
    "4 F5 .44",
    "1 D5 .76, 1.5 F5 .84, 2 C6 1.0, 3.5 Bb5 .80, 4 G5 .84",
    "2.5 F5 .64, 3 Db5 .66",
    "1 A4 .48, 1.5 C5 .54, 2 G5 .68, 3.5 F5 .50, 4 D5 .54",
    "2 C5 .46, 3 A4 .42",
    "1.5 D5 .52, 2 Bb4 .46, 2.5 A4 .54",
    "1 G4 .46",
]
# The piano holds the floor under the kalimba in the menu, where there is no bass, and takes
# the tune itself in bars 9 and 10: the motif turned upside down.
PIANO = [
    "1 F3/3 .40, 2 C4/2 .30",
    "1 E3/3 .34, 3 C4/1.5 .26",
    "1 D3/3 .40, 2.5 A3/2 .30",
    "1 Bb2/3.5 .42, 3 C4/1 .34, 3.5 D4/1 .38, 4 F4/2 .32",
    "1 A2/3.5 .42, 2 F3/2 .30",
    "1 G2/3.5 .46, 2.5 D4/2 .34",
    "1 Eb3/3.5 .46, 3 Bb3/2 .34",
    "1 C3/3.5 .42, 2.5 F4/.5 .34, 3 E4/1.8 .40",
    "1 D3/3.5 .40, 1 E5/.6 .60, 1.5 C5/.6 .56, 2 F4/1.6 .66, 3.5 G4/.6 .54, 4 A4/2 .60",
    "1 B2/3.5 .42, 2 B4/1.5 .56, 3.5 D5/1.2 .52",
    "1 Bb2/3.5 .56, 1 D4/.6 .46, 1.5 F4/.6 .50, 2 C5/1.6 .62, 3.5 Bb4/.6 .50, 4 G4/2 .54",
    "1 Bb2/3.5 .44, 3 G3+Db4/2 .36",
    "1 A2/3.5 .34",
    "1 D3/3 .32, 3.5 F4/1.5 .28",
    "1 G2/3.5 .34, 3.5 F3/1 .28, 4 Bb3/1.5 .28",
    "1 C3/3.5 .32, 2.5 F4/.5 .28, 3 E4/1.8 .32",
]

# Keeps under the tune, and speaks up in its rests with the motif's first three notes.
MARIMBA = [
    "1 F3 .58, 1.5 C4 .50, 2.5 G4 .62, 3.5 C4 .44",
    "1.5 A3 .46, 3 E4 .60, 3.5 G4 .66, 4 D5 .80, 4.75 C5 .56",
    "1 D3 .58, 1.5 A3 .50, 2.5 E4 .62, 3.5 C4 .48, 4 A3 .52",
    "1.5 F3 .46, 3 D4 .60, 3.5 F4 .66, 4 C5 .80, 4.75 A4 .58",
    "1 A3 .60, 1.5 C4 .52, 2 F4 .62, 3 G4 .66, 3.5 C4 .50, 4.5 F4 .56",
    "1 Bb3 .62, 1.5 D4 .54, 2 F4 .64, 2.75 A4 .74, 3.5 F4 .56, 4 D4 .54",
    "1 Bb3 .62, 1.5 D4 .54, 2 G4 .66, 3 F4 .60, 3.5 D4 .52, 4.5 Bb3 .46",
    "1 C4 .54, 2.5 Bb3 .54, 2.75 D4 .60, 3 G4 .74, 4 E4 .56",
    "1 A3+C4 .50, 2.5 D4 .46",
    "1 G3+D4 .50, 2.5 F4 .50, 3 D4 .42, 4.5 G3 .44",
    "1 F3 .62, 1.5 A3 .58, 2 D4 .66, 2.5 F4 .72, 3 C5 .82, 3.75 F4 .62, 4 D4 .66, 4.5 Bb3 .58",
    "1 Bb3 .60, 1.5 Db4 .56, 2 G4 .70, 3.5 F4 .50, 4 Db4 .48",
    "1.5 C4 .44, 2.5 G4 .50, 3.5 F3 .40",
    "1 D3 .46, 2.5 A3 .44, 3 A3 .52, 3.5 C4 .56, 4 G4 .64",
    "1.5 Bb3 .44, 2 D4 .48, 3 F4 .54, 3.75 A4 .50, 4 G4 .46",
    "1.5 G3 .42, 3 Bb3 .46, 3.5 D4 .50, 4.25 G4 .52",
]

BASS = [
    "1 F2/2.2 .80, 3.5 C2/1.3 .56",
    "1 E2/2.6 .72, 4 A1/.9 .54",
    "1 D2/2.2 .78, 3.5 A2/.5 .50, 4 C2/.9 .58",
    "1 Bb1/3 .78, 4 F2/.9 .52",
    "1 A1/2.2 .76, 3.5 C2/1.3 .56",
    "1 G1/2.2 .82, 3 D2/1 .58, 4 F2/.9 .60",
    "1 Eb2/2.6 .84, 4 Bb1/.9 .58",
    "1 C2/3 .74",
    "1 D2/3.4 .62",
    "1 B1/2.4 .66, 3.5 G2/1.3 .52",
    "1 Bb1/2.2 .86, 3 F2/.8 .60, 4 D2/.9 .64",
    "1 Bb1/2.4 .76, 3.5 Db2/1.3 .60",
    "1 A1/3.2 .64",
    "1 D2/2.4 .64, 3.5 A1/1.3 .50",
    "1 G1/2.4 .68, 4 D2/.9 .48",
    "1 C2/2.2 .64, 3.5 G2/.5 .44, 4 E2/.8 .52",
]
# A heartbeat: two beats close together, then a wait. It skips where the music holds its breath.
HEART = [
    "1 .70, 1.5 .42, 3 .56", "1 .64, 3 .56, 3.5 .36", "1 .70, 1.5 .42, 3 .56", "1 .64, 3 .56, 4.5 .32",
    "1 .72, 1.5 .44, 3 .60", "1 .74, 2.5 .40, 3 .60", "1 .74, 1.5 .44, 3 .60, 4 .40", "1 .62",
    "1 .52, 1.5 .30", "1 .56, 3 .46, 3.5 .32", "1 .80, 1.5 .48, 3 .66, 4 .48", "1 .70, 3 .52",
    "1 .56, 1.5 .34", "1 .58, 3 .46", "1 .60, 1.5 .36, 3 .48", "1 .54, 4 .40, 4.5 .46",
]  # fmt: skip

# The drive layer. Each bar has a low, a middle and a colour note; l m c below pick from them,
# and capitals are leaned on: 3+3+2 eighths, so it pulls against the four square beats.
DRIVE_NOTES = [
    "F3 C4 G3", "E3 A3 G3", "D3 A3 E3", "Bb2 F3 D3", "A2 F3 C3", "G2 D3 Bb2", "Eb3 Bb3 G3", "C3 G3 Bb3",
    "D3 A3 F3", "B2 G3 D3", "Bb2 F3 D3", "Bb2 F3 Db3", "A2 F3 C3", "D3 A3 C3", "G2 D3 F3", "C3 G3 Bb3",
]  # fmt: skip
DRIVE_FIGURES = {
    "a": "1 L, 1.75 l, 2 m, 2.5 L, 3.25 l, 3.5 m, 4 C, 4.5 l",
    "b": "1 L, 1.5 l, 2 m, 2.5 L, 3 l, 3.5 m, 3.75 l, 4 C, 4.75 m",
    "c": "1 L, 2.5 L, 3.5 l, 4 M",
    "d": "1 L, 1.75 l, 2 m, 2.5 L, 3 C",
}
DRIVE_PLAN = "abababbdccbbabbd"
DRIVE_ARC = [0.78, 0.80, 0.84, 0.86, 0.90, 0.95, 1.0, 0.92, 0.70, 0.78, 1.06, 1.0, 0.84, 0.86, 0.90, 0.92]
# Sixteenths, one character each: 0 is silence, 9 is loudest. D the palm, T the fingertips.
DRIVE_DRUM = {
    "a": ("8000005060000040", "0020700200207020"),
    "b": ("8000005060050000", "0020702002007032"),
    "c": ("7000004000000000", "0000500000005000"),
    "d": ("8000005070000000", "0020700200456780"),
}
DRIVE_SHAKER = {
    "a": "3252325232523252",
    "b": "3252325232543254",
    "c": "2040204020402040",
    "d": "3252325232000000",
}


def notes(line: str):
    """Yields (beat from 0, pitch, hold in beats or None, velocity)."""
    for item in filter(None, (part.strip() for part in line.split(","))):
        fields = item.split()
        beat, vel = float(fields[0]) - 1, float(fields[-1])
        for pitch in fields[1].split("/")[0].split("+") if len(fields) == 3 else [""]:
            hold = float(fields[1].split("/")[1]) if len(fields) == 3 and "/" in fields[1] else None
            yield beat, pitch, hold, vel


def pad_voices():
    """The chords as held notes: (start beat, length in beats, pitch). Repeated pitches join."""
    changes = []
    for bar, chords in enumerate(PAD):
        for i, chord in enumerate(chords):
            changes.append((bar * BEATS + i * BEATS // 2, chord.split()))
    ends = [at for at, _ in changes[1:]] + [BARS * BEATS]
    held = {}
    for (at, chord), end in zip(changes, ends):
        for pitch in [p for p in held if p not in chord]:
            start, stop = held.pop(pitch)
            yield start, stop - start, pitch
        for pitch in chord:
            held[pitch] = (held.get(pitch, (at, 0))[0], end)
    for pitch, (start, stop) in held.items():
        yield start, stop - start, pitch
