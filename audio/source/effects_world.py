"""Feet, falling, building and teleporters."""

import numpy as np

import sound_kit as kit
from effects_parts import (A5, C5, C6, F3, F4, F5, F6, A6, C4, LUMP, PLATE, POT, breath_tone, curve, debris, effect,
                           layers, moving_air, pack, scrape, shape, strike, thud, tick, unit, vary, wander)
from sound_kit import SR

# --- Movement ---------------------------------------------------------------------


def footfall(r, n, pitch, ring, touch, bright, grit=0.05):
    """A small soft foot: heel, then the ball of the foot. Which is louder, and the gap, change every step."""
    heel = strike(r, n, shape(r, vary(r, pitch, 0.09), PLATE[:5], ring, 0.9, 0.7), touch, 0.7)
    ball = strike(r, n, shape(r, vary(r, pitch * 1.22, 0.1), PLATE[:5], ring * 0.7, 0.9, 0.8), touch * 0.8, 0.7)
    skin = tick(r, n, vary(r, bright, 0.15), 0.02, 0.5)
    return layers(
        n,
        (heel, 0.9),
        (ball, r.uniform(0.3, 0.55), r.uniform(0.026, 0.042)),
        (skin, 0.22),
        (pack(r, n, pitch * 2, ring * 0.9), 0.4),
        (debris(r, n, 5, 0.004, 0.07, 900, 2600, 0.01, 0), grit * r.uniform(0.6, 1.4)),
    )


@effect("step_clay", 8, 0.13, -31)
def step_clay(r, n, k):
    return footfall(r, n, 225, 0.075, 0.0042, 900)


@effect("step_stone", 6, 0.13, -30)
def step_stone(r, n, k):
    return footfall(r, n, 330, 0.055, 0.0022, 1700, 0.08)


@effect("step_ramp", 6, 0.15, -30)
def step_ramp(r, n, k):
    end = r.uniform(0.09, 0.12)
    speed = curve(n, (0.008, 0.2), (0.035, vary(r, 0.8, 0.15)), (end, 0))
    scuff = scrape(r, n, speed, 450, 1500, shape(r, 420, PLATE[:4], 0.02), 700)
    return layers(n, (footfall(r, n, 245, 0.07, 0.004, 950), 0.9), (scuff, 0.28))


@effect("step_teleport", 5, 0.18, -31)
def step_teleport(r, n, k):
    ring = [(note, 0.2, level * r.uniform(0.6, 1.2)) for note, level in ((C6, 0.8), (F6, 1.0), (A6, 0.5))]
    glass = strike(r, n, ring, 0.0011, 0.5, 0.0) + 0.35 * breath_tone(r, n, ((F6, 1.0),)) * kit.decay(n, 0.01, 0.16)
    return layers(n, (footfall(r, n, 240, 0.07, 0.004, 950), 0.9), (glass, 0.13))


@effect("step_cracked", 5, 0.17, -29)
def step_cracked(r, n, k):
    crunch = debris(r, n, 26, 0.002, 0.12, 480, 2300, 0.014, 0, 0.0008, 1.7)
    return layers(n, (footfall(r, n, 205, 0.065, 0.0042, 900), 0.8), (crunch, 0.55))


@effect("hop", 4, 0.18, -30)
def hop(r, n, k):
    cloth = moving_air(r, n, curve(n, (0, 380), (0.06, vary(r, 760, 0.12)), (0.17, 420)), 0.6, 0.5)
    return layers(
        n,
        (footfall(r, n, 205, 0.06, 0.005, 800), 0.65),
        (unit(cloth * curve(n, (0, 0.4), (0.045, 1), (0.16, 0))), 0.3),
        (debris(r, n, 7, 0.01, 0.09, 700, 2200, 0.012, 0), 0.1),
    )


@effect("land", 4, 0.22, -25)
def land(r, n, k):
    second = r.uniform(0.018, 0.032)
    feet = shape(r, vary(r, 190), PLATE[:5], 0.1, 0.9, 0.6)
    return layers(
        n,
        (strike(r, n, feet, 0.004, 0.7, 0.06), 0.8),
        (strike(r, n, shape(r, vary(r, 225), PLATE[:5], 0.08, 0.9, 0.9), 0.0038, 0.7), 0.5, second),
        (pack(r, n, 420, 0.09), 0.6),
        (thud(r, n, 135, 92, 0.015, 0.11, 0.005), 0.4),
        (tick(r, n, 900, 0.03, 0.5), 0.22),
        (debris(r, n, 8, 0.02, 0.13, 700, 2300, 0.012, 1), 0.08),
    )


