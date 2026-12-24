"""Timber boathouses over the water. The open end faces -Z at Z = 0 and the shore is at +Z."""

import numpy as np

from fittings import ZINC, arc, bench, cleat, coil, ladder, ring, sag
from jetties import HEMP, BLUE, UNDER, planks
from mesh import shift, spin
from roofs import boarded, gable

INSIDE = (0.30, 0.28, 0.26)
FRAME = (0.75, 0.68, 0.6)


def shell(m, half, depth, eave, ridge, deck, windows, low=0.25, posts=4, tint=(1, 1, 1)):
    """Posts on piles, plates, tie beams, boarded sides and a tiled roof. The front stays open."""
    for z in np.linspace(0.12, depth - 0.12, posts):
        for x in (-half + 0.1, half - 0.1):
            m.pile(x, z, 0.13, -3.2, deck - 0.1, cap=None)
            m.box("Timber", x, (deck + eave) / 2 - 0.05, z, 0.16, eave - deck + 0.1, 0.16, FRAME)
        m.box("Timber", 0, eave - 0.09, z, 2 * half - 0.05, 0.18, 0.14, INSIDE if z > 0.3 else FRAME)
        if z < 0.3:
            for side in (-1, 1):
                m.beam("Timber", (side * (half - 0.15), eave - 0.95, z), (side * (half - 0.85), eave - 0.14, z), 0.12, 0.12, FRAME)
        m.beam("Timber", (0, eave - 0.05, z), (0, ridge - 0.14, z), 0.14, 0.14, INSIDE if z > 0.3 else FRAME)
    for x in (-half + 0.1, half - 0.1):
        m.box("Timber", x, eave + 0.02, depth / 2, 0.16, 0.16, depth, FRAME)
        m.box("Timber", x, deck - 0.02, depth / 2, 0.2, 0.18, depth, FRAME)
    m.box("Timber", 0, ridge - 0.16, depth / 2, 0.14, 0.2, depth, INSIDE)
    gable(m, half, eave, ridge, 0, depth)
    if not m.far:
        for side in (-1, 1):
            x = side * (half - 0.1)
            for y in (eave - 0.19, deck + 0.16):
                m.box("Rust", x, y, 0.031, 0.17, 0.175, 0.019)
                for dx in (-0.044, 0.044):
                    m.bolt(x + dx, y, 0.021, 0.013, "-z", skin=ZINC)
        # A wire from the side post to a caged light on the front tie beam.
        m.rope(sag((-half + 0.1, eave - 0.09, 0.18), (0, eave - 0.09, 0.2), 0.13), 0.009, UNDER)
        with m.at(shift(0, eave - 0.34, 0.204)):
            m.lathe(ZINC, [(0.158, 0), (0.15, 0.019), (0.053, 0.085), (0.04, 0.205)], 24)
            m.lathe("Paint", [(0, -0.139), (0.051, -0.115), (0.066, -0.071), (0.064, 0)], 22, (1.23, 1.08, 0.74))
            for t in np.linspace(0, np.pi, 6, endpoint=False):
                m.tube(ZINC, [[r * np.cos(t), y, r * np.sin(t)] for r, y in
                       ((-0.081, 0), (-0.078, -0.118), (0, -0.159), (0.078, -0.118), (0.081, 0))], 0.004, 6)
    for side in (-1, 1):
        openings = [(z, y, w, h) for s, z, y, w, h in windows if s == side]
        for lining in ((False,) if m.far else (False, True)):
            start, end = (depth, 0) if (side > 0) != lining else (0, depth)
            x = side * (half - 0.02 if lining else half + 0.01)
            holes = [(abs(z - start) - w / 2, abs(z - start) + w / 2, y - h / 2, y + h / 2)
                     for z, y, w, h in openings if not m.far]
            boarded(m, (x, start), (x, end), low, eave + 0.05, tint=INSIDE if lining else tint,
                    holes=holes, battens=not lining)
        for z, y, w, h in openings:
            window(m, side * (half + 0.01), y, z, w, h, side * 90)
    slope = ridge - eave
    peak = lambda t: eave + slope * (1 - abs(2 * t - 1)) - 0.08  # noqa: E731
    boarded(m, (-half, depth + 0.01), (half, depth + 0.01), low, eave, peak, tint)
    # The front gable over the opening.
    boarded(m, (half, -0.02), (-half, -0.02), eave - 0.22, eave, peak, tint)
    if not m.far:
        boarded(m, (half, depth - 0.02), (-half, depth - 0.02), low, eave, peak, INSIDE, battens=False)
        bracing(m, half, depth, deck, eave)
    for side in (-1, 1):
        m.solid(side * half, 1.0, depth / 2, 0.24, 3.4, depth)
    m.solid(0, 1.0, depth, 2 * half, 3.4, 0.24)


