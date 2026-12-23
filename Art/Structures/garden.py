"""What people keep around their houses: hedges, fences, vegetable beds, a clothes dryer, chairs under a parasol."""

import numpy as np

from mesh import swatch

HEDGE, FENCE_WOOD, ZINC = swatch("3E5A26"), (1.0, 0.92, 0.82), (0.6, 0.62, 0.62)
CLOTH = [(0.95, 0.95, 0.93), (0.35, 0.5, 0.75), (0.75, 0.25, 0.22), (0.9, 0.82, 0.55), (0.18, 0.2, 0.26)]
HEDGE_SKIN = (0.40, 0.36, 0.36)
FLOWERS = [swatch("B3241F"), swatch("D9A21B"), swatch("C05A8C"), swatch("E9E4DA"), swatch("6E4C9A")]


def bulge(points):
    """How far a clipped hedge swells or sinks at a place, in metres. Neighbouring lengths agree at their ends."""
    x, y, z = np.moveaxis(points, -1, 0)
    waves = [(0.055, 1.9, 0.7, 1.4, 0.0), (0.035, 4.3, 2.9, -3.7, 1.7), (0.022, 8.9, 7.1, 8.3, 4.1)]
    return sum(a * np.sin(p * x + q * y + r * z + s) * np.cos(r * x - p * y + q * z) for a, p, q, r, s in waves)


def hedge(spot, length, rise=0.0, high=1.2, wide=0.62):
    """Clipped beech or thuja from the spot to its right, climbing by `rise`. Its shoulders are round, it swells
    here and there, and loose leaves stand out of it all over."""
    ring = np.array([(0.42, -0.3), (0.46, 0.15), (0.5, 0.5), (0.47, 0.8), (0.36, 0.95), (0.15, 1.0)])
    ring = np.concatenate([ring, ring[::-1] * [-1, 1]]) * [wide, high]
    steps = max(1, round(length / (0.25 if spot.near else 1.0)))
    along = np.linspace(0, length, steps + 1)
    rings = np.stack([np.stack([np.full(len(ring), x), ring[:, 1] + rise * x / length, -ring[:, 0]], 1) for x in along])
    out = np.stack([np.zeros(len(ring)), ring[:, 1] / high * 0.6, -ring[:, 0] / wide * 2], 1)
    rings += bulge(spot.world(rings))[..., None] * out * (ring[:, 1:] > 0)
    around = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(ring, axis=0), axis=1))])
    uv = np.stack(np.broadcast_arrays(along[:, None], around), -1)
    spot.loft("Built_Hedge", rings, uv=uv, tint=HEDGE_SKIN)
    for x, end in ((0, rings[0]), (length, rings[-1])):
        middle = end.mean(0)
        fan = np.stack([np.broadcast_to(middle, end[:-1].shape), end[:-1], end[1:], end[1:]], 1)
        spot.quads("Built_Hedge", fan if x else fan[:, [0, 2, 1, 1]], fan[..., [2, 1]], tint=HEDGE_SKIN)
    if not spot.near:
        return
    random, count = spot.random, int(length * 520)
    i, t = random.uniform(0, steps, count), random.uniform(0.6, len(ring) - 1.6, count)
    a, b = i.astype(int), t.astype(int)
    u, v = (i - a)[:, None], (t - b)[:, None]
    points = (rings[a, b] * (1 - u) + rings[a + 1, b] * u) * (1 - v) + (rings[a, b + 1] * (1 - u) + rings[a + 1, b + 1] * u) * v
    spot.leaves(points + random.normal(0, 0.022, (count, 3)), 0.03, HEDGE)


def picket_fence(spot, length, tint=FENCE_WOOD):
    for y in (0.28, 0.78):
        spot.box("Built_GreyBoard", (0, y, 0), (length, y + 0.07, 0.035), tint=tint)
    for x in np.arange(0, length + 0.1, 2.0):
        spot.box("Built_GreyBoard", (x - 0.045, -0.3, 0.035), (x + 0.045, 0.95, 0.12), tint=tint, grime=0.5)
    for x in np.arange(0.06, length, 0.125) if spot.near else ():
        spot.box("Built_GreyBoard", (x, 0.08, -0.02), (x + 0.075, 1.0 + spot.random.normal(0, 0.008), 0.0), "+w", tint=np.array(tint) * spot.random.uniform(0.8, 1.15))


