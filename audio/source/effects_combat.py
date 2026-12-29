"""Bats, fists, grenades and what they do to a clay person."""

import numpy as np

import sound_kit as kit
from effects_parts import (LUMP, PLATE, POT, WOOD, curve, debris, effect, layers, moving_air, pack, shape, strike,
                           thud, tick, unit, vary, wander)
from sound_kit import SR

TURN = 0.3491  # seconds the thrown bat takes for one turn


@effect("swing_light", 4, 0.22, -27)
def swing_light(r, n, k):
    top = vary(r, 0.055, 0.15)
    air = moving_air(r, n, curve(n, (0, 480), (top, vary(r, 1050, 0.12)), (0.2, 420)), 0.55)
    low = moving_air(r, n, curve(n, (0, 190), (top, 330), (0.2, 170)), 0.45)
    env = curve(n, (0, 0.35), (top, 1), (top + 0.06, 0.35), (0.2, 0))
    return layers(n, (unit(air * env**1.3), 0.8), (unit(low * env), 0.55))


@effect("swing_heavy", 4, 0.4, -24)
def swing_heavy(r, n, k):
    top = vary(r, 0.09, 0.1)
    air = moving_air(r, n, curve(n, (0, 230), (top, vary(r, 620, 0.12)), (0.36, 190)), 0.6)
    weight = moving_air(r, n, curve(n, (0, 95), (top, vary(r, 170, 0.1)), (0.36, 85)), 0.4)
    env = curve(n, (0, 0.45), (top, 1), (top + 0.1, 0.42), (0.37, 0))
    # The barrel follows the hands, so the low part peaks a touch later than the hiss.
    late = curve(n, (0, 0.5), (top + 0.025, 1), (top + 0.14, 0.45), (0.38, 0))
    return layers(n, (unit(air * env**1.4), 0.75), (unit(weight * late), 0.75))


@effect("swing_fist", 3, 0.18, -30)
def swing_fist(r, n, k):
    top = vary(r, 0.045, 0.15)
    air = moving_air(r, n, curve(n, (0, 380), (top, vary(r, 720, 0.12)), (0.16, 300)), 0.6, 0.35)
    return air * curve(n, (0, 0.4), (top, 1), (top + 0.05, 0.3), (0.165, 0))


@effect("hit_light", 4, 0.3, -17)
def hit_light(r, n, k):
    knock = strike(r, n, shape(r, vary(r, 590, 0.08), WOOD, 0.08, 0.5, 0.45), 0.0009)
    clay = strike(r, n, shape(r, vary(r, 225, 0.08), LUMP, 0.17, 0.7, 0.35), 0.002, 0.6, 0.08)
    return layers(
        n,
        (tick(r, n, 1900, 0.016), 0.5),
        (knock, 0.75),
        (clay, 0.75),
        (pack(r, n, 560, 0.17), 0.75),
        (thud(r, n, 170, 108, 0.018, 0.16, 0.003), 0.6),
        (debris(r, n, 7, 0.05, 0.16, 900, 2600, 0.014, 1), 0.06),
    )


@effect("hit_heavy", 4, 0.5, -15)
def hit_heavy(r, n, k):
    knock = strike(r, n, shape(r, vary(r, 375, 0.08), WOOD, 0.12, 0.5, 0.4), 0.0011)
    clay = strike(r, n, shape(r, vary(r, 152, 0.08), LUMP, 0.3, 0.7, 0.3), 0.0024, 0.7, 0.12, 0.02)
    crunch = debris(r, n, 9, 0.002, 0.045, 380, 1500, 0.022, 0)
    return layers(
        n,
        (tick(r, n, 1300, 0.024), 0.5),
        (knock, 0.7),
        (clay, 0.8),
        (pack(r, n, 400, 0.34), 1.0),
        (crunch, 0.5),
        (thud(r, n, 150, 68, 0.03, 0.36, 0.004), 0.9),
        (debris(r, n, 16, 0.09, 0.36, 500, 2200, 0.02, 2, early=1.6), 0.09),
    )


@effect("hit_fist", 3, 0.22, -19)
def hit_fist(r, n, k):
    flesh = strike(r, n, shape(r, vary(r, 200, 0.08), LUMP, 0.1, 0.9, 0.5), 0.0032, 0.9, 0.1)
    return layers(
        n, (tick(r, n, 850, 0.022, 0.5), 0.5), (flesh, 0.7), (pack(r, n, 430, 0.1), 0.8),
        (thud(r, n, 150, 96, 0.015, 0.11, 0.004), 0.45)
    )