@effect("land_hard", 2, 0.4, -20)
def land_hard(r, n, k):
    return layers(
        n,
        (strike(r, n, shape(r, vary(r, 165), PLATE, 0.15, 0.8, 0.55), 0.0028, 0.7, 0.08), 0.85),
        (strike(r, n, shape(r, vary(r, 205), PLATE[:5], 0.1, 0.9, 0.8), 0.0035, 0.7), 0.5, r.uniform(0.022, 0.034)),
        (pack(r, n, 380, 0.15), 0.8),
        (thud(r, n, 135, 72, 0.025, 0.2, 0.005), 0.65),
        (tick(r, n, 950, 0.035, 0.5), 0.3),
        (debris(r, n, 20, 0.03, 0.28, 520, 2300, 0.017, 2), 0.13),
    )


@effect("slide", 2, 0.5, -22)
def slide(r, n, k):
    speed = curve(n, (0, 0.75), (0.05, 1), (0.22, 0.7), (0.48, 0.05))
    speed = np.clip(speed * (1 + 0.13 * wander(r, n, 9)), 0, 1)
    rub = scrape(r, n, speed, 300, 1250, shape(r, vary(r, 260), PLATE, 0.035, 0.8, 0.5), 1000)
    under = moving_air(r, n, 130 + 110 * speed, 0.45, 0.4) * speed
    return layers(n, (rub, 0.8), (unit(under), 0.4), (tick(r, n, 700, 0.03, 0.5), 0.2))


@effect("fall_wind", 1, 3.0, -26, loop=True)
def fall_wind(r, n, k):
    gust, other = wander(r, n, 1.1), wander(r, n, 1.6)
    low = moving_air(r, n, 210 * 2 ** (0.25 * gust), 0.6, 0.18) * (1 + 0.16 * gust)
    rush = moving_air(r, n, 640 * 2 ** (0.3 * other), 0.65, 0.22) * (1 + 0.2 * other)
    # Air spilling past the ears comes in soft bumps, not as an even hiss.
    ears = moving_air(r, n, np.full(n, 110.0), 0.4, 0.5) * np.maximum(1 + 0.5 * wander(r, n, 7), 0)
    return 0.6 * unit(low) + 0.6 * unit(rush) + 0.4 * unit(ears)


# --- Building ----------------------------------------------------------------------


def slab(r, n, pitch, ring, touch):
    """A clay slab: a dense plate over a low, quickly damped thump."""
    plate = strike(r, n, shape(r, pitch, PLATE, ring, 0.7, 0.45), touch * 0.7, 0.5, 0.04)
    low = thud(r, n, pitch * 0.72, pitch * 0.52, 0.015, ring * 0.9, touch * 1.4)
    return unit(0.85 * plate + 0.4 * pack(r, n, pitch * 2.4, ring * 0.7) + 0.35 * low)


@effect("build_floor", 4, 0.3, -21)
def build_floor(r, n, k):
    # One edge touches, then the slab drops the last bit and sits. The second is lower and fuller.
    seat = r.uniform(0.034, 0.044)
    return layers(
        n,
        (tick(r, n, 1500, 0.01), 0.16),
        (slab(r, n, vary(r, 265), 0.07, 0.0018), 0.5),
        (slab(r, n, vary(r, 188), 0.16, 0.003), 1.0, seat),
        (tick(r, n, 800, 0.02, 0.5), 0.18, seat),
        (debris(r, n, 5, seat + 0.03, 0.14, 800, 2200, 0.012, 1), 0.05),
    )


@effect("build_ramp", 4, 0.34, -21)
def build_ramp(r, n, k):
    seat = r.uniform(0.084, 0.1)
    speed = curve(n, (0.004, 0.35), (0.035, 0.85), (seat, 0.3), (seat + 0.012, 0))
    drag = scrape(r, n, speed, 420, 1300, shape(r, 330, PLATE[:5], 0.025), 800)
    return layers(
        n,
        (slab(r, n, vary(r, 310), 0.06, 0.0018), 0.5),
        (drag, 0.3),
        (slab(r, n, vary(r, 226), 0.14, 0.0028), 1.0, seat),
        (tick(r, n, 950, 0.02, 0.5), 0.18, seat),
    )


@effect("build_no", 2, 0.16, -28)
def build_no(r, n, k):
    dead = strike(r, n, shape(r, vary(r, 170), LUMP[:4], 0.05, 1.1, 1.0), 0.005, 0.8)
    return layers(n, (dead, 0.9), (dead, 0.35, vary(r, 0.052, 0.1)), (tick(r, n, 600, 0.018, 0.5), 0.2))


