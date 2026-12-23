"""Small craft, buoys and the bathing raft. Y = 0 is each one's own waterline."""

import numpy as np

from fittings import HEMP_LINE, ZINC, arc, cleat, coil, ladder, ring, sag
from hulls import Hull, curve
from jetties import planks
from lettering import spot
from mesh import shift, spin

WHITE, BLACK, VARNISH = (0.95, 0.95, 0.93), (0.035, 0.035, 0.04), (1.05, 0.52, 0.22)
BLUE_COVER = (0.035, 0.10, 0.36)


def outboard(m, z, y, size=1.0, tilt=0):
    """A clamped-on motor hanging behind the transom."""
    with m.at(shift(0, y, z), spin(tilt, "x"), shift(0, 0, 0.12)):
        s = size
        t = np.linspace(0, 1, 9)
        shape = np.stack([np.interp(t, [0, 0.15, 0.6, 0.9, 1], [0.13, 0.17, 0.17, 0.13, 0.02]), 0.06 + 0.42 * t], 1) * s
        a = np.linspace(0, 2 * np.pi, 21)
        points = np.stack(np.broadcast_arrays(shape[:, :1] * 0.95 * np.sign(np.cos(a)) * abs(np.cos(a)) ** 0.7, shape[:, 1:],
                                              shape[:, :1] * 1.35 * np.sign(np.sin(a)) * abs(np.sin(a)) ** 0.7), 2)
        m.grid("Paint", points, BLACK, closed=True)
        m.box("Paint", 0, 0.27 * s, 0, 0.335 * s, 0.03, 0.47 * s, (0.5, 0.5, 0.5))
        m.box("Paint", 0, -0.22 * s, 0.02, 0.11 * s, 0.62 * s, 0.17 * s, BLACK, 0.03)
        m.box("Paint", 0, -0.53 * s, 0.06, 0.22 * s, 0.016, 0.34 * s, BLACK)
        m.box("SteelZinc", 0, 0.03, -0.12, 0.2 * s, 0.24, 0.05, (0.4, 0.4, 0.4))


def fender(m, x, y, z, tint=(0.05, 0.12, 0.33)):
    with m.at(shift(x, y, z)):
        m.lathe("Paint", [(0, -0.25), (0.06, -0.235), (0.095, -0.17), (0.1, -0.1), (0.1, 0.1), (0.095, 0.17), (0.06, 0.235), (0.028, 0.26), (0.022, 0.3), (0, 0.3)], 14, WHITE)
        m.lathe("Paint", [(0.062, 0.232), (0.03, 0.262), (0.024, 0.302), (0, 0.304)], 14, tint)
        m.rope([[0, 0.29, 0], [-np.sign(x) * 0.03, 0.55, 0]], 0.005)


def motor_hull():
    return Hull(5.6, curve((-1, 0.03), (-0.85, 0.40), (-0.5, 0.86), (0, 1.04), (0.6, 1.04), (1, 0.97)),
                curve((-1, 0.10), (-0.8, -0.16), (-0.4, -0.29), (0.3, -0.30), (1, -0.24)),
                curve((-1, 0.92), (-0.4, 0.74), (0.3, 0.64), (1, 0.62)), full=0.62, flare=0.10)