@effect("hurt", 3, 0.35, -17, top=2600.0, clear=0.0)
def hurt(r, n, k):
    # Heard through your own head: little treble, and a soft pressure that lingers a moment.
    skull = strike(r, n, shape(r, vary(r, 165), LUMP, 0.2, 1.1, 0.7), 0.005, 0.7, 0.1)
    press = moving_air(r, n, curve(n, (0, 420), (0.12, 170), (0.35, 120)), 0.5) * kit.decay(n, 0.004, 0.3)
    return layers(
        n,
        (tick(r, n, 700, 0.025, 0.5), 0.4),
        (skull, 0.8),
        (pack(r, n, 300, 0.17), 0.7),
        (thud(r, n, 125, 74, 0.025, 0.22), 0.8),
        (unit(press), 0.35),
    )


@effect("knockout", 2, 0.9, -14)
def knockout(r, n, k):
    clay = strike(r, n, shape(r, vary(r, 158, 0.08), LUMP, 0.2, 0.7, 0.3), 0.0022, 0.7, 0.1, 0.02)
    shell = strike(r, n, shape(r, vary(r, 410), POT, 0.13, 0.7, 0.5), 0.001)
    return layers(
        n,
        (tick(r, n, 1400, 0.02), 0.4),
        (clay, 0.75),
        (shell, 0.6),
        (pack(r, n, 480, 0.2), 0.7),
        (thud(r, n, 150, 70, 0.03, 0.25), 0.75),
        (debris(r, n, 16, 0.004, 0.12, 420, 2000, 0.028, 0, 0.0006, 1.6), 0.8),
        (debris(r, n, 13, 0.09, 0.42, 210, 780, 0.07, 3, 0.0018, 1.5), 0.6),
        (debris(r, n, 55, 0.05, 0.62, 800, 3200, 0.018, 2, early=1.8), 0.32),
    )


@effect("throw", 3, 0.35, -23)
def throw(r, n, k):
    top = vary(r, 0.075, 0.12)
    air = moving_air(r, n, curve(n, (0, 360), (top, vary(r, 1150, 0.1)), (0.3, 420)), 0.6)
    sleeve = moving_air(r, n, np.full(n, 330.0), 0.6, 0.5) * curve(n, (0, 0.8), (0.05, 0.6), (0.14, 0))
    slip = strike(r, n, shape(r, vary(r, 300), LUMP, 0.05, 1.0, 0.8), 0.003, 0.8)
    env = curve(n, (0, 0.3), (top, 1), (top + 0.07, 0.35), (0.31, 0))
    return layers(n, (unit(air * env**1.4), 0.85), (unit(sleeve), 0.5), (slip, 0.3, top + 0.008))


@effect("charge", 1, 1.0, -34, tail=0.09)
def charge(r, n, k):
    # Fibres slip and grip: each slip is a tiny knock in the arm. They come faster and pitch up as it tightens,
    # then settle to an even strain, which is where the arm is held.
    out = np.zeros(n)
    at = 0.0
    while at < 0.98:
        pull = min(at / 0.8, 1.0) ** 0.8
        arm = shape(r, vary(r, 300 * (1 + 0.38 * pull), 0.02), (1.0, 1.83, 2.9, 4.3), 0.05, 0.7, 0.5, 0.015)
        kit.place(out, strike(r, int(0.07 * SR), arm, 0.0018, 0.8), at, (0.45 + 0.55 * pull) * r.uniform(0.45, 1.0))
        at += (1 / (17 + 38 * pull)) * r.uniform(0.6, 1.5)
    strain = moving_air(r, n, curve(n, (0, 260), (0.85, 520)), 0.5, 0.4) * curve(n, (0, 0.35), (0.8, 1.0))
    return layers(n, (unit(out), 0.8), (unit(strain), 0.4))


@effect("bat_whirl", 1, 4 * TURN, -26, loop=True)
def bat_whirl(r, n, k):
    # The thick end sweeps past once a turn and the handle, thinner and weaker, half a turn later.
    turn = 2 * np.pi * 4 * np.arange(n) / n
    barrel = np.exp(3.2 * (np.cos(turn) - 1))
    handle = np.exp(5.0 * (np.cos(turn - np.pi) - 1))
    uneven = 1 + 0.09 * wander(r, n, 2.5)
    low = moving_air(r, n, 150 + 110 * barrel, 0.45, 0.15) * (0.1 + barrel)
    air = moving_air(r, n, 330 + 380 * barrel + 330 * handle, 0.55, 0.2) * (0.12 + barrel + 0.4 * handle)
    return (0.6 * unit(low) + 0.75 * unit(air)) * uneven