def bracing(m, half, depth, deck, eave):
    """Rear ledgers take the tie bolts. A pair of diagonal braces carries the pull of the skid."""
    a, b = deck + 0.18, eave - 0.29
    for y in (a, b):
        m.box("Timber", 0, y, depth - 0.09, half * 2 - 0.3, 0.145, 0.11, FRAME)
    for s in (-1, 1):
        x = (half - 0.28) * s
        m.beam("Timber", (0.04 * s, a, depth - 0.2), (x, b, depth - 0.2), 0.108, 0.152, FRAME)
        for u, y in ((x, b), (0.056 * s, a)):
            m.box("Rust", u, y, depth - 0.284, 0.095, 0.099, 0.012)
            m.bolt(u, y, depth - 0.293, 0.019, "-z", skin=ZINC)
        with m.at(shift(x * 0.68, b - 0.04, depth - 0.21), spin(180)):
            ring(m, 0, 0, 0)


def doors(m, half, low, high, z, swing=(68, 105), tint=(1, 1, 1)):
    """Two leaves standing open over the water, ledged and braced, on strap hinges."""
    wide = half - 0.2
    for side, angle in zip((-1, 1), swing):
        with m.at(shift(side * (half - 0.16), 0, z), spin(side * angle)):
            count = 2 if m.far else round(wide / 0.18)
            for i in range(count):
                x = -side * (i + 0.5) * wide / count
                m.board("Siding", x, (low + high) / 2, 0, wide / count - 0.004, high - low, 0.026,
                        np.array(tint) * m.rng.uniform(0.85, 1.1), 0.3)
            for y in (low + 0.28, high - 0.28):
                m.box("Siding", -side * wide / 2, y, 0.03, wide - 0.06, 0.13, 0.03, tint, board=3)
                m.box("Rust", -side * wide * 0.36, y, -0.017, wide * 0.7, 0.045, 0.006, bevel=0.002)
                for k in range(4):
                    m.bolt(-side * wide * (0.08 + 0.18 * k), y, -0.02, 0.006, "-z")
            m.beam("Siding", (-side * 0.06, low + 0.34, 0.03), (-side * (wide - 0.06), high - 0.34, 0.03), 0.03, 0.12, tint, board=5)


def window(m, x, y, z, w, h, turn=0):
    """Two lights in a deep casing. One swings clear so the interior shows from the water."""
    paint = (0.75, 0.74, 0.7)
    with m.at(shift(x, y, z), spin(turn)):
        if m.far:
            m.box("Window", 0, 0, 0.032, w, h, 0.01, bevel=0)
            return
        for side in (-1, 1):
            m.box("Paint", side * w / 2, 0, -0.016, 0.072, h + 0.076, 0.15, paint)
            m.box("Paint", 0, side * h / 2, -0.016, w - 0.07, 0.072, 0.15, paint)
            width = w / 2 - 0.038
            with m.at(shift(side * width, 0, 0.047), spin(46 if side == 1 else 0)):
                mid = -side * width / 2
                m.box("Window", mid, 0, -0.009, width - 0.022, h - 0.089, 0.005, bevel=0)
                for k in (-1, 1):
                    m.box("Paint", mid + k * (width / 2 - 0.012), 0, 0, 0.024, h - 0.073, 0.034, paint)
                    m.box("Paint", mid, k * (h / 2 - 0.049), 0, width - 0.047, 0.025, 0.034, paint)
                    y0 = k * h * 0.31
                    m.tube(ZINC, [[0, y0 - 0.031, 0.02], [0, y0 + 0.031, 0.02]], 0.006, 8)
                m.box("Paint", mid, 0, 0, width - 0.047, 0.018, 0.02, paint)
        m.box("Siding", 0, -h / 2 - 0.058, 0.024, w + 0.2, 0.044, 0.25, board=2)
        m.box(ZINC, 0, h / 2 + 0.043, 0.053, w + 0.156, 0.009, 0.106)


