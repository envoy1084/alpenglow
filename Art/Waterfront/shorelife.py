"""Small things on the bank: signpost, flag, light mast, canoe rack, swing and fire pit."""

import numpy as np

from fittings import HEMP_LINE, ZINC, arc, bench as seat
from lettering import spot
from mesh import shift, spin, unit


def bench(m):
    seat(m)


def table(m):
    """A picnic table with two benches in one frame, 1.9 m long."""
    slat = (0.95, 0.8, 0.62)
    for i in range(5):
        m.board("Deck", 0, 0.74, -0.32 + i * 0.16, 1.9, 0.045, 0.148, slat)
    for side in (-1, 1):
        for i in range(2):
            m.board("Deck", 0, 0.45, side * (0.68 + i * 0.15), 1.9, 0.045, 0.14, slat)
        for x in (-0.68, 0.68):
            m.beam("Timber", (x, 0.0, side * 0.62), (x, 0.715, side * 0.24), 0.05, 0.1)
            m.box("Timber", x + 0.05, 0.38, 0, 0.05, 0.1, 1.66)
            m.box("Timber", x + 0.05, 0.67, 0, 0.05, 0.09, 0.78)


def signpost(m):
    """A Swiss hiking signpost: red steel tube, white place plate, four yellow arms and a rhombus."""
    m.tube("Paint", [[0, -0.4, 0], [0, 2.95, 0]], 0.03, 16, (0.55, 0.03, 0.025))
    m.lathe_at("Concrete", (0, 0, 0), [(0.16, -0.05), (0.16, 0.03), (0.12, 0.05), (0, 0.05)], 16)
    m.lathe_at("Paint", (0, 2.95, 0), [(0.033, -0.02), (0.033, 0.01), (0.02, 0.03), (0, 0.034)], 16, (0.05, 0.05, 0.05))
    for turn in (0, 180):
        with m.at(spin(turn)):
            m.box("Paint", 0, 2.78, 0.034, 0.34, 0.125, 0.003, bevel=0)
            m.sign(spot("place"), 0, 2.78, 0.0365, 0.33, 0.118)
    for index, (turn, y) in enumerate(((58, 2.60), (-128, 2.45), (12, 2.30), (-70, 2.15))):
        with m.at(spin(turn)):
            left, right, low, high = 0.03, 0.62, y - 0.065, y + 0.065
            outline = [[left, low], [right, low], [right + 0.075, y], [right, high], [left, high]]
            l, t, r, b = spot(f"arm{index}")
            for side, z in ((1, 0.036), (-1, 0.032)):
                points = np.column_stack([outline, np.full(5, z)])
                u = (points[:, 0] - left) / (right + 0.075 - left)
                u = u if side > 0 else 1 - u
                uv = np.column_stack([l + (r - l) * u, b + (t - b) * (points[:, 1] - low) / (high - low)])
                m.add("Signs", points, [[0, 0, side]] * 5, uv, [0, 1, 2, 0, 2, 4, 2, 3, 4])
            for x in (0.0,):
                for level in (-0.04, 0.04):
                    m.tube(ZINC, arc(0, y + level, 0, 0.036, 0, 360, 13, "xz"), 0.004, 6, closed=True)
    with m.at(shift(0, 1.55, 0.034)):
        l, t, r, b = spot("blaze")
        w, h = 0.085, 0.0425
        m.add("Signs", [[-w, 0, 0], [0, -h, 0], [w, 0, 0], [0, h, 0]], [[0, 0, 1]] * 4,
              [[l + 0.004, (t + b) / 2], [(l + r) / 2, b - 0.003], [r - 0.004, (t + b) / 2], [(l + r) / 2, t + 0.003]],
              [0, 1, 2, 0, 2, 3])


def cloth(m, x, y, size, seed=0.0):
    """A square flag filling in a light wind, hoisted along Y at x and flying along +X."""
    n = 6 if m.far else 26
    u, v = np.meshgrid(np.linspace(0, 1, n), np.linspace(0, 1, n))
    wave = 0.11 * size * u**0.8 * np.sin(u * 7.5 + v * 1.3 + seed) + 0.04 * size * u * np.sin(u * 15 - v * 3)
    droop = 0.18 * size * u**1.6
    points = np.stack([x + size * u * 0.93, y + size * (1 - v) - droop - 0.05 * size * u * v, wave], 2)
    l, t, r, b = spot("flag")
    m.grid("Signs", points, uv=np.stack([l + (r - l) * u, t + (b - t) * v], 2))


