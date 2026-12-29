"""Things taken in hand, the shop and the menus: fingertips, wood, clay and coins."""

import numpy as np

import sound_kit as kit
from effects_parts import (A4, A6, C4, C5, C7, COIN, D4, F4, F6, G4, LUMP, POT, WOOD, curve, effect, layers,
                           moving_air, scrape, shape, strike, thud, tick, unit, vary)
from sound_kit import SR


def tap(r, n, pitch, ring=0.05, touch=0.0025, skin=0.2):
    """A fingertip on a small wooden or clay thing."""
    body = strike(r, n, shape(r, pitch, (1.0, 1.9, 2.76, 4.2), ring, 0.8, 0.9), touch, 0.7, 0.02)
    return layers(n, (body, 0.9), (tick(r, n, 1100, 0.012, 0.5), skin))


def knock(r, n, note, ring=0.13, touch=0.0022):
    """A soft mallet on a wooden block tuned to the music."""
    wood = strike(r, n, shape(r, note, WOOD, ring, 0.9, 1.1), touch, 0.6, 0.015)
    box = strike(r, n, shape(r, note / 2, LUMP[:2], ring * 0.7, 0.9, 1.2), 0.004, 0.6)
    return unit(layers(n, (wood, 0.85), (box, 0.35), (tick(r, n, 1000, 0.014, 0.5), 0.14)))


def coin_ring(r, n, note, ring=0.13):
    """A thick, warm coin: held or lying on wood, so it only rings for a moment."""
    return strike(r, n, shape(r, note, COIN, ring, 0.6, 0.9, 0.01), 0.0005, 0.6, 0.0)


# --- Hands -------------------------------------------------------------------------


@effect("equip", 4, 0.2, -30)
def equip(r, n, k):
    grip = vary(r, 0.055, 0.15)
    cloth = moving_air(r, n, curve(n, (0, 450), (0.05, vary(r, 850, 0.1)), (0.17, 450)), 0.6, 0.5)
    return layers(
        n,
        (unit(cloth * curve(n, (0, 0.5), (0.03, 1), (0.13, 0))), 0.35),
        (tap(r, n, vary(r, 330), 0.05, 0.003), 0.4),
        (tap(r, n, vary(r, 270), 0.06, 0.0035, 0.3), 0.8, grip),
    )


@effect("equip_bat", 2, 0.45, -28)
def equip_bat(r, n, k):
    # Lets go with a tick, turns over once in the air, and slaps into the palm.
    air = moving_air(r, n, curve(n, (0, 420), (0.12, vary(r, 760, 0.1)), (0.24, 480)), 0.55)
    m = n - int(0.25 * SR)
    palm = strike(r, m, shape(r, vary(r, 200), LUMP, 0.08, 1.0, 0.8), 0.004, 0.9)
    wood = strike(r, m, shape(r, vary(r, 400), WOOD, 0.08, 0.7, 0.7), 0.002)
    return layers(
        n,
        (tap(r, n, vary(r, 420), 0.045, 0.002), 0.35),
        (unit(air * curve(n, (0, 0.3), (0.11, 1), (0.245, 0.15), (0.3, 0))), 0.3),
        (palm, 0.8, 0.25),
        (wood, 0.4, 0.25),
        (tick(r, m, 900, 0.02, 0.5), 0.35, 0.25),
    )


# --- Interface -----------------------------------------------------------------------


@effect("ui_hover", 3, 0.05, -40)
def ui_hover(r, n, k):
    return tap(r, n, (A4, C5, G4)[k], 0.028, r.uniform(0.0022, 0.0034), 0.25)


@effect("ui_press", 3, 0.1, -30)
def ui_press(r, n, k):
    # Down, and the lighter sound of the thing coming to rest.
    return layers(n,
                  (tap(r, n, vary(r, F4, 0.012), 0.055, r.uniform(0.002, 0.003)), 0.9),
                  (tap(r, n, (A4, G4, C5)[k], 0.035), 0.3, r.uniform(0.022, 0.034)))


@effect("ui_back", 1, 0.12, -31)
def ui_back(r, n, k):
    return layers(n, (tap(r, n, F4, 0.045), 0.45), (tap(r, n, C4, 0.06, 0.003), 0.9, 0.03))


@effect("ui_slider", 2, 0.03, -40)
def ui_slider(r, n, k):
    return tap(r, n, (C5, A4)[k], 0.018, 0.002, 0.25)