def motorboat(m):
    """A 5.6 m runabout asleep under a blue cover, motor tilted, fenders out."""
    h = motor_hull()
    h.shell(m, "Paint", WHITE)
    for sign in (-1, 1):
        h.side(m, "Paint", (0.04, 0.09, 0.16), 0.0, 0.42, sign, 0.002)
        h.side(m, "Paint", (0.04, 0.10, 0.30), 0.80, 0.85, sign, 0.003, rows=2)
    h.rim(m, "Paint", (0.08, 0.08, 0.08), 0.045, 0.055, 0.96, 0.012)
    h.transom(m, "Paint", WHITE)
    # The cover: over a ridge pole, sinking between the bows, laced below the rail.
    n, k = (9, 9) if m.far else (90, 49)
    s, a = np.meshgrid(np.linspace(-1.005, 1.015, n), np.linspace(-1, 1, k), indexing="ij")
    c = np.clip(s, -1, 1)
    edge = h.point(c, np.full_like(c, 0.99))
    ridge = np.interp(c, [-1, -0.55, -0.2, 0.05, 0.6, 1], [0.05, 0.20, 0.62, 0.66, 0.42, 0.16])
    q = np.abs(a)
    skirt = np.clip((q - 0.86) / 0.14, 0, 1)
    across = np.minimum(q / 0.86, 1)
    pockets = 0.045 * np.sin((s + 1) * np.pi * 3.5) ** 2 * np.sin(across * np.pi)
    folds = 0.010 * np.sin(s * 34 + 5 * across) * across**2 + 0.006 * np.sin(s * 71 - a * 6)
    y = edge[..., 1] + ridge * (1 - across**1.35) - pockets + folds * (1 - skirt * 0.3) + 0.03 - 0.16 * skirt
    x = np.sign(a) * (edge[..., 0] * across**0.9 + 0.034 * np.clip(across * 4 - 3, 0, 1) + 0.012 * np.sin(s * 40) * skirt)
    m.grid("Canvas", np.stack([x, y, s * 2.8 - 0.02], 2), BLUE_COVER, flip=False)
    if not m.far:
        for sign in (-1, 1):
            t = np.linspace(-0.93, 0.98, 120)
            p = h.point(t, np.full(120, 0.90 + 0.035 * np.sign(np.sin(np.arange(120) * 0.8))))
            p[:, 0] = (p[:, 0] + 0.052) * sign
            m.rope(p, 0.0035, WHITE)
    outboard(m, 2.83, 0.55, 1.05, 32)
    for sign in (-1, 1):
        for place in (-0.25, 0.45):
            p = h.point(place, 0.9)
            fender(m, sign * (p[0] + 0.13), 0.33, p[2])
    bow = h.point(-0.86, 1.0)
    cleat(m, 0, bow[1] + 0.05, bow[2] + 0.02)
    ring_place = h.point(-0.99, 0.55)
    m.tube(ZINC, arc(0, ring_place[1], ring_place[2] - 0.05, 0.03, 0, 360, 13, "zy"), 0.006, 6, closed=True)
    for sign in (-1, 1):
        p = h.point(-0.55, 0.68)
        q_ = h.point(-0.45, 0.68)
        turn = np.degrees(np.arctan2((q_ - p)[0], (q_ - p)[2]))
        with m.at(shift(sign * (p[0] + 0.022), p[1] + 0.0, p[2]), spin(sign * (90 + turn)), spin(-13, "x")):
            m.sign(spot("number"), 0, 0, 0.0, 0.55, 0.144)