def flagpole(m):
    """Nine metres of white fibreglass with a 1.5 m Swiss flag."""
    m.lathe("Paint", [(0.062, 0), (0.055, 3), (0.042, 6.5), (0.03, 9)], 18, (0.95, 0.95, 0.95))
    m.ball("Paint", 0, 9.05, 0, 0.06, (0.75, 0.55, 0.12))
    m.lathe("Concrete", [(0.3, -0.2), (0.3, 0.05), (0.3, 0.05), (0.26, 0.09), (0, 0.09)], 20)
    cloth(m, 0.09, 7.35, 1.5)
    m.rope([[0.075, 1.2, 0], [0.06, 5, 0.01], [0.05, 8.9, 0]], 0.004)
    for y in (7.42, 8.85):
        m.tube(ZINC, [[0.03, y, 0], [0.1, y, 0]], 0.006, 6)


def storm_light(m):
    """The lake police's storm warning lamp on a 7 m mast. Part `Lamp` glows when a warning is out."""
    m.box("Concrete", 0, 0.05, 0, 0.8, 0.3, 0.8, bevel=0.02)
    m.lathe(ZINC, [(0.11, 0.2), (0.10, 2), (0.075, 6.6)], 18)
    m.lathe_at(ZINC, (0, 0.2, 0), [(0.19, 0), (0.19, 0.02), (0.19, 0.02), (0.11, 0.02)], 18)
    for k in range(4):
        m.bolt(0.15 * np.cos(k * np.pi / 2), 0.22, 0.15 * np.sin(k * np.pi / 2), 0.014)
    m.box("Paint", 0, 1.35, 0.17, 0.36, 0.55, 0.2, (0.55, 0.57, 0.57), 0.01)
    m.lathe_at("Paint", (0, 6.6, 0), [(0.13, 0), (0.17, 0.03), (0.17, 0.09), (0.15, 0.1), (0.15, 0.1), (0, 0.1)], 24, (0.1, 0.1, 0.1))
    with m.moving("Lamp", 0, 6.7, 0):
        y = np.linspace(0, 0.30, 13)
        # Fresnel rings.
        r = 0.135 + 0.008 * (np.arange(13) % 2)
        m.lathe_at("Paint", (0, 6.7, 0), np.column_stack([r, y]), 28, (0.95, 0.30, 0.02))
    m.lathe_at("Paint", (0, 7.0, 0), [(0.16, 0), (0.17, 0.02), (0.13, 0.07), (0.04, 0.10), (0.012, 0.12), (0.008, 0.5), (0, 0.5)], 24, (0.1, 0.1, 0.1))
    for k in range(3):
        a = k * 2.094
        m.tube(ZINC, [[0.165 * np.cos(a), 6.68, 0.165 * np.sin(a)], [0.165 * np.cos(a), 7.02, 0.165 * np.sin(a)]], 0.006, 6)
    # Solar panel looking south.
    with m.at(shift(0, 5.6, 0.32), spin(35, "x")):
        m.box("Window", 0, 0, 0, 0.6, 0.02, 0.45)
        m.box(ZINC, 0, -0.018, 0, 0.62, 0.02, 0.47)
    m.tube(ZINC, [[0, 5.5, 0], [0, 5.57, 0.3]], 0.02, 8)


def canoe(m, tint, length=4.9, half=0.42, deep=0.34):
    """An open canoe, right way up, ends along Z."""
    n, k = (9, 7) if m.far else (33, 17)
    s, t = np.meshgrid(np.linspace(-1, 1, n), np.linspace(-1, 1, k), indexing="ij")
    beam = half * (1 - np.abs(s) ** 2.6) ** 0.75
    sheer = deep + 0.20 * np.abs(s) ** 3.2
    a = t * np.pi / 2
    x = beam * np.sign(np.sin(a)) * np.abs(np.sin(a)) ** 0.62
    keel = 0.02 * s**2 + 0.06 * np.clip(np.abs(s) - 0.85, 0, 1) / 0.15
    y = sheer - (sheer - keel) * np.abs(np.cos(a)) ** 0.7
    z = s * length / 2 * (1 - 0.03 * (1 - y / sheer) * np.abs(s))
    hull = np.stack([x, y, z], 2)
    m.grid("Paint", hull, tint, scale=1.2)
    inner = hull * [0.97, 1, 0.985] + [0, 0.012, 0]
    m.grid("Paint", inner, np.array([0.5, 0.42, 0.3]), scale=1.2, flip=True)
    wood = (1.1, 0.75, 0.45)
    for edge in (0, -1):
        m.tube("Deck", hull[:, edge], 0.014, 6, wood, scale=2)
    for z_, wide in ((-1.35, 0.33), (1.55, 0.29), (0.1, 0.40)):
        m.box("Deck", 0, deep - 0.05, z_, 2 * wide, 0.018, 0.05 if z_ == 0.1 else 0.22, wood, board=1)