def gear(m, half, depth, deck, z=None):
    """What hangs in every boathouse: oars on pegs, lines, fenders and a lamp."""
    if m.far:
        return
    for at in (1.11, 3.18):
        m.box("Timber", half - 0.056, 1.67, at, 0.089, 0.62, 0.105, FRAME)
        for y in (1.525, 1.655, 1.785):
            m.tube(ZINC, [[half - inset, y + rise, at] for inset, rise in ((0.02, 0), (0.196, 0), (0.196, 0.063))], 0.011)
    for i in range(3):
        y = 1.55 + i * 0.13
        m.tube("Deck", [[half - 0.14, y, 1.0], [half - 0.14, y + 0.02, 3.3]], 0.022, 8, (0.45, 0.33, 0.22), scale=2)
        m.box("Paint", half - 0.14, y + 0.03, 3.55, 0.018, 0.14, 0.55, (0.25, 0.03, 0.02))
    for i in range(2):
        m.rope(arc(-half + 0.12, 1.45, 1.1 + i * 0.5, 0.17, 0, 360 * 3, 60, "zy") + np.linspace(0, 0.05, 60)[:, None] * [1, 0, 0],
               0.008, (0.4, 0.36, 0.3))
    for at in (1.1, 1.6, 2.4, 2.75):
        m.tube(ZINC, [[-half + d, 1.603, at] for d in (0.012, 0.224)], 0.014)
        m.bolt(-half + 0.215, 1.603, at, 0.019, "x")
    for i in range(2):
        with m.at(shift(-half + 0.2, 1.3, 2.4 + i * 0.35)):
            m.lathe("Paint", [(0, -0.27), (0.07, -0.25), (0.1, -0.18), (0.1, 0.18), (0.07, 0.25), (0.03, 0.29), (0, 0.3)], 14, (0.05, 0.1, 0.25))


def village(m):
    """The low boathouse beside the slip at Iseltwald: 4.2 by 7.5 m on a stone footing, brown boards, open front."""
    deck = 0.55
    shell(m, 2.1, 7.5, 2.35, 3.75, deck, [(1, 4.24, 1.55, 0.7, 0.55)], tint=(0.8, 0.74, 0.7))
    planks(m, -2.0, -1.25, 0.1, 7.3, deck, (-1.9, -1.35))
    planks(m, 1.25, 2.0, 0.1, 7.3, deck, (1.35, 1.9))
    for side in (-1, 1):
        m.solid(side * 1.65, 0.45, 3.7, 0.8, 0.25, 7.3)
        # Footing walls under the sides.
        m.box("Wall", side * 2.02, -0.86, 3.9, 0.34, 2.6, 7.2, bevel=0.02)
    m.box("Wall", 0, -0.86, 7.4, 4.4, 2.6, 0.4, bevel=0.02)
    gear(m, 2.1, 7.5, deck)
    cleat(m, -1.36, deck, 1.2, 0, BLUE)
    cleat(m, 1.36, deck, 4.2, 0, HEMP)


