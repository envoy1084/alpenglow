"""Norway spruce: tiers of boughs that sag and turn up at the tip, with side shoots hanging from them."""

import numpy as np

from foliage import FIR, FIR_BARK, LARCH, SNAG, SPRUCE, SPRUCE_BARK, TWIG, UP, Mesh, unit

# At each level: share of the sprays kept and how much larger they are. The first is made of single shoots.
DETAIL = [(2.2, 0.64), (0.76, 1.06), (0.52, 1.26), (0.29, 1.56)]


def conifer(seed, level, height, skirt, spread, layer=SPRUCE, dead=False):
    fir, larch = layer == FIR, layer == LARCH
    shape, dress = np.random.default_rng(seed), np.random.default_rng(seed + 1000)
    mesh = Mesh(level == 0)
    bark = SNAG if dead else FIR_BARK if fir else SPRUCE_BARK
    levels = height * np.linspace(0, 1, 26 if level == 0 else 14)**1.4
    lean = shape.normal(0, 0.012, 2)
    trunk = np.stack([lean[0] * levels, levels, lean[1] * levels], 1)
    radius = 0.0098 * height * (1 - levels / height) ** 0.85 + 0.012
    radius[0] *= 1.35
    mesh.tube(trunk, radius, [20, 14, 8, 5][level], bark, turns=2)
    mesh.roots(np.random.default_rng(seed + 401), trunk[0], radius[0], bark, level)
    keep, grow = DETAIL[level]
    # A silver fir has horizontal limbs. Use more, smaller fans at distance
    # so the open outline never reads as one solid shelf.
    if fir and level:
        keep, grow = [(0.95, 1.0), (0.64, 1.18), (0.38, 1.44)][level - 1]
    spread *= 1.16 if fir else 1.18 if larch else 1.07
    small = min(1, height / 16) ** 0.5
    # Some sides of a crown are starved by neighbours.
    starved = shape.uniform(0, 2 * np.pi)
    y = 0.8

    def bough(y, a, length, tilt):
        out = np.array([np.cos(a), 0, np.sin(a)])
        root = np.array([lean[0] * y, y, lean[1] * y])
        steps = [8, 5, 3, 2][level]
        s = np.linspace(0, 1, steps + 1)
        sag = (0.08 if fir else 0.20 if larch else 0.33) * np.clip(length / 3, 0, 1)
        rise = np.tan(tilt) * s - sag * np.sin(np.pi * np.minimum(1, s * 1.1)) * 0.8 + 0.16 * s**4
        spots = root + out * (s * length)[:, None] + UP * (rise * length)[:, None]
        thick = 0.034 * length / 4 * (1.1 - s) + 0.006
        if dead:
            thick *= 1.8
        if dead or level < 2 or (level == 2 and length > 1.6):
            mesh.tube(spots, thick, [7, 4, 3, 3][level], bark, 0.4)
        hue = shape.random()
        across = np.cross(UP, out)

        if dead or y < height * skirt:
            if dead or level == 0:
                for j, foot in enumerate(spots[1:-1]):
                    way = out * 0.6 + across * (-1)**j + dress.normal(0, 0.4, 3)
                    end = foot + way * length * 0.19
                    mesh.tube([foot, end], [0.014, 0.002], 3, bark)
            return
        mesh.group += 1

        def spray(root, aim, face, size, slim, droop):
            if level == 0:
                shoot = np.clip(hue + dress.normal(0, 0.14), 0, 1)
                mesh.twig(root, aim, face + dress.normal(0, 0.22, 3), size / TWIG[layer][0], layer, droop + 0.1, 0.45, shoot)
                return
            shoot = hue
            if fir:
                aim = aim + UP * dress.uniform(-0.27, 0.24)
                face = face + dress.normal(0, 0.24, 3)
                shoot = np.clip(hue + dress.normal(0, 0.17), 0, 1)
            mesh.spray(root, aim, face, size, size * slim, layer, droop, shoot)

        # The spray of a whole bough is a long leaf shape, widest near a third of its length.
        count = max(2, int(length / 0.105 * keep / small * (0.75 if larch else 1.02)))
        # A run of bare wood at the socket lets the trunk show through between the curtains.
        # Open the same side of each tier on all four meshes.
        bare = .30 + .15 * np.cos(a * 2. + y * 1.7)
        for i in range(count):
            along = (i + dress.random()) / count
            if along < bare * .65:
                continue
            f = 0.14 + 0.86 * along
            spot = np.array([np.interp(f, s, spots[:, c]) for c in range(3)])
            k = min(steps - 1, int(f * steps))
            way = unit(spots[k + 1] - spots[k])
            side = 1 if i % 2 else -1
            size = (0.40 + 0.62 * np.sin(np.pi * min(1, f * 0.85 + 0.12)) * min(1, length / 2.4)) * small
            size *= dress.uniform(0.8, 1.2) * grow * min(1, 0.42 + length / 1.7)
            if dress.random() < (0.18 if fir else 0.26 if larch else 0.47) and y < height * 0.85:
                spray(spot, -UP + across * side * 0.35 + way * 0.30, way * 0.5 + across * side, size * 1.05, 0.67, 0.0)
            else:
                aim = way * dress.uniform(0.6, 1.0) + across * side * dress.uniform(0.6, 1.0) - UP * 0.16
                spray(spot, aim, UP + across * side * 0.2 - way * 0.1, size, 0.80, 0.16)
        tip = 0.60 * grow * small * min(1, 0.42 + length / 1.7)
        spray(spots[-2], unit(spots[-1] - spots[-2]), UP, tip, 0.8, 0.05)

    while y < height - 0.5:
        t = max(0., (y / height - skirt) / (1 - skirt))
        reach = 0.10 + spread * (1 - t) ** (0.56 if fir else 0.68) * min(1, 0.79 + t * 3.2)
        count = int(shape.integers(4, 7) if larch else shape.integers(5, 9))
        spin = shape.uniform(0, 2 * np.pi)
        tilt = np.interp(t, [0, 0.35, 0.75, 1], [-0.07, -0.05, 0.03, 0.39] if fir else [-0.37, -0.22, 0.05, 0.63])
        for k in range(count):
            a = spin + (k + shape.uniform(-0.28, 0.28)) / count * 2 * np.pi
            length = reach * shape.uniform(0.72, 1.16) * (1 - 0.16 * (np.cos(a - starved) > 0.5))
            if y < height * skirt or dead:
                length *= shape.uniform(0.28, 1.20) if dead else shape.uniform(0.08, 0.42)
            if shape.random() < 0.19 * (1 - t):
                length *= 0.35  # broken off
            bough(y + shape.uniform(-0.10, 0.10), a, length, tilt + shape.normal(0, 0.06))
        gap = (0.36 + 0.78 * (1 - t) ** 0.8) * (height / 30) ** 0.5 * shape.uniform(0.8, 1.32)
        # Weak shoots grow from the trunk between two tiers. From outside they hide it.
        weak = 0 if dead or y < height * skirt else 2 if larch else 4
        for k in range(weak):
            a = spin + (k + shape.random()) / weak * 2 * np.pi
            bough(y + gap * shape.uniform(0.2, 0.8), a, reach * shape.uniform(0.22, 0.48), tilt)
        y += gap
    if dead:
        return mesh, height, 0.62
    mesh.group += 1
    top = np.array([lean[0] * height, height - 0.75, lean[1] * height])
    for k in range(4):
        out = np.array([np.cos(k * 1.6), 0, np.sin(k * 1.6)])
        if level == 0:
            mesh.twig(top, UP + 0.1 * out, out + UP * 0.2, 0.89 / TWIG[layer][0], layer, 0.1, 0.2, 0.74)
        else:
            mesh.spray(top, UP + 0.10 * out, out + UP * 0.2, 0.95, 0.36 * small, layer, 0, 0.74)
    return mesh, height, 0.62 * small