def rail_fence(spot, length):
    """Split posts with two round rails, as around the meadows."""
    for x in np.arange(0, length + 0.1, 2.2):
        spot.tube("Built_Beam", [[x, -0.3, 0], [x, 1.05, 0]], 0.06, 7, tint=(0.8, 0.75, 0.7), moss=0.3)
    for y in (0.45, 0.88):
        spot.tube("Built_Beam", [[-0.1, y, 0.06], [length + 0.1, y + 0.02, 0.06]], 0.042, 6, tint=(0.95, 0.9, 0.82))


def wire_fence(spot, length):
    """Green posts and a knee-high mesh."""
    for x in np.arange(0, length + 0.1, 2.5):
        spot.tube("Built_Metal", [[x, -0.2, 0], [x, 1.05, 0]], 0.021, 6, tint=(0.05, 0.14, 0.08))
    for y in np.arange(0.1, 1.05, 0.15) if spot.near else (0.55, 1.0):
        spot.box("Built_Metal", (0, y - 0.003, -0.003), (length, y + 0.003, 0.003), tint=(0.08, 0.17, 0.1))


FENCES = {"hedge": hedge, "picket": picket_fence, "rail": rail_fence, "wire": wire_fence}


def vegetable_bed(spot, wide=2.4, deep=3.6):
    """Raised soil in a board frame: rows of lettuce, leeks and beans on canes."""
    if not spot.near:
        return
    random = spot.random
    spot.box("Built_Board", (-wide / 2, -0.1, -deep / 2), (wide / 2, 0.2, deep / 2), tint=(0.8, 0.75, 0.7), grime=0.5)
    spot.box("Built_Limestone", (-wide / 2 + 0.05, 0.1, -deep / 2 + 0.05), (wide / 2 - 0.05, 0.215, deep / 2 - 0.05), tint=(0.13, 0.09, 0.06))
    for row, z in enumerate(np.arange(-deep / 2 + 0.35, deep / 2 - 0.2, 0.42)):
        kind = random.integers(3)
        for x in np.arange(-wide / 2 + 0.25, wide / 2 - 0.15, 0.32):
            n, size, high = [(26, 0.06, 0.1), (14, 0.05, 0.4), (40, 0.05, 1.5)][kind]
            points = np.array([x, 0.22, z]) + random.normal(0, 1, (n, 3)) * [0.08, 0, 0.08] + random.random((n, 1)) * [0, high, 0]
            spot.leaves(points, size, [swatch("7FA03E"), swatch("5E7F4A"), swatch("4B7030")][kind])
            if kind == 2:
                spot.tube("Built_Beam", [[x, 0.1, z], [x, 1.85, z]], 0.012, 5, tint=(1.4, 1.2, 0.8))


def flower_bed(spot, length, deep=0.6):
    if not spot.near:
        return
    random, count = spot.random, int(length * 150)
    base = np.stack([random.random(count) * length, random.random(count) ** 0.7 * 0.5, random.uniform(-deep / 2, deep / 2, count)], 1)
    spot.leaves(base, 0.045, swatch("55753B"))
    for colour in np.array(FLOWERS)[random.permutation(5)[:3]]:
        n = int(length * 22)
        at = np.stack([random.random(n) * length, random.uniform(0.35, 0.62, n), random.uniform(-deep / 2, deep / 2, n)], 1)
        spot.leaves(at, 0.036, colour, (0.8, 1.2))