@effect("shop_open", 1, 0.35, -28)
def shop_open(r, n, k):
    # A wooden drawer: it slides, then meets its stop.
    run = scrape(r, n, curve(n, (0, 0.5), (0.05, 0.85), (0.13, 0)), 300, 900, shape(r, 280, WOOD, 0.03), 500)
    return layers(n, (knock(r, n, C4, 0.08), 0.45), (run, 0.25), (knock(r, n, F4, 0.16), 0.85, 0.12))


@effect("shop_close", 1, 0.3, -30)
def shop_close(r, n, k):
    run = scrape(r, n, curve(n, (0, 0.6), (0.03, 0.8), (0.1, 0)), 280, 800, shape(r, 260, WOOD, 0.03), 500)
    return layers(n, (knock(r, n, F4, 0.07), 0.4), (run, 0.25), (knock(r, n, C4, 0.13), 0.9, 0.09))


@effect("buy", 3, 0.35, -25)
def buy(r, n, k):
    # The edge lands, then the coin tips flat, rattling faster and faster.
    note = (A6, F6, C7)[k]
    out = np.zeros(n)
    at, gap, level = 0.0, vary(r, 0.07, 0.1), 1.0
    for _ in range(6):
        m = int(0.2 * SR)
        table = strike(r, m, shape(r, vary(r, D4, 0.015), WOOD, 0.09, 0.8, 0.9), 0.0025, 0.6)
        kit.place(out, 0.75 * table + 0.3 * coin_ring(r, m, note, 0.14) + 0.12 * tick(r, m, 1200, 0.012), at, level)
        at += gap
        gap *= r.uniform(0.55, 0.7)
        level *= r.uniform(0.45, 0.62)
    return out


@effect("refund", 2, 0.3, -27)
def refund(r, n, k):
    stop = vary(r, 0.15, 0.05)
    run = scrape(r, n, curve(n, (0, 0.6), (0.05, 0.9), (stop, 0.15), (stop + 0.01, 0)), 480, 1300,
                 shape(r, 340, WOOD, 0.025), 700)
    return layers(
        n,
        (run, 0.42),
        (tap(r, n, vary(r, D4, 0.015), 0.07), 0.8, stop),
        (coin_ring(r, n, (F6, A6)[k], 0.12), 0.26, stop),
        (coin_ring(r, n, (F6, A6)[k], 0.07), 0.12),
    )


@effect("coin", 4, 0.3, -31)
def coin(r, n, k):
    first, second = ((F6, A6), (A6, C7), (F6, C7), (A6, F6))[k]
    gap = r.uniform(0.045, 0.07)
    return layers(
        n,
        (coin_ring(r, n, first, 0.16), 0.55),
        (coin_ring(r, n, second, 0.16), 0.65, gap),
        (tap(r, n, vary(r, A4, 0.02), 0.05, 0.002), 0.6),
        (tap(r, n, vary(r, C5, 0.02), 0.05, 0.002), 0.6, gap),
    )


@effect("brick", 3, 0.2, -31)
def brick(r, n, k):
    pitch = (F4, D4, G4)[k]
    first = strike(r, n, shape(r, pitch * 1.2, POT, 0.05, 0.8, 0.7), 0.0016)
    sits = strike(r, n, shape(r, pitch, POT, 0.085, 0.8, 0.8), 0.0024)
    return layers(n, (first, 0.5), (sits, 0.9, r.uniform(0.026, 0.036)), (tick(r, n, 1200, 0.012), 0.15))


@effect("count", 1, 0.15, -29)
def count(r, n, k):
    return knock(r, n, C5, 0.09)


@effect("count_go", 1, 0.4, -24)
def count_go(r, n, k):
    full = unit(knock(r, n, F4, 0.22) + 0.6 * knock(r, n, A4, 0.18) + 0.6 * knock(r, n, C5, 0.16))
    low = thud(r, n, 110, 87.31, 0.01, 0.15)
    return layers(n, (knock(r, n, F4, 0.12), 0.6), (full, 1.0, 0.095), (low, 0.35, 0.095))


@effect("joined", 1, 0.5, -26)
def joined(r, n, k):
    return layers(n, (knock(r, n, C4, 0.2), 0.8), (knock(r, n, F4, 0.26), 0.9, 0.15))


@effect("left", 1, 0.5, -28)
def left(r, n, k):
    return layers(n, (knock(r, n, F4, 0.2), 0.85), (knock(r, n, C4, 0.26), 0.85, 0.16))
