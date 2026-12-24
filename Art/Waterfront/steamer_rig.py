"""The steamer's wheels, boats, funnel, mast, rails and seats."""

import numpy as np

from fittings import arc
from hulls import Hull, curve
from lettering import spot
from mesh import shift, spin

WHITE, DARK, RED = (0.92, 0.93, 0.90), (0.03, 0.03, 0.033), (0.42, 0.035, 0.03)
# The game turns the parts of this name about their axle.
AXLE = 1.25


def paddle_wheel(m, sign, z):
    """Ten feathering floats on two rims, 3.9 m across."""
    with m.moving("Wheel", sign * 5.0, AXLE, z):
        radius = 1.72
        for x in (4.05, 5.95):
            with m.at(shift(sign * x, AXLE, z), spin(90)):
                for r in (radius, 0.85):
                    m.tube("Paint", arc(0, 0, 0, r, 0, 360, 41, "xy"), 0.055, 6, RED, closed=True)
                for i in range(10):
                    a = i * np.pi / 5
                    m.beam("Paint", (0.2 * np.cos(a), 0.2 * np.sin(a), 0), (radius * np.cos(a), radius * np.sin(a), 0), 0.03, 0.09, RED)
        m.tube("Paint", [[sign * 3.7, AXLE, z], [sign * 6.25, AXLE, z]], 0.17, 14, RED)
        for i in range(10):
            a = i * np.pi / 5
            # A float meets the water nearly upright, so it leans back from the spoke.
            with m.at(shift(sign * 5.0, AXLE + radius * np.sin(a), z + radius * np.cos(a)), spin(-np.degrees(a) + 12, "x")):
                m.box("Timber", 0, 0, 0, 2.3, 0.05, 0.62, (0.75, 0.16, 0.12))


def boat_in_davits(m, sign, z, deck):
    h = Hull(5.2, curve((-1, 0.04), (-0.6, 0.62), (0, 0.86), (0.6, 0.62), (1, 0.05)),
             curve((-1, 0.1), (-0.6, -0.3), (0.6, -0.3), (1, 0.1)), curve((-1, 0.42), (0, 0.22), (1, 0.42)), full=0.55)
    with m.at(shift(sign * 5.35, deck + 1.35, z)):
        h.shell(m, "Paint", WHITE, columns=30, rows=8)
        h.rim(m, "Deck", (.6, .32, .14), .043, .034, .96)
        h.transom(m, "Paint", WHITE)
        h.stem(m, "Paint", WHITE)
        if not m.far:
            h.rim(m, "Paint", DARK, .025, .033, .74)
            for side in (-1, 1):
                for s in np.linspace(-.77, .77, 10):
                    p = h.point(s, .93) * [side, 1, 1]
                    m.rope([p + [0, .07, 0], p + [side*.036, -.05, .054], p + [0, .07, .12]], .006)
        n = 9 if m.far else 40
        s, a = np.meshgrid(np.linspace(-1, 1, n), np.linspace(-1, 1, 15), indexing="ij")
        edge = h.point(s, np.full_like(s, 0.97))
        ridge = 0.45 * (1 - s**2) ** 0.6 + 0.04
        folds = 0.012 * np.sin(s * 40) * np.abs(a)
        cover = np.stack([(edge[..., 0] + .03) * a, edge[..., 1] + ridge * (1 - abs(a)**1.6)
                          - .08 * a**4 + folds, s * 2.63], 2)
        m.grid("Canvas", cover, (.9, .9, .86))
        if not m.far:
            for i in (10, n - 11):
                # Fit each gripe over the cover and under the bilge.
                path = cover[i] + np.stack([a[i] * .019, np.full(15, .021), np.zeros(15)], 1)
                bilge = h.point(s[i, 0], np.linspace(.91, 0, 15)) + [.041, -.021, 0]
                sling = np.vstack([path, bilge, bilge[::-1] * [-1, 1, 1], path[0]])
                m.tube("Canvas", sling, .027, 8, (.31, .21, .12), closed=True)
                for side in (-1, 1):
                    m.box("SteelZinc", side * path[-1, 0], path[-1, 1] + .043, path[-1, 2], .032, .087, .09)

    for end in (-1, 1):
        path = [[sign * 4.75, deck, z + end * 2.2], [sign * 4.75, deck + 1.7, z + end * 2.2]]
        path += [[sign * (5.15 - 0.4 * np.cos(a)), deck + 1.7 + 0.75 * np.sin(a), z + end * 2.2] for a in np.linspace(0.2, np.pi * 0.62, 9)]
        m.tube("Paint", path, 0.055, 9, WHITE)
        m.rope([path[-1], [sign * 5.35, deck + 1.75, z + end * 2.2]], 0.018, WHITE)


