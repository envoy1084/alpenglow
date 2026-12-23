"""Chandlery and joinery that several waterfront models share."""

import numpy as np

from mesh import shift, spin

ZINC, RUST = "SteelZinc", "Rust"
IRON = (0.32, 0.32, 0.34)
HEMP_LINE = (0.9, 0.85, 0.72)


def arc(x, y, z, r, start, end, count=9, plane="xy"):
    a = np.radians(np.linspace(start, end, count))
    i, j = "xyz".index(plane[0]), "xyz".index(plane[1])
    points = np.tile(np.array([x, y, z], float), (count, 1))
    points[:, i] += r * np.cos(a)
    points[:, j] += r * np.sin(a)
    return points


def sag(a, b, drop, count=12):
    """A slack line from a to b."""
    t = np.linspace(0, 1, count)[:, None]
    path = np.asarray(a, float) * (1 - t) + np.asarray(b, float) * t
    path[:, 1] -= 4 * drop * (t * (1 - t))[:, 0]
    return path


def cleat(m, x, y, z, turn=0, rope=None):
    """A horn cleat 22 cm long, with a hitched line when a colour is given."""
    with m.at(shift(x, y, z), spin(turn)):
        m.box("SteelZinc", 0, 0.006, 0, 0.055, 0.012, 0.13, IRON, 0.003)
        for end in (-0.03, 0.03):
            m.tube("SteelZinc", [[0, 0.01, end], [0, 0.05, end]], 0.012, 8, IRON)
        s = np.linspace(-1, 1, 9)
        m.tube("SteelZinc", np.stack([0 * s, 0.056 + 0.012 * s**2, 0.11 * s], 1), 0.013 - 0.005 * s**2, 8, IRON)
        if rope and not m.far:
            t = np.linspace(0, 1, 60)
            turns = np.stack([0.026 * np.sin(t * 6 * np.pi), 0.026 + 0.028 * t + 0.006 * np.cos(t * 12 * np.pi),
                              0.062 * np.sin(t * 12 * np.pi + 0.5)], 1)
            m.rope(turns, 0.007, rope)


def coil(m, x, y, z, r, turns=5, thick=0.008, tint=(1, 1, 1)):
    """A line flaked down in a spiral with its tail."""
    if m.far:
        return m.tube("Rope", arc(x, y + thick, z, r * 0.75, 0, 360, 9, "xz"), r * 0.25, 4, tint, scale=0.1)
    a = np.linspace(0, turns * 2 * np.pi, turns * 18)
    q = r * (0.35 + 0.65 * a / a[-1]) * (1 + 0.03 * np.sin(a * 2.3))
    path = np.stack([x + q * np.cos(a), y + thick * (1 + 0.25 * np.sin(a * 3.1)), z + q * np.sin(a)], 1)
    m.rope(path, thick, tint)


def bollard(m, x, y, z, rope=None):
    """Cast iron, 45 cm high."""
    m_ = [(0.15, 0), (0.15, 0.02), (0.15, 0.02), (0.10, 0.035), (0.085, 0.07), (0.075, 0.30), (0.085, 0.34), (0.12, 0.37),
          (0.125, 0.40), (0.11, 0.43), (0.06, 0.45), (0, 0.455)]
    with m.at(shift(x, y, z)):
        m.lathe("Rust", m_, 20, (0.55, 0.55, 0.6))
        for k in range(4):
            m.bolt(0.125 * np.cos(k * np.pi / 2 + 0.8), 0.02, 0.125 * np.sin(k * np.pi / 2 + 0.8))
        if rope:
            for k in range(3):
                m.rope(arc(0, 0.13 + k * 0.026, 0, 0.093, 0, 360, 9 if m.far else 25, "xz"), 0.012, rope, closed=True)


def ring(m, x, y, z, r=0.085):
    """A mooring ring hanging from its eye on a wall that faces +Z."""
    m.box("Rust", x, y, z + 0.006, 0.09, 0.09, 0.012, bevel=0.003)
    m.tube("Rust", arc(x, y, z + 0.02, 0.026, -90, 90, 7, "zy"), 0.009, 6)
    m.tube("Rust", arc(x, y - r + 0.012, z + 0.047, r, 0, 360, 13 if m.far else 25, "xy"), 0.0095, 8, closed=True)