def slip(m):
    """A larger shed with doors standing open and a skid of greased rails: 5.4 by 9 m, on piles."""
    deck = 0.62
    windows = [(1, 3.87, 1.75, 0.8, 0.62), (1, 6.0, 1.75, 0.8, 0.62), (-1, 5.23, 1.75, 0.8, 0.62)]
    shell(m, 2.7, 9.0, 2.75, 4.65, deck, windows, posts=5)
    doors(m, 2.7, 0.30, 2.5, -0.06)
    planks(m, -2.6, -1.55, 0.1, 8.9, deck, (-2.5, -1.65))
    planks(m, 1.55, 2.6, 0.1, 8.9, deck, (1.65, 2.5))
    planks(m, -1.55, 1.55, 7.2, 8.9, deck, (-1.4, 0, 1.4))
    for side in (-1, 1):
        m.solid(side * 2.1, 0.5, 4.5, 1.1, 0.25, 9)
    for x in (-0.55, 0.55):
        m.beam("Timber", (x, -1.1, 0.4), (x, 0.55, 7.4), 0.12, 0.16, INSIDE)
    gear(m, 2.7, 9.0, deck)
    # A loft hatch in the gable, and a walk along the side to a small deck.
    with m.at(shift(0, 3.45, -0.05), spin(180)):
        m.box("Siding", 0, 0, 0, 0.8, 0.85, 0.03, (0.75, 0.7, 0.66), board=6)
        for y in (-0.28, 0.28):
            m.box("Rust", -0.1, y, 0.02, 0.6, 0.04, 0.006)
    planks(m, -4.0, -2.8, 0.4, 8.9, deck, (-3.9, -2.9))
    for z in (0.6, 3.4, 6.2, 8.8):
        m.pile(-3.95, z, 0.1, -3.2, deck + 0.5)
        m.box("Timber", -3.4, deck - 0.15, z, 1.3, 0.16, 0.09, UNDER)
    for x in (-3.9, -2.9):
        m.box("Timber", x, deck - 0.1, 4.6, 0.09, 0.12, 8.5, UNDER)
    m.solid(-3.4, 0.5, 4.6, 1.2, 0.25, 8.6)
    m.rope(sag((-3.95, deck + 0.42, 0.6), (-3.95, deck + 0.42, 3.4), 0.16), 0.011, HEMP)
    m.rope(sag((-3.95, deck + 0.42, 3.4), (-3.95, deck + 0.42, 6.2), 0.2), 0.011, HEMP)
    ring(m, 1.9, 0.52, -0.1)
    with m.at(shift(-3.4, 0, 0.4), spin(180)):
        ladder(m, 0, 0, deck, -1.0)
    with m.at(shift(-3.45, deck, 6.9), spin(90)):
        bench(m, wide=1.4)


def bank(m):
    """An old weekend boathouse under trees: 3.6 by 6 m, silver boards, a sagging porch and one leaf left of its doors."""
    deck = 0.5
    silver = (1.35, 1.38, 1.4)
    shell(m, 1.8, 6.0, 2.15, 3.45, deck, [(1, 4.12, 1.45, 0.55, 0.5)], posts=3, tint=silver)
    doors(m, 1.8, 0.28, 1.95, -0.06, (20, 118), silver)
    planks(m, -1.7, -1.0, 0.1, 5.9, deck, (-1.6, -1.1))
    m.solid(-1.35, 0.4, 3, 0.8, 0.25, 5.9)
    planks(m, 1.9, 3.2, 0.6, 5.8, deck, (2.0, 3.1), width=0.17)
    for z in (0.75, 3.2, 5.6):
        m.pile(3.1, z, 0.09, -2.6, deck + (0.75 if z < 4 else 0.02))
        m.box("Timber", 2.55, deck - 0.15, z, 1.4, 0.16, 0.08, UNDER)
    m.solid(2.55, 0.4, 3.2, 1.3, 0.25, 5.2)
    gear(m, 1.8, 6.0, deck)
    coil(m, 2.3, deck, 1.2, 0.17, tint=HEMP)