def funnel(m, z, base):
    with m.at(shift(0, base, z), spin(4, "x")):
        m.lathe("Paint", [(0.95, 0), (0.95, 0.35), (0.70, 0.55)], 28, WHITE)
        m.lathe("Paint", [(0.62, 0), (0.62, 7.3)], 32, DARK)
        for y in (1.6, 3.4, 5.2, 6.7):
            m.lathe("Paint", [(0.62, y), (0.655, y + 0.02), (0.655, y + 0.10), (0.62, y + 0.12)], 32, DARK)
        m.lathe("Paint", [(0.62, 7.3), (0.70, 7.34), (0.70, 7.5), (0.60, 7.52), (0.57, 7.4), (0.57, 6.2), (0, 6.2)], 32, DARK)
        m.tube("SteelZinc", [[0, 0.3, -0.75], [0, 5.6, -0.75]], 0.045, 8, (0.9, 0.6, 0.3))
        m.lathe_at("SteelZinc", (0, 5.6, -0.75), [(0.045, 0), (0.09, 0.05), (0.09, 0.3), (0, 0.38)], 12, (0.9, 0.6, 0.3))
    # The red ball shown to ferries, on its own staff beside the funnel.
    m.tube("Paint", [[0.9, base, z - 1.6], [0.9, base + 4.0, z - 1.6]], 0.03, 7, WHITE)
    m.ball("Paint", 0.9, base + 3.6, z - 1.6, 0.42, (0.62, 0.03, 0.02), 20)
    for x in (-1.2, 1.2):
        with m.at(shift(x, base - 0.05, z + 0.6)):
            path = [[0, 0, 0], [0, 0.9, 0], [0, 1.15, -0.06], [0, 1.28, -0.24], [0, 1.3, -0.42]]
            m.tube("Paint", path, [0.16, 0.16, 0.19, 0.25, 0.32], 16, WHITE)
    for sign in (-1, 1):
        for end in (-3.5, 4.5):
            m.tube("SteelZinc", [[0, base + 6.4, z + 0.4], [sign * 3.6, base - 0.1, z + end]], 0.012, 5)


def mast(m, z, deck):
    foot, head = np.array([0, deck, z]), np.array([0, 16.6, z + 1.15])
    m.tube("Paint", [foot, (foot + head) / 2, head], [0.13, 0.11, 0.05], 14, WHITE)
    at = lambda t: foot + (head - foot) * t  # noqa: E731
    m.ball("Paint", *at(0.80), 0.36, (0.02, 0.33, 0.10), 20)
    m.lathe_at("Paint", at(0.62) + [0, 0, -0.2], [(0.09, 0), (0.12, 0.05), (0.12, 0.25), (0, 0.32)], 12, DARK)
    for sign in (-1, 1):
        m.tube("SteelZinc", [at(0.93), [sign * 3.9, deck, z + 1.6]], 0.012, 5)
    m.tube("SteelZinc", [at(0.95), [0, 6.5, -27.5]], 0.012, 5)
    n = 24
    u, v = np.meshgrid(np.linspace(0, 1, n), np.linspace(0, 1, 5))
    m.grid("Paint", at(0.97) + np.stack([0.12 * np.sin(u * 7) * u, -0.55 * v * (1 - u * 0.35) - 0.12 * u, 0.1 + 1.4 * u], 2), (0.04, 0.24, 0.55))