def dinghy(m):
    """A 4.8 m clinker sailing dinghy in varnish: spruce mast, tan sail furled on the boom, foredeck and thwarts."""
    h = Hull(4.8, curve((-1, 0.02), (-0.85, 0.27), (-0.5, 0.65), (0, 0.87), (0.5, 0.82), (1, 0.55)),
             curve((-1, 0.18), (-0.88, -0.10), (-0.4, -0.19), (0.3, -0.20), (1, -0.08)),
             curve((-1, 0.74), (-0.3, 0.52), (0.3, 0.46), (1, 0.55)), full=0.60)
    wood, light = VARNISH, (1.3, 0.8, 0.42)
    h.strakes(m, "Deck", wood, 9, within=(0.8, 0.45, 0.22))
    for sign in (-1, 1):
        h.side(m, "Paint", (0.09, 0.14, 0.12), 0.0, 0.50, sign, 0.0165)
    h.transom(m, "Deck", (0.7, 0.26, 0.11))
    h.rim(m, "Deck", light, 0.055, 0.04, 1.0, 0.004)
    h.rim(m, "Rope", WHITE, 0.025, 0.03, 0.96, 0.03, scale=0.1)
    h.deck(m, "Deck", light, -0.985, -0.42, 0.99, 0.05)
    m.box("Deck", 0, 0.575, -1.0, 1.35, 0.09, 0.025, wood, board=2)
    if not m.far:
        for s in np.linspace(-0.4, 0.94, 22):
            t = np.linspace(0.03, 0.97, 9)
            p = h.point(np.full(9, s), t) - [0.014, 0, 0]
            ribs = np.concatenate([(p * [-1, 1, 1])[::-1], p])
            m.tube("Deck", ribs, 0.011, 5, light, scale=2)
    m.box("Deck", 0, -0.13, -2.1 + 2.35, 0.75, 0.018, 2.9, (0.9, 0.6, 0.38), board=5)
    for z, y in ((-0.2, 0.30), (0.85, 0.30), (1.85, 0.36)):
        w = h.point(z / 2.4, 0.6)[0] * 2 + 0.02
        m.box("Deck", 0, y, z, w, 0.028, 0.24, light, board=1)
        for sign in (-1, 1):
            m.beam("Deck", (sign * (w / 2 - 0.05), y + 0.02, z), (sign * (w / 2 + 0.02), y + 0.15, z), 0.03, 0.05, wood, board=4)
    m.box("Deck", 0, 0.08, 0.05, 0.055, 0.45, 1.1, wood, board=3)
    # Spars and rigging.
    foot, head = np.array([0, -0.12, -1.02]), np.array([0, 5.95, -0.86])
    t = np.linspace(0, 1, 9)[:, None]
    m.tube("Deck", foot + (head - foot) * t, 0.036 - 0.016 * t[:, 0] ** 2, 14, light, scale=2)
    boom = np.array([[0, 0.98, -0.95], [0, 1.03, 1.95]])
    m.tube("Deck", boom, 0.024, 12, light, scale=2)
    n = 5 if m.far else 60
    s = np.linspace(0, 1, n)
    a = np.linspace(0, 2 * np.pi, 7 if m.far else 25)
    swell = (0.075 + 0.055 * np.sin(np.pi * s**0.7) + 0.012 * np.sin(s * 44))[:, None]
    crease = 1 + 0.10 * np.sin(a * 4 + s[:, None] * 9) + 0.05 * np.sin(a * 9 - s[:, None] * 21)
    roll = np.stack([swell * crease * np.cos(a) * 0.75, 1.10 + swell * crease * np.sin(a) * 0.9 + 0.05 * s[:, None], np.broadcast_to(-0.86 + 2.7 * s[:, None], (n, len(a)))], 2)
    m.grid("Canvas", roll, (0.62, 0.20, 0.10), closed=True)
    for i in range(0 if m.far else 6):
        z = -0.6 + i * 0.44
        m.rope(np.stack([0.128 * np.cos(np.linspace(0, 6.283, 17)), 1.085 + 0.155 * np.sin(np.linspace(0, 6.283, 17)), np.full(17, z)], 1), 0.005, WHITE, closed=True)
    hound = np.array([0, 5.0, -0.89])
    for sign in (-1, 1):
        chain = h.point(-0.33, 1.0) * [sign, 1, 1]
        m.tube(ZINC, [hound, chain], 0.0022, 5)
        m.box(ZINC, chain[0], chain[1] - 0.05, chain[2], 0.006, 0.16, 0.025)
    m.tube(ZINC, [hound, h.point(-0.99, 1.0)], 0.0022, 5)
    m.rope(sag((0, 5.8, -0.83), (0, 1.1, -0.90), 0.0), 0.004, WHITE)
    m.rope([[0, 1.0, 1.7], [0.05, 0.5, 2.2]], 0.005, WHITE)
    # Rudder lifted, tiller lashed amidships.
    m.box("Deck", 0, 0.38, 2.47, 0.028, 0.75, 0.26, wood, board=6)
    m.beam("Deck", (0, 0.68, 2.42), (0, 0.74, 1.45), 0.03, 0.035, light, board=0)
    coil(m, 0.3, 0.33, -0.2, 0.11, 4, 0.006, WHITE)


