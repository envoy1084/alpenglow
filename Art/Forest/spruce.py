"""Norway spruce: tiers of boughs that sag and turn up at the tip, with side shoots hanging from them."""

import numpy as np

from foliage import SPRUCE, SPRUCE_BARK, TWIG, UP, Mesh, unit

# At each level: share of the sprays kept and how much larger they are. The first is made of single shoots.
DETAIL = [(2.6, 0.62), (1.0, 1.0), (0.58, 1.28), (0.24, 1.90)]


def spruce(seed, level, height=30.0, skirt=0.10, spread=3.9):
    shape, dress = np.random.default_rng(seed), np.random.default_rng(seed + 1000)
    mesh = Mesh()
    levels = np.linspace(0, height, 14)
    lean = shape.normal(0, 0.012, 2)
    trunk = np.stack([lean[0] * levels, levels, lean[1] * levels], 1)
    radius = 0.0098 * height * (1 - levels / height) ** 0.85 + 0.012
    radius[0] *= 1.35
    mesh.tube(trunk, radius, [20, 14, 8, 5][level], SPRUCE_BARK, turns=2)
    keep, grow = DETAIL[level]
    small = min(1, height / 16) ** 0.5
    # Some sides of a crown are starved by neighbours.
    starved = shape.uniform(0, 2 * np.pi)
    y = height * skirt

    def bough(y, a, length, tilt):
        out = np.array([np.cos(a), 0, np.sin(a)])
        root = np.array([lean[0] * y, y, lean[1] * y])
        steps = 7
        s = np.linspace(0, 1, steps + 1)
        sag = 0.30 * np.clip(length / 3, 0, 1)
        rise = np.tan(tilt) * s - sag * np.sin(np.pi * np.minimum(1, s * 1.1)) * 0.8 + 0.16 * s**4
        spots = root + out * (s * length)[:, None] + UP * (rise * length)[:, None]
        thick = 0.034 * length / 4 * (1.1 - s) + 0.006
        if level < 2 or (level == 2 and length > 1.6):
            mesh.tube(spots, thick, [7, 5, 3][level], SPRUCE_BARK, 0.4)
        hue = shape.random()
        across = np.cross(UP, out)

        def spray(root, aim, face, size, slim, droop):
            if level == 0:
                shoot = np.clip(hue + dress.normal(0, 0.14), 0, 1)
                mesh.twig(root, aim, face + dress.normal(0, 0.22, 3), size / TWIG[SPRUCE][0], SPRUCE, droop + 0.1, 0.45, shoot)
            else:
                mesh.spray(root, aim, face, size, size * slim, SPRUCE, droop, hue)

        # The spray of a whole bough is a long leaf shape, widest near a third of its length.
        count = max(3, int(length / 0.105 * keep / small))
        for i in range(count):
            f = 0.14 + 0.86 * (i + dress.random()) / count
            spot = np.array([np.interp(f, s, spots[:, c]) for c in range(3)])
            k = min(steps - 1, int(f * steps))
            way = unit(spots[k + 1] - spots[k])
            side = 1 if i % 2 else -1
            size = (0.40 + 0.62 * np.sin(np.pi * min(1, f * 0.85 + 0.12)) * min(1, length / 2.4)) * small
            size *= dress.uniform(0.8, 1.2) * grow * min(1, 0.42 + length / 1.7)
            if dress.random() < 0.40 and y < height * 0.85:
                shift = across * side * dress.uniform(0, 0.35) * size
                spray(spot + shift, -UP + across * side * 0.35 + way * 0.30, way * 0.5 + across * side, size * 1.05, 0.67, 0.0)
            else:
                aim = way * dress.uniform(0.6, 1.0) + across * side * dress.uniform(0.6, 1.0) - UP * 0.16
                spray(spot, aim, UP + across * side * 0.2 - way * 0.1, size, 0.80, 0.16)
        tip = 0.60 * grow * small * min(1, 0.42 + length / 1.7)
        spray(spots[-2], unit(spots[-1] - spots[-2]), UP, tip, 0.8, 0.05)

    while y < height - 0.5:
        t = (y / height - skirt) / (1 - skirt)
        reach = 0.10 + spread * (1 - t) ** 0.70 * min(1, 0.62 + t * 3.2)
        count = int(shape.integers(6, 9))
        spin = shape.uniform(0, 2 * np.pi)
        tilt = np.interp(t, [0, 0.35, 0.75, 1], [-0.34, -0.20, 0.12, 0.75])
        for k in range(count):
            a = spin + (k + shape.uniform(-0.28, 0.28)) / count * 2 * np.pi
            length = reach * shape.uniform(0.72, 1.16) * (1 - 0.16 * (np.cos(a - starved) > 0.5))
            if shape.random() < 0.07 * (1 - t):
                length *= 0.35  # broken off
            bough(y + shape.uniform(-0.10, 0.10), a, length, tilt + shape.normal(0, 0.06))
        gap = (0.36 + 0.78 * (1 - t) ** 0.8) * (height / 30) ** 0.5 * shape.uniform(0.85, 1.15)
        # Weak shoots grow from the trunk between two tiers.
        for _ in range(2):
            bough(y + gap * shape.uniform(0.35, 0.65), shape.uniform(0, 2 * np.pi), reach * shape.uniform(0.3, 0.55), tilt)
        y += gap
    top = np.array([lean[0] * height, height - 0.75, lean[1] * height])
    for k in range(4):
        out = np.array([np.cos(k * 1.6), 0, np.sin(k * 1.6)])
        mesh.spray(top, UP + 0.10 * out, out + UP * 0.2, 0.95 * small, 0.36 * small, SPRUCE, 0, 0.5)
    return mesh, height, 0.62 * small