def ladder(m, x, z, top, bottom, wide=0.42, skin=ZINC, hoops=0.75):
    """Steel swimming ladder on a deck edge that faces +Z. The rails bow over the deck."""
    for side in (-wide / 2, wide / 2):
        bow = arc(x + side, top + hoops - 0.16, z - 0.10, 0.16, 180, 0, 9, "zy")
        rail = np.vstack([[[x + side, top - 0.02, z - 0.26]], bow, [[x + side, bottom, z + 0.06]]])
        m.tube(skin, rail, 0.0185, 10)
        m.box(skin, x + side, top + 0.004, z - 0.26, 0.09, 0.008, 0.09, bevel=0.002)
    for y in np.arange(bottom + 0.08, top - 0.05, 0.27):
        m.box(skin, x, y, z + 0.06, wide - 0.03, 0.022, 0.075, bevel=0.005)


def railing(m, a, b, high=1.05, posts=1.5, tint=(1, 1, 1), skin=ZINC, rails=(0.35, 0.7), radius=0.021):
    """Tube railing from a to b, standing on their height."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    length = np.linalg.norm(b - a)
    count = max(1, round(length / posts))
    for i in range(count + 1):
        p = a + (b - a) * i / count
        m.tube(skin, [p, p + [0, high, 0]], radius, 10, tint, caps=False)
        if not m.far:
            m.lathe_at(skin, p, [(0.055, 0), (0.055, 0.008), (0.055, 0.008), (radius, 0.008)], 12, tint)
    up = np.array([0, 1, 0])
    m.tube(skin, [a + up * high, b + up * high], radius * 1.15, 10, tint)
    for level in rails:
        m.tube(skin, [a + up * level, b + up * level], radius * 0.62, 8, tint, caps=False)


def lifebuoy(m, x, y, z, r=0.36):
    """Facing +Z, with a grab line and four bands."""
    for k in range(8):
        a = arc(x, y, z, r - 0.075, k * 45 - 22.5 + (10 if k % 2 else -10), k * 45 + 22.5 + (-10 if k % 2 else 10), 7)
        m.tube("Paint", a, 0.062, 12, (0.80, 0.10, 0.03) if k % 2 == 0 else (0.95, 0.94, 0.9), caps=False)
    if not m.far:
        for k in range(4):
            a = arc(x, y, z + 0.02, r + 0.012 - 0.0, k * 90 + 2, k * 90 + 88, 9)
            a[:, 2] += 0.02 * np.sin(np.linspace(0, np.pi, 9))
            m.rope(a, 0.005)


def bench(m, seat=0.45, wide=1.8):
    """Two cast legs and larch slats. The sitter looks along -Z."""
    slat = (0.75, 0.62, 0.48)
    for x in (-wide / 2 + 0.28, wide / 2 - 0.28):
        m.beam("Paint", (x, 0, -0.17), (x, seat - 0.03, -0.20), 0.045, 0.05, (0.05, 0.06, 0.06))
        m.beam("Paint", (x, 0, 0.24), (x, seat - 0.03, 0.17), 0.045, 0.05, (0.05, 0.06, 0.06))
        m.beam("Paint", (x, seat - 0.045, -0.24), (x, seat - 0.065, 0.22), 0.045, 0.05, (0.05, 0.06, 0.06))
        m.beam("Paint", (x, seat - 0.05, 0.20), (x, seat + 0.42, 0.36), 0.045, 0.045, (0.05, 0.06, 0.06))
    for i in range(4):
        z = -0.20 + i * 0.118
        m.board("Deck", 0, seat - i * 0.006, z, wide, 0.034, 0.104, slat)
        for x in (-wide / 2 + 0.28, wide / 2 - 0.28):
            m.bolt(x, seat - i * 0.006 + 0.017, z, 0.006, skin=ZINC)
    for i in range(3):
        with m.at(shift(0, seat + 0.13 + i * 0.125, 0.205 + i * 0.043), spin(-19, "x")):
            m.board("Deck", 0, 0, 0, wide, 0.104, 0.03, slat)