@effect("bat_land", 3, 0.4, -20)
def bat_land(r, n, k):
    out = np.zeros(n)
    at, gap, level = 0.0, vary(r, 0.085, 0.15), 1.0
    pitch = vary(r, 390)
    for i in range(7):
        # Each bounce lands on another part of the bat, so the same wood answers differently.
        wood = strike(r, int(0.16 * SR), shape(r, pitch, (1.0, 1.72, 2.76, 4.1, 5.4), 0.09, 0.6, 0.35, 0.01), 0.0013)
        tile = strike(r, int(0.16 * SR), shape(r, vary(r, 205, 0.04), PLATE[:5], 0.08, 0.9, 0.8), 0.003)
        kit.place(out, 0.7 * wood + 0.6 * tile + 0.15 * tick(r, len(wood), 1500, 0.01), at, level)
        at += gap
        gap *= r.uniform(0.6, 0.8)
        level *= r.uniform(0.5, 0.75)
    return out


@effect("grenade_land", 3, 0.25, -23)
def grenade_land(r, n, k):
    out = np.zeros(n)
    at, gap, level = 0.0, vary(r, 0.075, 0.12), 1.0
    ball, tile = vary(r, 470), vary(r, 230)
    for _ in range(6):
        hit = strike(r, int(0.1 * SR), shape(r, ball, POT[:5], 0.055, 0.7, 0.6, 0.01), 0.0016)
        under = strike(r, int(0.1 * SR), shape(r, tile, PLATE[:4], 0.06, 0.9, 0.8), 0.003)
        kit.place(out, 0.75 * hit + 0.6 * under, at, level)
        at += gap
        gap *= r.uniform(0.5, 0.68)
        level *= r.uniform(0.42, 0.6)
    return out


@effect("smoke_pop", 2, 1.2, -18, tail=0.5)
def smoke_pop(r, n, k):
    cork = strike(r, n, shape(r, vary(r, 240), LUMP[:4], 0.07, 1.0, 0.8), 0.003, 0.8, 0.15)
    burst = moving_air(r, n, curve(n, (0, 900), (0.05, 750), (0.4, 330), (1.2, 210)), 0.75, 0.3)
    bloom = moving_air(r, n, curve(n, (0, 260), (0.25, 210), (1.2, 140)), 0.6, 0.35)
    env = kit.decay(n, 0.014, 0.55) + 0.16 * kit.decay(n, 0.09, 1.6)
    return layers(
        n,
        (cork, 0.5),
        (thud(r, n, 130, vary(r, 72), 0.03, 0.26, 0.006), 0.8),
        (unit(burst * env), 0.7),
        (unit(bloom * curve(n, (0, 0.2), (0.07, 1), (0.35, 0.45), (1.15, 0))), 0.55),
    )


@effect("smoke_end", 1, 0.7, -32, tail=0.4)
def smoke_end(r, n, k):
    thin = moving_air(r, n, curve(n, (0, 420), (0.6, 1500)), 0.55, 0.4)
    return thin * curve(n, (0, 0.5), (0.12, 1), (0.4, 0.35), (0.68, 0))


@effect("impulse", 3, 0.8, -14)
def impulse(r, n, k):
    # The push first, then the tile's plates let go one after another while the air runs outward over them.
    plates = np.zeros(n)
    at = 0.012
    for _ in range(7):
        plate = shape(r, vary(r, 330, 0.3), PLATE, 0.09, 0.7, 0.4)
        kit.place(plates, strike(r, int(0.15 * SR), plate, 0.001, 0.6), at, r.uniform(0.45, 1.0))
        at += r.exponential(0.014) + 0.006
    rush = moving_air(r, n, curve(n, (0, 260), (0.09, vary(r, 1000, 0.1)), (0.5, 330)), 0.75, 0.3)
    env = curve(n, (0, 0.25), (0.075, 1), (0.2, 0.4), (0.6, 0.04), (0.78, 0))
    return layers(
        n,
        (tick(r, n, 700, 0.03, 0.5), 0.35),
        (thud(r, n, 140, 62, 0.04, 0.34, 0.005), 1.0),
        (strike(r, n, shape(r, vary(r, 128), LUMP, 0.2, 0.9, 0.6), 0.004, 0.6, 0.1), 0.6),
        (unit(plates), 0.5),
        (unit(rush * env), 0.62),
        (debris(r, n, 22, 0.12, 0.5, 500, 2400, 0.022, 2, early=1.6), 0.1),
    )
