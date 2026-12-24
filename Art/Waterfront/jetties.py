"""Jetties. Every model stands with its shore end at Z = 0 and runs out along -Z, Y = 0 at the lake."""

import numpy as np

import paddleboard
from fittings import ZINC, bollard, cleat, coil, ladder, ring, sag
from lettering import spot
from mesh import shift, spin

UNDER = (0.42, 0.42, 0.42)
BLUE, HEMP = (0.12, 0.25, 0.55), (0.9, 0.85, 0.72)


def planks(m, x0, x1, z0, z1, top, bearers, width=0.148, gap=0.012, thick=0.045, along="x"):
    """Boards across the walk between z0 and z1 (far to near), screwed to the bearers at the given places."""
    if m.far:
        centre = (x0 + x1) / 2, (z0 + z1) / 2
        size = abs(x0 - x1), abs(z0 - z1)
        (x, z), (w, d) = (centre, size) if along == "x" else (centre[::-1], size[::-1])
        m.box("Deck", x, top - thick / 2, z, w, thick, d, bevel=0)
        return
    at = min(z0, z1) + width / 2
    while at < max(z0, z1) - width / 3:
        wide = width + m.rng.normal(0, 0.003)
        left, right = x0 + m.rng.normal(0, 0.007), x1 + m.rng.normal(0, 0.007)
        shade = m.rng.choice([0.86, 1.0, 1.12]) * np.array([1.0, 0.99, 0.97])
        if along == "x":
            m.board("Deck", (left + right) / 2, top - thick / 2, at, right - left, thick, wide - gap, shade)
        else:
            m.board("Deck", at, top - thick / 2, (left + right) / 2, wide - gap, thick, right - left, shade)
        for b in bearers:
            for side in (-0.036, 0.036):
                spot_ = (b + m.rng.normal(0, 0.004), at + side) if along == "x" else (at + side, b)
                m.bolt(spot_[0], top - 0.001, spot_[1], 0.0052, skin=ZINC)
        at += width


def bent(m, z, xs, r, top, low, cap=0.9):
    """A row of piles with a pair of bolted cross beams under the deck."""
    for x in xs:
        m.pile(x, z, r, low, top)
        if not m.far and top > cap + 0.16:
            # Hot-dipped bands prevent the exposed ends splitting around their fasteners.
            m.lathe_at(ZINC, (x, top - 0.11, z), [(r * f, y) for f, y in
                       ((0.97, 0), (1.046, 0.004), (1.054, 0.043), (0.975, 0.046))], 34)
            for s in (-1, 1):
                m.bolt(x + s * r * 1.026, top - 0.087, z, 0.008, "x" if s > 0 else "-x", skin=ZINC)
    y = cap - 0.045 - 0.15 - 0.09
    for side in (-1, 1):
        m.box("Timber", (xs[0] + xs[-1]) / 2, y, z + side * (r + 0.035), xs[-1] - xs[0] + 0.5, 0.18, 0.07, UNDER)
        for x in xs:
            m.bolt(x, y, z + side * (r + 0.07), 0.014, "z" if side > 0 else "-z")


def iseltwald(m):
    """The T shaped wooden jetty west of the landing stage: a 2.1 m walk, 9.6 m long, and a 4.9 by 1.9 m head."""
    deck, r = 1.0, 0.105
    walk, head = (-0.05, -9.7), (-9.7, -11.6)
    for z in (-1.6, -4.3, -7.0, -9.35):
        bent(m, z, (-1.16, 1.16), r, deck + 0.42 + m.rng.uniform(-0.03, 0.06), -2.4 - (-z) * 0.1, deck)
    for z in (-9.95, -11.35):
        bent(m, z, (-2.32, 0.0, 2.32) if z < -11 else (-2.32, 2.32), r, deck + (0.38 if z < -11 else 0.42), -4.2, deck)
    for x in (-0.86, 0.0, 0.86):
        m.box("Timber", x, deck - 0.12, (walk[0] + head[1]) / 2, 0.10, 0.15, walk[0] - head[1] - 0.1, UNDER)
    for z in (-9.86, -10.6, -11.44):
        m.box("Timber", 0, deck - 0.12, z, 4.8, 0.15, 0.10, UNDER)
    planks(m, -1.04, 1.04, *walk, deck, (-0.86, 0.0, 0.86))
    planks(m, head[1], head[0], -2.46, 2.46, deck, (-9.86, -10.6, -11.44), along="z")
    # Diagonal braces between the piles, below the deck.
    for x in (-1.16, 1.16):
        for a, b in ((-1.6, -4.3), (-7.0, -4.3)):
            m.beam("Timber", (x * 1.13, deck - 0.30, a), (x * 1.13, 0.12, b), 0.05, 0.12, UNDER)
    m.solid(0, deck - 0.1, (walk[0] + walk[1]) / 2, 2.08, 0.25, 9.6)
    m.solid(0, deck - 0.1, (head[0] + head[1]) / 2, 4.9, 0.25, 1.9)
    ladder(m, 1.6, -9.68, deck, -1.1)
    for x in (-1.9, 1.75):
        cleat(m, x, deck, -11.42, 90, BLUE if x < 0 else None)
    coil(m, -1.55, deck, -11.05, 0.17, tint=BLUE)
    ring(m, 0.55, deck - 0.12, -11.385 - 0.115 + 0.0)
    # The gate post and its plate at the shore end.
    for x in (-1.0, 1.0):
        m.box("SteelZinc", x, deck + 0.55, -0.5, 0.06, 1.1, 0.06)
    with m.at(shift(-1.0, deck + 0.98, -0.46), spin(0)):
        m.box("SteelZinc", 0, 0, 0, 0.44, 0.21, 0.004)
        m.sign(spot("private"), 0, 0, 0.004, 0.42, 0.19)
    m.pile(-1.0, -0.12, 0.08, -1.0, deck + 0.02)
    m.pile(1.0, -0.12, 0.08, -1.0, deck + 0.02)