def fracture(r, n, count, start, span, level_low=450, high=2400):
    """Clay giving way: a run of tiny sharp snaps, thick at first."""
    return debris(r, n, count, start, span, level_low, high, 0.022, 0, 0.0005, 2.0)


@effect("crack", 4, 0.32, -19)
def crack(r, n, k):
    return layers(
        n,
        (tick(r, n, 1800, 0.016), 0.45),
        (slab(r, n, vary(r, 215), 0.12, 0.0018), 0.9),
        (strike(r, n, shape(r, vary(r, 620), POT, 0.05, 0.6, 0.4), 0.0008), 0.4, r.uniform(0.006, 0.012)),
        (fracture(r, n, 26, 0.004, 0.13), 0.75),
        (debris(r, n, 7, 0.1, 0.16, 800, 2600, 0.014, 1), 0.08),
    )


@effect("break", 4, 0.8, -16)
def break_(r, n, k):
    chunks = debris(r, n, 14, 0.07, 0.42, 190, 760, 0.085, 3, 0.0016, 1.5)
    return layers(
        n,
        (tick(r, n, 1500, 0.02), 0.35),
        (slab(r, n, vary(r, 176), 0.17, 0.002), 1.0),
        (strike(r, n, shape(r, vary(r, 470), POT, 0.09, 0.6, 0.4), 0.0008), 0.45, 0.005),
        (fracture(r, n, 26, 0.003, 0.13), 0.65),
        (chunks, 0.5),
        (debris(r, n, 50, 0.05, 0.6, 850, 3200, 0.017, 2, early=1.7), 0.2),
    )


# --- Teleporters --------------------------------------------------------------------


def glass(r, n, notes, ring):
    """Tuned, but struck softly and partly breathed, like a rubbed bowl."""
    struck = strike(r, n, [(f, ring * (notes[0][0] / f) ** 0.5, a) for f, a in notes], 0.0025, 0.5, 0.0)
    return unit(0.6 * struck + 0.55 * breath_tone(r, n, notes) * kit.decay(n, 0.05, ring * 1.1))


@effect("teleport_place", 2, 0.5, -22, tail=0.45)
def teleport_place(r, n, k):
    notes = ((F4, 0.7), (C5, 1.0), (F5, 0.8), (A5, 0.45), (F6, 0.3))
    return layers(
        n,
        (slab(r, n, vary(r, 240), 0.11, 0.0024), 0.9),
        (slab(r, n, vary(r, 290), 0.07, 0.002), 0.4, vary(r, 0.05, 0.1)),
        (glass(r, n, notes, 0.6), 0.28, 0.03),
    )


@effect("teleport_lift", 2, 0.4, -24, tail=0.45)
def teleport_lift(r, n, k):
    # The placing the other way round: the glow thins out first, then the pole comes free.
    glow = breath_tone(r, n, ((F4, 0.5), (C5, 1.0), (A5, 0.5), (C6, 0.35)))
    off = vary(r, 0.11, 0.08)
    speed = curve(n, (0, 0.5), (off * 0.7, 0.8), (off + 0.02, 0))
    drag = scrape(r, n, speed, 380, 1100, shape(r, 300, PLATE[:4], 0.02))
    return layers(
        n,
        (unit(glow * curve(n, (0, 0.6), (0.05, 1), (0.36, 0))), 0.4),
        (drag, 0.28),
        (slab(r, n, vary(r, 285), 0.08, 0.0024), 0.8, off),
    )


@effect("teleport_go", 3, 0.45, -19)
def teleport_go(r, n, k):
    at = vary(r, 0.13, 0.05)
    draw = moving_air(r, n, curve(n, (0, 700), (at, 2100), (0.4, 900)), 0.55, 0.2)
    draw = unit(draw * curve(n, (0, 0.28), (at * 0.95, 1), (at + 0.04, 0.22), (0.4, 0)))
    pluck = [(F3, 0.42, 1.0), (C4, 0.36, 0.55), (F4, 0.3, 0.5), (F4 * 2.76, 0.09, 0.25), (F6, 0.16, 0.16)]
    m = n - int(at * SR)
    bright = glass(r, m, ((F6, 1.0), (A6, 0.6), (C6, 0.7)), 0.28)
    return layers(
        n,
        (draw, 0.55),
        (strike(r, m, pluck, 0.0022, 0.5, 0.012), 0.85, at),
        (bright, 0.2, at),
        (tick(r, m, 1500, 0.016), 0.16, at),
        (thud(r, m, 110, 87.31, 0.012, 0.16), 0.3, at),
    )