def dryer(spot):
    """The folding clothes dryer that stands in every Swiss garden, with a day's washing."""
    random = spot.random
    spot.tube("Built_Metal", [[0, -0.1, 0], [0, 1.95, 0]], 0.025, 8, tint=ZINC)
    turn = random.random() * 2
    for k in range(4):
        a, b = turn + k * np.pi / 2, turn + (k + 1) * np.pi / 2
        arm = lambda t, r: np.array([np.cos(t) * r, 1.45 + 0.35 * r / 1.5, np.sin(t) * r])  # noqa: E731
        spot.tube("Built_Metal", [[0, 1.45, 0], arm(a, 1.5)], 0.014, 5, tint=ZINC)
        for r in (0.6, 0.9, 1.2, 1.5) if spot.near else ():
            p, q = arm(a, r), arm(b, r)
            spot.tube("Built_Metal", [p, q], 0.003, 3, caps=False, tint=(0.8, 0.8, 0.8))
            if r > 0.7 and random.random() < 0.65:
                s = 0.08
                while s < 0.85:
                    w = random.uniform(0.16, 0.4) / (r * 1.4)
                    drop, tint = random.uniform(0.35, 0.85), CLOTH[random.integers(5)]
                    u, v = p + (q - p) * s, p + (q - p) * min(s + w, 0.95)
                    face = np.array([u, v, v - [0, drop, 0], u - [0, drop, 0]])
                    spot.quads("Built_Paint", [face, face[::-1]], tint=tint)
                    s += w + 0.05


def parasol(spot, cloth=(0.95, 0.92, 0.85), r=1.45, high=2.35):
    spot.tube("Built_Metal", [[0, 0, 0], [0, high + 0.12, 0]], 0.022, 8, tint=(0.7, 0.68, 0.62))
    spot.box("Built_Limestone", (-0.25, 0, -0.25), (0.25, 0.09, 0.25), tint=(0.9, 0.9, 0.9))
    sides = 8
    turn = np.arange(sides + 1) * 2 * np.pi / sides
    edge = np.stack([np.cos(turn) * r, np.full(sides + 1, high - 0.5), np.sin(turn) * r], 1)
    tip = np.array([0, high + 0.05, 0])
    for k in range(sides):
        a, b = edge[k], edge[k + 1]
        middle = (a + b) / 2 * [0.97, 1, 0.97] + [0, 0.05, 0]
        face = [[b, a, tip, tip], [a, b, tip, tip], [b, a, a - [0, 0.17, 0], b - [0, 0.17, 0]][::-1], [b, a, a - [0, 0.17, 0], b - [0, 0.17, 0]]]
        spot.quads("Built_Paint", face, tint=np.array(cloth) * (1 if k % 2 else 0.94))
        if spot.near:
            spot.tube("Built_Metal", [[0, high - 0.62, 0], middle * [0.55, 1, 0.55] + [0, 0.12, 0]], 0.007, 4, tint=ZINC)


def table(spot, chairs=4, r=0.45, tint=(0.9, 0.88, 0.82)):
    """A round garden table with chairs drawn up."""
    spot.tube("Built_Paint", [[0, 0.71, 0], [0, 0.74, 0]], r, 16, tint=tint)
    spot.tube("Built_Metal", [[0, 0, 0], [0, 0.71, 0]], 0.03, 6, tint=ZINC)
    for k in range(chairs):
        a = k * 2 * np.pi / chairs + 0.4 + spot.random.normal(0, 0.15)
        out, side = np.array([np.cos(a), 0, np.sin(a)]), np.array([-np.sin(a), 0, np.cos(a)])
        seat = out * (r + 0.28)
        axes = np.stack([side, [0, 1, 0], np.cross(side, [0, 1, 0])]) @ spot.axes
        at = spot.world(seat)
        back = 1 if np.cross(side, [0, 1, 0]) @ out > 0 else -1
        spot.mesh.box("Built_Paint", at, axes, (-0.22, 0.42, -0.21), (0.22, 0.455, 0.21), tint=tint)
        spot.mesh.box("Built_Paint", at, axes, (-0.22, 0.52, back * 0.2), (0.22, 0.86, back * 0.225), tint=tint)
        for x in (-0.2, 0.18) if spot.near else ():
            for z in (-0.2, 0.18):
                spot.mesh.box("Built_Metal", at, axes, (x, 0, z), (x + 0.022, 0.86 if z * back > 0 else 0.42, z + 0.022), tint=ZINC)