def rental(m):
    """The broad boat hire jetty in the bay: 17 by 4.5 m on tarred piles, with finger moorings and rubbing posts."""
    deck, half, end = 0.95, 2.25, -17.2
    for i, z in enumerate(np.linspace(-0.7, end + 0.45, 7)):
        bent(m, z, (-2.0, 0, 2.0), 0.12, deck - 0.05, -3.0 - 0.12 * i, deck)
    for x in (-2.0, -1.0, 0.0, 1.0, 2.0):
        m.box("Timber", x, deck - 0.12, end / 2, 0.10, 0.15, -end - 0.1, UNDER)
    planks(m, -half, half, 0, end, deck, (-2.0, -1.0, 0.0, 1.0, 2.0), width=0.195, thick=0.05)
    m.solid(0, deck - 0.1, end / 2, 2 * half, 0.25, -end)
    for x in (-half, half):
        m.box("Timber", x + np.sign(x) * 0.03, deck - 0.13, end / 2, 0.055, 0.17, -end, (0.7, 0.7, 0.7))
        m.box("Timber", x - np.sign(x) * 0.09, deck + 0.045, end / 2, 0.12, 0.09, -end - 0.2, (0.8, 0.8, 0.8))
        for z in np.arange(-1.4, end, -2.1):
            if m.rng.random() < 0.75:
                cleat(m, x - np.sign(x) * 0.24, deck, z, 0, (BLUE, HEMP)[m.rng.integers(0, 2)])
        for z in np.arange(-2.4, end, -4.2):
            m.pile(x + np.sign(x) * 0.17, z, 0.085, -3.4, deck + 0.75, (0.62, 0.6, 0.58))
    for x in (-1.5, 1.5):
        bollard(m, x, deck, end + 0.5, HEMP)
    with m.at(shift(0, 0, end), spin(180)):
        ladder(m, 0.6, 0.02, deck, -1.2)
    coil(m, 1.1, deck, -11.2, 0.2, 6, tint=HEMP)
    coil(m, -1.5, deck, -5.1, 0.16, 5, tint=BLUE)
    # Hire hut table: oars standing in a rack and a crate of lifejackets.
    with m.at(shift(-1.5, deck, -2.2)):
        for x in (-0.5, 0.5):
            m.box("Timber", x, 0.45, 0, 0.07, 0.9, 0.07, (0.9, 0.9, 0.9))
        m.box("Timber", 0, 0.82, 0, 1.15, 0.07, 0.05, (0.9, 0.9, 0.9))
        for i in range(6):
            x = -0.42 + i * 0.165
            m.tube("Deck", [[x, 0.02, -0.18], [x + 0.03, 1.72, 0.09]], 0.02, 8, (1.25, 1.0, 0.7), scale=2)
            m.box("Paint", x + 0.036, 1.98, 0.13, 0.13, 0.56, 0.016, ((0.6, 0.05, 0.04), (0.05, 0.16, 0.45))[i % 2])
    crate(m, 1.55, deck, -3.1)
    with m.at(shift(1.12, deck + .004, -8.0)):
        paddleboard.board(m)


def crate(m, x, y, z):
    with m.at(shift(x, y, z), spin(8)):
        for side in (-1, 1):
            for k in range(3):
                m.board("Deck", 0, 0.07 + k * 0.13, side * 0.29, 0.86, 0.115, 0.018, (1.0, 0.85, 0.65))
                m.board("Deck", side * 0.42, 0.07 + k * 0.13, 0, 0.018, 0.115, 0.56, (1.0, 0.85, 0.65))
            for t in (-1, 1):
                m.box("Deck", side * 0.40, 0.2, t * 0.265, 0.035, 0.4, 0.035, (0.9, 0.75, 0.55), board=1)
        for i in range(5):
            m.ball("Canvas", -0.28 + 0.14 * i, 0.32 + 0.05 * (i % 2), 0.09 * (-1) ** i, 0.17,
                   ((0.95, 0.25, 0.03), (0.95, 0.62, 0.05))[i % 2], 12, 0.6)