def canoe_rack(m):
    """Three tiers of canoes and touring kayaks on a timber rack, keels up."""
    grey = (1.0, 0.95, 0.9)
    for z in (-1.35, 1.35):
        for x in (-0.95, 0.95):
            m.box("Timber", x, 0.95, z, 0.1, 1.95, 0.1, grey)
            m.beam("Timber", (x, 0.05, z), (x, 0.05, z + (0.6 if z < 0 else -0.6)), 0.08, 0.1, grey)
        for y in (0.42, 1.10, 1.78):
            m.box("Timber", 0, y, z, 2.1, 0.09, 0.08, grey)
        m.beam("Timber", (-0.95, 0.5, z + 0.07), (0.95, 1.7, z + 0.07), 0.03, 0.1, grey)
    boats = [(-0.45, 0.47, (0.55, 0.05, 0.03)), (0.48, 0.47, (0.04, 0.17, 0.10)), (-0.45, 1.15, (0.75, 0.62, 0.45)),
             (0.48, 1.15, (0.55, 0.05, 0.03)), (0.0, 1.83, (0.04, 0.15, 0.32))]
    for x, y, tint in boats:
        with m.at(shift(x, y + 0.34, 0.1 * m.rng.normal()), spin(180, "z")):
            canoe(m, tint)
    for i in range(4):
        x = -0.75 + i * 0.12
        m.tube("Deck", [[x, 0.1, -1.52], [x + 0.03, 1.15, -1.43]], 0.015, 8, (1.1, 0.8, 0.5), scale=2)
        m.box("Deck", x - 0.004, 0.28, -1.505, 0.10, 0.5, 0.012, (1.1, 0.8, 0.5), board=i)
    m.solid(0, 1, 0, 2.2, 2, 5)


def swing(m):
    """A plank swing hung from a leaning trunk that reaches over the bank. The lake is along -Z."""
    t = np.linspace(0, 1, 16)
    trunk = np.stack([0.25 * np.sin(t * 3), 3.6 * np.sin(t * 1.35), 1.2 - 4.4 * t**1.35], 1)
    trunk[0, 1] = -0.5
    m.tube("Bark", trunk, 0.21 - 0.12 * t, 14, (0.9, 0.9, 0.9))
    for at, way, long in ((9, (0.8, 0.9, -0.1), 1.6), (12, (-0.8, 0.7, -0.5), 1.4), (14, (0.4, 0.8, -0.9), 1.3)):
        s = np.linspace(0, 1, 7)[:, None]
        branch = trunk[at] + np.array(way) * long * s + np.array([0, 0.2, 0]) * s**2
        m.tube("Bark", branch, 0.07 * (1 - 0.8 * s[:, 0]) + 0.008, 8, (0.9, 0.9, 0.9))
    top = trunk[11]
    with m.at(shift(top[0], top[1], top[2])):
        drop = top[1] - 0.52
        for x in (-0.27, 0.27):
            m.rope([[x, -0.02, 0], [x * 0.98, -drop * 0.5, 0.01], [x * 0.95, -drop, 0]], 0.012, HEMP_LINE)
            m.rope(arc(x, 0, 0, 0.145, 0, 360 * 2, 40, "zy") + np.linspace(0, 0.03, 40)[:, None] * [1, 0, 0], 0.012, HEMP_LINE)
            m.ball("Rope", x * 0.95, -drop - 0.035, 0, 0.028, HEMP_LINE, 10)
        m.box("Deck", 0, -drop, 0, 0.66, 0.035, 0.2, (1.05, 0.85, 0.65), board=1)