def fishing(m):
    """A lake fisher's 7.4 m aluminium boat: net roller, crates, a heap of gill net with its floats and a small console."""
    h = Hull(7.4, curve((-1, 0.32), (-0.9, 0.55), (-0.5, 0.95), (0, 1.06), (1, 1.02)),
             curve((-1, 0.36), (-0.75, -0.06), (-0.4, -0.20), (1, -0.20)),
             curve((-1, 0.86), (-0.3, 0.66), (1, 0.60)), full=0.36)
    grey = (0.95, 0.97, 1.0)
    h.shell(m, "SteelZinc", grey, within=(0.75, 0.76, 0.78))
    h.transom(m, "SteelZinc", grey)
    h.rim(m, "SteelZinc", grey, 0.09, 0.05, 1.0, 0.0)
    h.rim(m, "Paint", (0.05, 0.12, 0.30), 0.03, 0.09, 0.90, 0.012)
    m.box("SteelZinc", 0, 0.62, -3.66, 0.66, 0.5, 0.04, grey)
    m.box("SteelZinc", 0, -0.06, 0.35, 1.85, 0.02, 6.2, (0.6, 0.62, 0.62))
    if not m.far:
        for x in np.arange(-0.8, 0.81, 0.2):
            m.box("SteelZinc", x, -0.045, 0.35, 0.03, 0.012, 6.0, (0.6, 0.62, 0.62))
        for z in np.linspace(-2.4, 3.2, 8):
            w = h.point(z / 3.7, 0.7)[0]
            for sign in (-1, 1):
                m.box("SteelZinc", sign * (w - 0.03), 0.28, z, 0.05, 0.62, 0.05, (0.7, 0.7, 0.72))
    # Net roller over the bow.
    for side in (-0.42, 0.42):
        m.beam("SteelZinc", (side, 0.75, -3.2), (side, 1.16, -3.3), 0.04, 0.06)
    with m.at(shift(0, 1.16, -3.3), spin(90, "z")):
        m.lathe("Paint", [(0.02, -0.4), (0.13, -0.4), (0.13, -0.38), (0.07, -0.3), (0.06, 0), (0.07, 0.3), (0.13, 0.38), (0.13, 0.4), (0.02, 0.4)], 18, BLACK)
    # Nets: folded bights heaped in a tub, green twine with cork line and lead line over the top.
    with m.at(shift(0.12, -0.03, -1.45)):
        n = 9 if m.far else 48
        u, v = np.meshgrid(np.linspace(0, 2 * np.pi, n), np.linspace(0, 1, n // 2))
        rng = np.random.default_rng(4)
        heap = sum(np.sin(u * a + v * b + p) * w for a, b, p, w in zip((3, 5, 8, 13, 21), (7, 11, 5, 19, 27), rng.uniform(0, 6, 5), (0.05, 0.04, 0.035, 0.025, 0.018)))
        r = 0.62 * (1 - v**2.2) + heap * v * (1 - v) * 3
        m.grid("Rope", np.stack([r * np.cos(u), 0.46 * v**0.65 + heap * 0.8, r * np.sin(u) * 1.15], 2), (0.12, 0.42, 0.34), scale=0.13, closed=True)
        if not m.far:
            a = np.linspace(0, 9 * np.pi, 220)
            q = 0.50 - 0.012 * a
            line = np.stack([q * np.cos(a), 0.30 + 0.007 * a + 0.03 * np.sin(a * 3.3), q * np.sin(a) * 1.1], 1)
            m.rope(line, 0.006, (0.9, 0.9, 0.85))
            for p in line[4::9]:
                m.ball("Paint", *p, 0.032, (0.85, 0.30, 0.04), 8, 0.8)
    for i, (x, y, z, tint) in enumerate(((-0.55, 0.12, -0.1, (0.05, 0.16, 0.42)), (-0.55, 0.40, -0.1, (0.05, 0.16, 0.42)), (0.35, 0.12, 0.0, (0.5, 0.5, 0.48)))):
        with m.at(shift(x, y, z), spin(i * 4 - 3)):
            for side in (-1, 1):
                m.box("Paint", side * 0.29, 0, 0, 0.02, 0.26, 0.4, tint)
                m.box("Paint", 0, 0, side * 0.19, 0.6, 0.26, 0.02, tint)
            m.box("Paint", 0, -0.11, 0, 0.58, 0.02, 0.38, tint)
            m.box("Concrete", 0, 0.0, 0, 0.55, 0.12, 0.35, (1.5, 1.6, 1.7), 0.03)
    m.box("Paint", 0.55, 0.42, 1.5, 0.6, 0.95, 0.42, (0.8, 0.82, 0.82), 0.03)
    m.box("Window", 0.55, 1.02, 1.36, 0.56, 0.34, 0.012)
    with m.at(shift(0.55, 0.78, 1.74), spin(65, "x")):
        m.tube("Paint", arc(0, 0, 0, 0.15, 0, 360, 25, "xz"), 0.012, 8, BLACK, closed=True)
        for k in range(3):
            m.tube(ZINC, [[0, 0, 0], [0.14 * np.cos(k * 2.09), 0, 0.14 * np.sin(k * 2.09)]], 0.008, 6)
    m.box("Deck", -0.2, 0.34, 2.55, 1.6, 0.035, 0.32, board=2)
    m.lathe_at("Paint", (-0.6, -0.05, 1.7), [(0.0, 0), (0.13, 0), (0.15, 0.3), (0.155, 0.3), (0.135, 0.02), (0, 0.02)], 16, (0.5, 0.05, 0.03))
    outboard(m, 3.72, 0.52, 1.25)
    coil(m, -0.45, -0.04, -2.35, 0.2, 6, 0.009, HEMP_LINE)
    with m.at(shift(0, 0.66, 3.1)):
        m.tube(ZINC, [[0.9, 0, 0], [0.9, 1.6, 0]], 0.018, 8)
        m.ball("Paint", 0.9, 1.65, 0, 0.06, WHITE)


def raft(m):
    """The bathing raft: 3.6 m square of larch on drums, with a ladder and mooring eyes."""
    deck, half = 0.46, 1.8
    planks(m, -half, half, -half, half, deck, (-1.6, 0, 1.6), width=0.145, thick=0.038)
    for x in (-1.6, 0, 1.6):
        m.box("Timber", x, deck - 0.10, 0, 0.10, 0.13, 3.5, (0.7, 0.7, 0.7))
    for z in (-1.72, 1.72):
        m.box("Timber", 0, deck - 0.115, z, 3.6, 0.16, 0.07, (0.8, 0.8, 0.8))
    for x in (-0.8, 0.8):
        for z in (-1.2, 0, 1.2):
            with m.at(shift(x, 0.04, z), spin(90, "z")):
                m.lathe("Paint", [(0, -0.45), (0.27, -0.45), (0.29, -0.43), (0.285, -0.16), (0.3, -0.15), (0.3, -0.13), (0.285, -0.12), (0.285, 0.12), (0.3, 0.13), (0.3, 0.15), (0.285, 0.16), (0.29, 0.43), (0.27, 0.45), (0, 0.45)], 22, (0.04, 0.13, 0.33))
    with m.at(shift(0, 0, 1.76)):
        ladder(m, 0, 0.0, deck, -1.0)
    for x in (-1.5, 1.5):
        for z in (-1.5, 1.5):
            m.tube(ZINC, arc(x, deck + 0.015, z, 0.045, 0, 180, 9, "xy"), 0.007, 6)
    ring(m, 0.9, deck - 0.1, 1.75)


def buoy_yellow(m):
    """A 60 cm buoy that fences off the bathing water."""
    m.ball("Paint", 0, 0.12, 0, 0.30, (0.98, 0.62, 0.02), 32)
    m.tube("Paint", arc(0, 0.12, 0, 0.301, 0, 360, 41, "xz"), 0.009, 6, (0.9, 0.55, 0.02), closed=True)
    m.lathe_at("Paint", (0, 0.40, 0), [(0.06, 0), (0.05, 0.05), (0.05, 0.05), (0, 0.05)], 16, BLACK)
    m.tube(ZINC, arc(0, 0.45, 0, 0.04, 0, 180, 11, "xy"), 0.008, 8)
    m.lathe_at("Paint", (0, -0.24, 0), [(0, -0.05), (0.05, -0.04), (0.06, 0.05)], 12, BLACK)


def buoy_mooring(m):
    """A white mooring buoy with a blue band and a ring on top."""
    m.lathe("Paint", [(0, -0.30), (0.08, -0.29), (0.2, -0.16), (0.25, 0.0), (0.255, 0.07)], 28, WHITE)
    m.lathe("Paint", [(0.255, 0.07), (0.256, 0.10), (0.25, 0.16)], 28, (0.03, 0.10, 0.36))
    m.lathe("Paint", [(0.25, 0.16), (0.22, 0.25), (0.14, 0.32), (0.06, 0.345), (0, 0.35)], 28, WHITE)
    m.tube(ZINC, [[0, 0.33, 0], [0, 0.39, 0]], 0.012, 8)
    m.tube(ZINC, arc(0, 0.44, 0, 0.05, 0, 360, 21, "xy"), 0.009, 8, closed=True)


def mooring_line(drop):
    """One metre of line along -Z with its slack. The game stretches it between its ends."""
    def build(m):
        t = np.linspace(0, 1, 15)
        m.tube("Rope", np.stack([0 * t, -4 * drop * t * (1 - t), -t], 1), [0.008] * 15, 7, WHITE, scale=0.03, around=1, caps=False)
    return build


def mark(m):
    """No passage: a red and white board on a pile, off the bathing water."""
    m.pile(0, 0, 0.12, -6, 2.6)
    for turn in (0, 180):
        with m.at(spin(turn)):
            m.box("Paint", 0, 2.05, 0.15, 1.0, 1.0, 0.02, WHITE)
            for y in (1.72, 2.38):
                m.box("Paint", 0, y, 0.163, 1.0, 0.34, 0.006, (0.62, 0.02, 0.02), 0)
            m.box("Timber", 0, 2.05, 0.125, 0.12, 1.0, 0.04)


def tow_line(m):
    """A short tow line on the kayak's back deck: coiled, whipped, with a clip at the end. In the kayak's own axes."""
    floating = (0.95, 0.62, 0.03)
    a = np.linspace(0, 2 * np.pi * 5, 21 if m.far else 200)
    turn = np.floor(a / (2 * np.pi))
    r = 0.060 + 0.0035 * np.sin(a * 2.7 + turn)
    x, z = 0.055 * np.sign(np.cos(a)) * np.abs(np.cos(a)) ** 0.8 + 0.2 * (r - 0.06), 1.35 * r * np.sin(a)
    m.rope(np.stack([-0.04 + x * 1.1, 0.222 + turn * 0.0062 + 0.002 * np.sin(a * 5), 0.47 + z], 1), 0.0034, floating)
    for side in (-1, 1):
        with m.at(shift(-0.04 + side * 0.058, 0.234, 0.47), spin(90, "x")):
            m.lathe("Paint", [(0.017, -0.012), (0.0185, 0), (0.017, 0.012)], 14, BLACK)
    m.rope(sag((0.02, 0.232, 0.52), (0.105, 0.212, 0.42), 0.012), 0.0034, floating)
    clip = np.linspace(0, 2 * np.pi, 25)
    m.tube(ZINC, np.stack([0.125 + 0.016 * np.cos(clip), np.full(25, 0.210), 0.40 + 0.034 * np.sin(clip)], 1), 0.0038, 8, closed=True)