def pontoon(m):
    """A floating walkway on tanks, held by steel piles: 23.6 m out to a 10.6 m head, with fingers for boats."""
    deck, half = 0.42, 0.85

    def raft(length, turn, x, z, tanks):
        with m.at(shift(x, 0, z), spin(turn)):
            planks(m, -half, half, 0, -length, deck, (-0.7, 0, 0.7), width=0.145, thick=0.034)
            for side in (-half, half):
                m.box(ZINC, side, deck - 0.115, -length / 2, 0.06, 0.16, length, bevel=0.004)
            for k in range(tanks):
                z_ = -(k + 0.5) * length / tanks
                m.box("Concrete", 0, 0.02, z_, 1.5, 0.5, length / tanks * 0.62, (0.42, 0.44, 0.45), 0.03)
            m.solid(0, 0.1, -length / 2, 2 * half, 0.7, length)

    raft(11.8, 0, 0, -1.6, 4)
    raft(11.4, 0, 0, -13.6, 4)
    raft(10.6, 90, 5.3, -25.9, 4)
    # The gangway down from the shore.
    with m.at(shift(0, 0, 0.4), spin(-14, "x")):
        for side in (-0.55, 0.55):
            m.box(ZINC, side, deck + 0.50, -1.2, 0.05, 0.12, 3.0)
        planks(m, -0.55, 0.55, 0.2, -2.6, deck + 0.58, (-0.5, 0.5), width=0.145, thick=0.03)
    for x, z in ((1.05, -7.4), (-1.05, -13.4), (1.05, -19.6), (-4.7, -27.0), (4.7, -27.0)):
        m.tube(ZINC, [[x, -4, z], [x, 2.3, z]], 0.11, 18, scale=0.5)
        m.lathe_at("Paint", (x, 2.3, z), [(0.12, -0.03), (0.12, 0.02), (0.12, 0.02), (0, 0.13)], 18)
        for y in (0.33, 0.47):
            m.tube(ZINC, np.stack([x + 0.15 * np.cos(np.linspace(0, 6.283, 17)), np.full(17, y),
                                   z + 0.15 * np.sin(np.linspace(0, 6.283, 17))], 1), 0.02, 8, closed=True)
        m.solid(x, 0, z, 0.22, 4.4, 0.22)
    # Fingers and their cleats.
    for z in (-6.0, -10.2, -15.6, -19.8, -23.2):
        for side in (-1, 1):
            x = side * (half + 1.9)
            m.box(ZINC, x, deck - 0.08, z, 3.8, 0.10, 0.09, bevel=0.004)
            m.box("Deck", x, deck - 0.018, z, 3.8, 0.026, 0.24, board=3)
            m.lathe_at("Paint", (side * (half + 3.6), -0.1, z), [(0, -0.1), (0.2, -0.08), (0.24, 0), (0.24, 0.3), (0.2, 0.38), (0, 0.4)], 16, (0.9, 0.9, 0.9))
            m.solid(x, 0.2, z, 3.8, 0.3, 0.3)
            cleat(m, side * (half - 0.1), deck, z + 1.3, 0, (BLUE, HEMP)[m.rng.integers(0, 2)])
            m.rope(sag((side * (half - 0.1), deck + 0.03, z + 1.3), (side * (half + 0.8), 0.45, z + 1.9), 0.12), 0.007, HEMP)


def garden(m):
    """A private jetty off a garden wall: seven metres of boards on four pairs of piles, with a ladder and two cleats."""
    deck, half, long = 0.95, 0.62, 7.0
    for z in (-0.6, -2.7, -4.8, -6.8):
        bent(m, z, (-half, half), 0.085, deck + (0.5 if z < -4 else 0.04), -3.6, deck)
    for x in (-0.45, 0.45):
        m.box("Timber", x, deck - 0.12, 0.2 - long / 2, 0.09, 0.15, long + 0.4, UNDER)
    planks(m, -half, half, 0.4, -long, deck, (-0.45, 0.45))
    m.solid(0, deck - 0.1, -long / 2, 2 * half, 0.25, long)
    with m.at(shift(0.1, 0, -long - 0.03), spin(180)):
        ladder(m, 0, 0, deck, -0.9)
    cleat(m, -half + 0.12, deck, -3.6, 0, HEMP)
    cleat(m, half - 0.12, deck, -5.6, 0, BLUE)