def fire_pit(m):
    """A ring of lake stones, charred logs and ash, split logs to sit on and a stack of firewood."""
    rng = m.rng
    for k in range(13):
        a = k * 2 * np.pi / 13 + rng.normal(0, 0.05)
        r = 0.56 + rng.normal(0, 0.02)
        stone(m, r * np.cos(a), 0.07, r * np.sin(a), rng.uniform(0.11, 0.16), rng)
    m.lathe_at("Concrete", (0, 0, 0), [(0.5, 0.0), (0.3, 0.035), (0, 0.05)], 20, (0.35, 0.34, 0.33))
    for k in range(6):
        a = k * 1.05 + rng.normal(0, 0.15)
        out = np.array([np.cos(a), 0, np.sin(a)])
        m.tube("Bark", [out * 0.42 + [0, 0.07, 0], out * 0.05 + [0, 0.27, 0]], [0.045, 0.035], 9, (0.10, 0.09, 0.085))
    for turn, far_ in ((20, 1.45), (140, 1.5), (255, 1.4)):
        with m.at(spin(turn), shift(0, 0.19, far_)):
            log(m, 1.5, 0.19)
    with m.at(shift(2.2, 0, 1.2), spin(65)):
        for row in range(5):
            for i in range(6 - row % 2):
                with m.at(shift(-0.42 + i * 0.165 + 0.08 * (row % 2), 0.08 + row * 0.14, rng.normal(0, 0.02)), spin(rng.uniform(0, 360), "z")):
                    split(m, 0.36, 0.085)


def stone(m, x, y, z, r, rng):
    a = rng.uniform(0, 6.28, (5, 2))
    n = 7 if m.far else 14
    u, v = np.meshgrid(np.linspace(0, 2 * np.pi, n), np.linspace(-np.pi / 2, np.pi / 2, n // 2 + 1))
    d = np.stack([np.cos(v) * np.cos(u), np.sin(v), np.cos(v) * np.sin(u)], 2)
    bump = 1 + sum(0.07 * np.sin(d @ unit(rng.standard_normal(3)) * (2 + k) + p) for k, (p, _) in enumerate(a))
    m.grid("Concrete", d * bump[..., None] * r * np.array([1.1, 0.75, 0.95]) + [x, y, z], np.array([0.62, 0.62, 0.6]) * rng.uniform(0.6, 1.1),
           scale=0.8, closed=True)


def log(m, length, r):
    """A round log lying along X with sawn ends."""
    t = np.linspace(0, 1, 5)
    path = np.stack([(t - 0.5) * length, 0.01 * np.sin(t * 5), 0 * t], 1)
    m.tube("Bark", path, r * (1 + 0.03 * np.sin(t * 9)), 16, caps=False)
    a = np.linspace(0, 2 * np.pi, 18)[:-1]
    for side in (-1, 1):
        m.disc("Ends", np.stack([np.full(17, side * length / 2), r * np.cos(a), r * np.sin(a)], 1), [side, 0, 0])


def split(m, length, r):
    """A quarter of a split log, along Z."""
    a = np.linspace(0, np.pi / 2, 5)
    arc_ = np.stack([r * 1.3 * np.cos(a), r * 1.3 * np.sin(a)], 1) - r * 0.5
    ring = np.vstack([arc_, [[-r * 0.5, -r * 0.5]]])
    for side in (-1, 1):
        m.disc("Ends", np.column_stack([ring, np.full(6, side * length / 2)]), [0, 0, side], (1.2, 1.1, 0.95), ring / r * 0.22 + 0.5)
    for skin, i, j in [("Bark", k, k + 1) for k in range(4)] + [("Deck", 4, 5), ("Deck", 5, 0)]:
        p, q = ring[i], ring[j]
        out = [q[1] - p[1], p[0] - q[0], 0]
        m.add(skin, [[*p, -length / 2], [*q, -length / 2], [*q, length / 2], [*p, length / 2]], [out] * 4,
              [[0, 0.02], [0, 0.1], [0.2, 0.1], [0.2, 0.02]], [0, 1, 2, 0, 2, 3], (1.3, 1.05, 0.75) if skin == "Deck" else (1, 1, 1))


def notice(m):
    """The bathing place's sign on a larch post."""
    m.box("Timber", 0, 0.9, 0, 0.1, 1.9, 0.1)
    m.box("Paint", 0, 1.55, 0.056, 0.52, 0.25, 0.012, (0.5, 0.5, 0.5))
    m.sign(spot("bathing"), 0, 1.55, 0.063, 0.5, 0.226)