def flag(m, top, side):
    """The square national flag, streaming aft in the ship's own wind."""
    u, v = np.meshgrid(np.linspace(0, 1, 6 if m.far else 48), np.linspace(0, 1, 4 if m.far else 20))
    wave = np.sin(u * 8.5 - v * 1.6) * 0.10 * u + np.sin(u * 15 + v * 3) * 0.015 * u
    # The staff leans, so the hoist follows it down.
    points = np.array(top) + np.stack([wave * side * 0.6, -v * side * 0.95 - u * side * 0.42 * (1 - 0.2 * v), u * side * 0.86 - v * side * 0.46], 2)
    left, high, right, low = spot("flag")
    m.grid("Signs", points, uv=np.stack([left + (right - left) * u, high + (low - high) * v], 2))


def railing(m, edge, base, a, b):
    """White rails all round the upper deck, with nets of thin bars."""
    z = np.linspace(a, b, 30 if m.far else 110)
    for sign in (-1, 1):
        x = sign * np.maximum(edge(z) - 0.02, 0)
        for high, r in ((1.0, 0.028), (0.72, 0.014), (0.46, 0.014), (0.2, 0.014)):
            if m.far and high in (0.46, 0.2):
                continue
            wood = high == 1.0
            m.tube("Deck" if wood else "Paint", np.stack([x, np.full_like(z, base + high), z], 1), r, 7, (0.9, 0.5, 0.28) if wood else WHITE, scale=2 if wood else None)
        for place in np.arange(a, b, 1.3 if not m.far else 2.6):
            px = sign * max(float(edge(place)) - 0.02, 0)
            m.tube("Paint", [[px, base, place], [px, base + 1.0, place]], 0.022, 6, WHITE)
            if not m.far:
                m.lathe_at("Paint", (px, base - .105, place), [(.057, 0), (.057, .13), (.034, .16), (.026, .26)], 12, WHITE)
                for height in (.20, .46, .72, .964):
                    m.lathe_at("SteelZinc", (px, base + height, place), [(.026, -.019), (.031, 0), (.026, .019)], 10)


def lifebuoy(m, x, y, z, side):
    """`side` 0 faces forward."""
    with m.at(shift(x, y, z), spin(side * 90)):
        ring = arc(0, 0, 0.02, 0.29, 0, 360, 33, "xy")
        m.tube("Paint", ring, 0.075, 10, WHITE, closed=True)
        if not m.far:
            for k in range(4):
                m.tube("Paint", arc(0, 0, 0.02, 0.29, k * 90 + 32, k * 90 + 58, 7, "xy"), 0.078, 10, (0.65, 0.05, 0.03), caps=False)


def bench_row(m, z, half, y):
    """Slatted double benches across the deck with a gangway in the middle."""
    if m.far or half < 0.6:
        return
    for sign in (-1, 1):
        wide = half - 0.4
        x = sign * (0.4 + wide / 2)
        for dz in (-0.26, -0.15, 0.15, 0.26):
            m.box("Deck", x, y + 0.42, z + dz, wide, 0.022, 0.09, (1.0, 0.6, 0.34), board=2)
        for dy in (0.62, 0.78):
            m.box("Deck", x, y + dy, z, wide, 0.09, 0.022, (1.0, 0.6, 0.34), board=5)
        for dx in (-wide / 2 + 0.12, wide / 2 - 0.12):
            m.box("Paint", x + dx, y + 0.21, z, 0.035, 0.42, 0.5, WHITE)
            m.box("Paint", x + dx, y + .606, z, .041, .44, .041, WHITE)
            m.box("Paint", x + dx, y + .39, z, .05, .045, .62, WHITE)
            for offset in (-.26, -.15, .15, .26):
                m.bolt(x + dx, y + .431, z + offset, .006, skin="SteelZinc")


def awning_frames(m, edge, deck, places):
    """Bare white hoops where the sun awning is stretched in high summer."""
    ridge = []
    for z in places:
        w = float(edge(z)) - 0.1
        for sign in (-1, 1):
            m.tube("Paint", [[sign * w, deck, z], [sign * w, deck + 2.15, z], [sign * w * 0.8, deck + 2.4, z], [0, deck + 2.75, z]], 0.024, 7, WHITE)
        ridge.append([0, deck + 2.75, z])
    m.tube("Paint", ridge, 0.022, 6, WHITE)
    for sign in (-1, 1):
        m.tube("Paint", [[sign * (float(edge(z)) - 0.1), deck + 2.15, z] for z in places], 0.022, 6, WHITE)
