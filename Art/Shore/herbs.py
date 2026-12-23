"""Plants of the bank that no scan covers, painted and built here: sedge, reed, pondweed, ivy, alpenrose, wild flowers,
meadow grass and fallen leaves.

python Art/Shore/herbs.py    Run after stock.py. Writes models and the Herbs map to Assets/Shore.
"""

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

import stock

SIDE, FINE = 1024, 3
UP = np.array([0.0, 1.0, 0.0])
# Places on the map: left, top, right, bottom in 1/16 of its side.
BLADES = [(0, 0, 1, 8), (1, 0, 2, 8), (2, 0, 3, 8), (3, 0, 4, 8)]
WEEDS = [(4, 0, 5, 8), (5, 0, 6, 8)]
PLUME = (6, 0, 8, 6)
STEM = (8, 0, 8.5, 8)
GREENLEAF, BARK = (13, 8, 16, 12), (12.2, 12.2, 12.8, 15.8)
IVY = [(9, 0, 12, 3), (12, 0, 15, 3)]
FALLEN = [(0, 8, 3, 12), (3, 8, 6, 12), (6, 8, 9, 12), (9, 8, 13, 12)]
DAISY, BUTTERCUP, BELL, ALPENROSE = (0, 12, 3, 15), (3, 12, 6, 15), (6, 12, 9, 15), (9, 12, 12, 15)


class Painting:
    def __init__(self, seed):
        side = SIDE * FINE
        self.image = Image.new("RGBA", (side, side))
        self.height = Image.new("L", (side, side), 128)
        self.rng = np.random.default_rng(seed)

    def shape(self, cell, outline, color, height=150):
        """Outline in the cell's own 0 to 1 coordinates, X right, Y down."""
        unit = SIDE * FINE / 16
        spots = [((cell[0] + x * (cell[2] - cell[0])) * unit, (cell[1] + y * (cell[3] - cell[1])) * unit)
                 for x, y in outline]
        ImageDraw.Draw(self.image).polygon(spots, fill=tuple(int(c) for c in color) + (255,))
        ImageDraw.Draw(self.height).polygon(spots, fill=int(height))

    def line(self, cell, points, color, width, height=190):
        unit = SIDE * FINE / 16
        spots = [((cell[0] + x * (cell[2] - cell[0])) * unit, (cell[1] + y * (cell[3] - cell[1])) * unit)
                 for x, y in points]
        ImageDraw.Draw(self.image).line(spots, fill=tuple(int(c) for c in color) + (255,), width=width, joint="curve")
        ImageDraw.Draw(self.height).line(spots, fill=height, width=width)

    def shade(self, color, spread=12):
        return np.clip(np.array(color) + self.rng.normal(0, spread, 1) + self.rng.normal(0, spread * 0.4, 3), 0, 255)

    def finish(self, name):
        """Shrink the painting, give it grain and relief, and write it as a skin."""
        small = np.asarray(self.image.resize((SIDE, SIDE), Image.LANCZOS), np.float32) / 255
        height = np.asarray(self.height.filter(ImageFilter.GaussianBlur(3)).resize((SIDE, SIDE), Image.LANCZOS), np.float32) / 255
        alpha = small[..., 3]
        color = stock.spread(small[..., :3] ** 2.2, alpha < 0.6)
        grain = ndimage.gaussian_filter(self.rng.normal(0, 1, (SIDE, SIDE)), 1.2) * 1.6
        color *= (1 + 0.22 * grain + 0.25 * ndimage.gaussian_filter(self.rng.normal(0, 1, (SIDE, SIDE)), 14) * 14)[..., None]
        dy, dx = np.gradient(height + grain * 0.01)
        normal = np.dstack([0.5 - dx * 2.2, 0.5 + dy * 2.2])
        stock.write_skin(name, color, normal, np.full((SIDE, SIDE), 0.62), np.full((SIDE, SIDE), 0.95), alpha)


def blade(p, cell, base, tip, wave=0.0):
    t = np.linspace(0, 1, 40)
    half = 0.42 * np.minimum(1, (t * 5) ** 0.6) * (1 - 0.35 * t) * np.where(t < 0.08, 0.8 + t * 2.5, 1)
    middle = 0.5 + wave * np.sin(t * 17)
    left = [(m - h, y) for m, h, y in zip(middle, half, t)]
    right = [(m + h, y) for m, h, y in zip(middle, half, t)]
    for k in range(39):
        color = np.array(tip) * (1 - t[k]) + np.array(base) * t[k]
        p.shape(cell, [left[k], left[k + 1], right[k + 1], right[k]], color)
    for s in np.linspace(-0.8, 0.8, 9):
        vein = [(m + h * s, y) for m, h, y in zip(middle, half, t)]
        p.line(cell, vein, p.shade(np.array(tip) * 0.5 + np.array(base) * 0.5 + (14 if s else 40), 7), 4 if s else 9, 170)


def oval(p, cell, color, veins, tooth=0.0, wide=0.36):
    t = np.linspace(0, np.pi, 60)
    rim = wide * np.sin(t) ** 0.8 * (1 + 0.12 * np.cos(t)) * (1 + tooth * np.sign(np.sin(t * 40)))
    y = 0.06 + 0.80 * (1 - np.cos(t)) / 2
    outline = [(0.5 - r, v) for r, v in zip(rim, y)] + [(0.5 + r, v) for r, v in zip(rim[::-1], y[::-1])]
    p.shape(cell, outline, color)
    for v in np.linspace(0.18, 0.75, 8):
        reach = np.interp(v, y, rim) * 0.95
        for s in (-1, 1):
            p.line(cell, [(0.5, v + 0.06), (0.5 + s * reach, v - 0.05)], veins, 5)
    p.line(cell, [(0.5, 0.08), (0.5, 0.98)], veins, 11)


def ivy_rim(angle):
    """How far the edge of an ivy leaf lies from its middle, by angle from its tip."""
    return 0.30 + 0.13 * np.cos(5 * angle) + 0.04 * np.cos(angle)


def ivy(p, cell, color):
    angle = np.linspace(0, 2 * np.pi, 120, endpoint=False)
    lobes = ivy_rim(angle)
    p.shape(cell, [(0.5 + r * np.sin(a) * 1.05, 0.52 - r * np.cos(a)) for a, r in zip(angle, lobes)], color)
    for a in 2 * np.pi * np.arange(5) / 5:
        p.line(cell, [(0.5, 0.62), (0.5 + 0.38 * np.sin(a), 0.52 - 0.38 * np.cos(a))], np.array(color) + [55, 50, 38], 8)


def flower(p, cell, petals, count, long, wide, heart, heart_size):
    for a in 2 * np.pi * (np.arange(count) + p.rng.uniform(-0.12, 0.12, count)) / count:
        t = np.linspace(0, 1, 14)
        half = wide * np.sin(np.pi * np.clip(t * 0.9 + 0.08, 0, 1)) ** 0.7
        way, side = np.array([np.sin(a), -np.cos(a)]), np.array([np.cos(a), np.sin(a)])
        run = [0.5 + way * long * k for k in t]
        p.shape(cell, [tuple(q + side * h) for q, h in zip(run, half)] +
                [tuple(q - side * h) for q, h in zip(run[::-1], half[::-1])], p.shade(petals, 9), p.rng.integers(130, 190))
        p.line(cell, [tuple(run[2]), tuple(run[-3])], np.array(petals) * 0.86, 5)
    ring = np.linspace(0, 2 * np.pi, 30)
    p.shape(cell, [(0.5 + heart_size * np.cos(a), 0.5 + heart_size * np.sin(a)) for a in ring], heart, 230)


def paint():
    p = Painting(1912)
    for cell, base, tip in zip(BLADES, [(92, 104, 50), (84, 100, 44), (120, 116, 62), (70, 92, 40)],
                               [(112, 132, 56), (96, 124, 48), (164, 146, 88), (88, 118, 46)]):
        blade(p, cell, base, tip)
    for cell in WEEDS:
        blade(p, cell, (66, 74, 26), (96, 104, 40), 0.06)
    for _ in range(420):
        y = p.rng.uniform(0.02, 0.86)
        lean = p.rng.normal(0, 0.16) * (0.35 + y)
        p.line(PLUME, [(0.5 + lean * 0.1, y + 0.12), (0.5 + lean, y)], p.shade((118, 92, 66), 20), 7)
    p.line(PLUME, [(0.5, 0.05), (0.5, 1)], (140, 126, 78), 10)
    p.shape(STEM, [(0, 0), (1, 0), (1, 1), (0, 1)], (120, 126, 66))
    for x in np.linspace(0.05, 0.95, 9):
        p.line(STEM, [(x, 0), (x, 1)], p.shade((124, 130, 70), 16), 7)
    ivy(p, IVY[0], (24, 44, 18))
    ivy(p, IVY[1], (36, 60, 23))
    for cell, color, wide in zip(FALLEN, [(84, 58, 38), (98, 74, 48), (62, 45, 33), (108, 88, 48)], [.36, .33, .38, .42]):
        oval(p, cell, color, np.array(color) * 0.72, 0.03, wide)
    oval(p, GREENLEAF, (52, 84, 26), (92, 120, 52), 0.02, 0.36)
    p.shape(BARK, [(0, 0), (1, 0), (1, 1), (0, 1)], (74, 56, 40))
    for x in np.linspace(0.05, 0.95, 7):
        p.line(BARK, [(x, 0), (x, 1)], p.shade((84, 66, 48), 16), 6)
    flower(p, DAISY, (236, 236, 228), 21, 0.46, 0.055, (226, 176, 30), 0.13)
    flower(p, BUTTERCUP, (238, 202, 24), 5, 0.42, 0.21, (206, 176, 30), 0.11)
    flower(p, BELL, (112, 100, 190), 5, 0.46, 0.15, (168, 158, 214), 0.08)
    for x, y in p.rng.uniform(0.2, 0.8, (26, 2)):
        for a in np.arange(5) * 1.257 + x * 9:
            c = np.array([x + 0.055 * np.cos(a), y + 0.055 * np.sin(a)])
            p.shape(ALPENROSE, [tuple(c + 0.05 * np.array([np.cos(b), np.sin(b)])) for b in np.linspace(0, 6.2, 9)],
                    p.shade((206, 62, 108), 16), p.rng.integers(120, 210))
        p.shape(ALPENROSE, [(x + 0.022 * np.cos(b), y + 0.022 * np.sin(b)) for b in np.linspace(0, 6.2, 8)], (120, 20, 60))
    p.finish("Herbs")


class Bush:
    """Cards gathered into one mesh."""

    def __init__(self):
        self.points, self.faces, self.count = [], [], 0

    def strip(self, spots, widths, across, cell, faces_up=None, cut=1.0):
        """A ribbon along `spots`, root first. The cell's bottom edge is the root. `cut` trims ribbon and picture alike."""
        spots, widths = np.asarray(spots, float), np.asarray(widths, float)
        n = len(spots)
        across = across / np.linalg.norm(across)
        way = np.gradient(spots, axis=0)
        normal = np.cross(np.broadcast_to(across, way.shape), way)
        normal /= np.linalg.norm(normal, axis=1, keepdims=True) + 1e-9
        if faces_up is not None:
            normal[(normal @ faces_up) < 0] *= -1
        left, top, right, bottom = np.array(cell) / 16
        v = bottom + (top - bottom) * np.linspace(0, 1, n)
        rows = []
        for s in (-0.5, 0.5):
            u = (left + right) / 2 + (right - left) * s * cut * np.ones(n)
            rows.append(np.concatenate([spots + across * (widths * s * cut)[:, None], normal, np.stack([u, v], 1)], 1))
        self.points += rows
        i = np.arange(n - 1) + self.count
        self.faces += [np.stack([i, i + n, i + 1], 1), np.stack([i + 1, i + n, i + n + 1], 1)]
        self.count += 2 * n

    def mesh(self, points, faces):
        self.points.append(points)
        self.faces.append(faces + self.count)
        self.count += len(points)

    def done(self):
        return np.concatenate(self.points).astype(np.float32), np.concatenate(self.faces).astype(np.uint32)


def ring(a):
    return np.array([np.cos(a), 0.0, np.sin(a)])


def arch(root, a, long, lean, droop, n):
    """A stem that leaves the ground steeply and bows over under its own weight."""
    t = np.linspace(0, 1, n)[:, None]
    return root + ring(a) * long * (lean * t + droop * 0.6 * t**2) + UP * long * (t * (1 - lean * 0.3) - droop * 0.75 * t**2.4)


def leaf(bush, at, way, up, long, wide, cell, n=2, curl=0.15, cut=1.0):
    way, up = way / np.linalg.norm(way), up / np.linalg.norm(up)
    across = np.cross(way, up)
    t = np.linspace(0, 1, n)[:, None]
    bush.strip(at + way * long * t - up * curl * long * t**2, np.full(n, wide), across, cell, up, cut)


def sedge(rng, count, rows, thick):
    bush = Bush()
    for _ in range(count):
        a, long = rng.uniform(0, 6.28), rng.uniform(0.35, 0.75)
        spots = arch(ring(a) * rng.uniform(0, 0.07), a, long, rng.uniform(0.15, 0.5), rng.uniform(0.3, 0.9), rows)
        side = np.cross(ring(a), UP) + ring(a) * rng.uniform(-0.4, 0.4)
        bush.strip(spots, 0.011 * thick * np.linspace(1, 0.55, rows), side, BLADES[rng.integers(0, 4)], UP)
    return bush.done()


def reed(rng, stems, leaves, rows):
    bush = Bush()
    for _ in range(stems):
        root = ring(rng.uniform(0, 6.28)) * rng.uniform(0, 0.32)
        a, long = rng.uniform(0, 6.28), rng.uniform(1.7, 2.6)
        spots = arch(root, a, long, 0.05, 0.05, 4)
        for side in (0, 1.57):
            bush.strip(spots, [0.012, 0.011, 0.008, 0.005], ring(side + a), STEM)
        for h in np.linspace(0.25, 0.85, leaves):
            at = spots[0] + (spots[-1] - spots[0]) * h
            b = rng.uniform(0, 6.28)
            blade_ = arch(at, b, rng.uniform(0.35, 0.6), 0.5, rng.uniform(0.3, 0.8), rows)
            bush.strip(blade_, 0.024 * np.linspace(1, 0.5, rows), np.cross(ring(b), UP), BLADES[rng.integers(0, 2)], UP)
        if rng.uniform() < 0.6:
            for side in (0, 1.57):
                tip = [spots[-1] + UP * h + ring(a) * h * h * 2.2 for h in (-0.04, 0.03, 0.10, 0.18, 0.26)]
                bush.strip(tip, np.full(5, 0.045), ring(side + a), PLUME, cut=np.array([0.12, 0.62, 0.8, 0.55, 0.1]))
    return bush.done()


def pondweed(rng, strands, step):
    bush = Bush()
    for _ in range(strands):
        a, long = rng.uniform(0, 6.28), rng.uniform(0.5, 1.3)
        spots = arch(ring(a) * rng.uniform(0, 0.22), a, long, 0.12, 0.1, 5)
        bush.strip(spots, np.full(5, 0.006), ring(a + 1.57), STEM)
        for h in np.arange(0.12, 1.0, step / long):
            at = spots[0] + (spots[-1] - spots[0]) * h
            b = rng.uniform(0, 6.28)
            leaf(bush, at, ring(b) + UP * 0.8, UP - ring(b), rng.uniform(0.07, 0.13), 0.022, WEEDS[rng.integers(0, 2)], 3)
    return bush.done()


def mat(rng, count, cells, radius, size, lift, tilt):
    """Leaves lying over a surface, each a little out of plane."""
    bush = Bush()
    for _ in range(count):
        r, a = radius * np.sqrt(rng.uniform()), rng.uniform(0, 6.28)
        at = ring(a) * r + UP * rng.uniform(0.004, lift) * (1 - (r / radius) ** 2 * 0.6)
        up = UP + ring(rng.uniform(0, 6.28)) * rng.uniform(0, tilt)
        way = np.cross(up, ring(rng.uniform(0, 6.28)))
        long = size * rng.uniform(0.7, 1.25)
        cell = cells[rng.integers(0, len(cells))]
        leaf(bush, at, way, up, long, long * (cell[2] - cell[0]) / (cell[3] - cell[1]), cell, 4, rng.uniform(-0.3, 0.6),
             np.array([0.3, 0.95, 0.85, 0.12]))
    return bush.done()


def ivy_leaf(bush, at, tip, up, size, cell, corners):
    """One leaf cut to its shape, folded a little along its middle. Few corners make a plain shield."""
    tip, up = tip / np.linalg.norm(tip), up / np.linalg.norm(up)
    side = np.cross(tip, up)
    angle = 2 * np.pi * np.arange(corners) / corners
    rim = ivy_rim(angle) * 0.93 if corners > 6 else np.full(corners, 0.30)
    x, y = rim * np.sin(angle) * 1.05, rim * np.cos(angle)
    x, y = np.append(x, 0), np.append(y, 0)
    fold = np.abs(x) * 0.35 - y**2 * 0.5
    points = at + size * (side * x[:, None] + tip * (y[:, None] + 0.3) + up * fold[:, None])
    normal = up - side * np.sign(x)[:, None] * 0.3 + tip * y[:, None] * 0.6
    left, top, right, bottom = np.array(cell) / 16
    uv = np.stack([left + (0.5 + x) * (right - left), top + (0.52 - y) * (bottom - top)], 1)
    k = np.arange(corners)
    bush.mesh(np.concatenate([points, normal / np.linalg.norm(normal, axis=1, keepdims=True), uv], 1),
              np.stack([k, (k + 1) % corners, np.full(corners, corners)], 1))


def climber(seed, runners, spacing, corners, size):
    """Ivy on a wall, +Y out of it and +Z down. Runners climb and fork. Leaves stand off on stalks, tips hanging."""
    rng, bush = np.random.default_rng(seed), Bush()
    for _ in range(runners):
        at = np.array([rng.normal(0, 0.28), 0.012, rng.uniform(0.1, 0.65)])
        a, step, spots = rng.normal(0, 0.7), 0.045, []
        length = int(rng.integers(12, 26))
        for k in range(length):
            a += rng.normal(0, 0.22) - a * 0.04
            at = at + step * np.array([np.sin(a), 0, -np.cos(a)])
            at[1] = 0.012 + 0.03 * np.sin(k * 0.6 + a) ** 2
            spots.append(at.copy())
        bush.strip(spots, np.linspace(0.009, 0.004, length), np.array([1.0, 0, 0.3]), BARK, UP)
        for k in np.arange(0, length, spacing):
            root = spots[int(k)]
            for side in (-1, 1):
                if rng.uniform() < 0.12:
                    continue
                old = 1 - 0.55 * k / length
                stand = np.array([side * rng.uniform(0.01, 0.055), rng.uniform(0.02, 0.085) * old, rng.uniform(-0.03, 0.03)])
                tip = np.array([side * rng.uniform(0.0, 0.9), rng.uniform(-0.35, 0.1), 1.0])
                up = np.array([rng.normal(0, 0.35), 1.0, rng.uniform(-0.5, 0.15)])
                ivy_leaf(bush, root + stand, tip, up, size * old * rng.uniform(0.7, 1.35), IVY[rng.integers(0, 2)], corners)
                if corners > 6:
                    bush.strip([root, root + stand], [0.003, 0.003], np.array([0, 0.3, 1.0]), STEM, UP)
    return bush.done()


def seedling(rng, twigs, leaves, size):
    """A young beech or maple, knee high."""
    bush = Bush()
    trunk = arch(np.zeros(3), 0.6, 0.62, 0.08, 0.05, 4)
    for side in (0, 1.57):
        bush.strip(trunk, np.linspace(0.009, 0.004, 4), ring(side), BARK)
    for k in range(twigs):
        h, a = 0.25 + 0.75 * k / twigs, k * 2.4 + rng.uniform(-0.3, 0.3)
        root = trunk[0] + (trunk[-1] - trunk[0]) * h
        long = 0.30 * (1.15 - h) + 0.06
        twig = arch(root, a, long, 0.85, 0.25, 3)
        bush.strip(twig, [0.005, 0.004, 0.003], np.cross(ring(a), UP), BARK, UP)
        for j in range(leaves):
            at = twig[0] + (twig[-1] - twig[0]) * (j + 1) / leaves
            b = a + (0.9 if j % 2 else -0.9) * (j < leaves - 1)
            leaf(bush, at, ring(b) - UP * rng.uniform(0, 0.35), UP + ring(rng.uniform(0, 6.28)) * 0.25,
                 0.075 * size * rng.uniform(0.8, 1.2), 0.056 * size, GREENLEAF, 3, 0.2)
    return bush.done()


def rootlets(rng, count, rows, thick):
    """Fine roots left hanging where the waves have taken the soil. +Z is out of the bank."""
    bush = Bush()
    for _ in range(count):
        t, long = np.linspace(0, 1, rows)[:, None], rng.uniform(0.15, 0.75)
        root = np.array([rng.uniform(-0.55, 0.55), rng.uniform(-0.12, 0.05), rng.uniform(-0.1, 0.12)])
        way = np.array([rng.normal(0, 0.35), 0, rng.uniform(0.15, 0.6)])
        spots = root + long * (way * np.sqrt(t) - UP * t**1.4) + rng.normal(0, 0.012, (rows, 3)) * t
        bush.strip(spots, thick * rng.uniform(0.004, 0.013) * np.linspace(1, 0.35, rows), np.array([1.0, 0, 0.2]), BARK)
    return bush.done()


def turf(rng, tufts, thick):
    """A lip of grass that hangs over the edge of a bank, on the side of +Z."""
    source = [np.load(stock.TAKEN / f"Blades{k}.npz") for k in "ABC"]
    bush = Bush()
    for k in range(tufts):
        pack = source[k % 3]
        points, faces = pack["points0"].copy(), pack["faces0"]
        a, s = rng.uniform(0, 6.28), rng.uniform(0.8, 1.4)
        spin = np.array([[np.cos(a), 0, np.sin(a)], [0, 1, 0], [-np.sin(a), 0, np.cos(a)]])
        points[:, :3] = points[:, :3] @ spin.T * [s * thick, s, s * thick]
        points[:, 3:6] = points[:, 3:6] @ spin.T
        at = np.array([rng.uniform(-0.7, 0.7), 0, rng.uniform(-0.35, 0.32)])
        # The nearer the edge, the further the blades have fallen over it.
        fall = np.clip((at[2] + 0.25) / 0.45, 0, 1) * rng.uniform(0.7, 1.2)
        h = np.maximum(points[:, 1], 0)
        bow = 1.5 * fall * h / (h.max() + 1e-6) + 0.25 * fall
        points[:, 2] += h * np.sin(np.minimum(bow, 1.5)) * 0.8
        points[:, 1] = points[:, 1] * np.cos(np.minimum(bow, 2.2) * 1.25)
        points[:, :3] += at - UP * fall * 0.05
        bush.mesh(points, faces)
    return bush.done()


def alpenrose(rng, sprigs, leaves, size):
    """A low dome of dark leathery rosettes with clusters of rose flowers on top."""
    bush = Bush()
    for _ in range(sprigs):
        a, rise = rng.uniform(0, 6.28), np.sqrt(rng.uniform(0.02, 1))
        way = ring(a) * np.sqrt(1 - (rise * 0.95) ** 2) + UP * rise
        at = way * np.array([0.48, 0.42, 0.48]) * rng.uniform(0.8, 1.08)
        for k in range(leaves):
            b = 6.28 * k / leaves + rng.uniform(-0.3, 0.3)
            side = np.cross(way, ring(b)) + way * rng.uniform(0.2, 0.7)
            leaf(bush, at, side, way, rng.uniform(0.045, 0.06) * size, 0.022 * size, BLADES[3], 2, 0.2)
        if rise > 0.45 and rng.uniform() < 0.42:
            for b in (0, 1.57):
                leaf(bush, at - np.cross(way, ring(b)) * 0.035 + way * 0.03, np.cross(way, ring(b)), way, 0.07, 0.07, ALPENROSE, 2, 0.1)
    return bush.done()


def flowers(rng, stems, heads, tall, wide, blades):
    bush = Bush()
    for _ in range(stems):
        a = rng.uniform(0, 6.28)
        root = ring(a) * 0.3 * np.sqrt(rng.uniform())
        spots = arch(root, a, tall * rng.uniform(0.6, 1.1), 0.12, 0.12, 4)
        bush.strip(spots, np.full(4, 0.0035), ring(a + 1.57), STEM)
        up = UP + ring(rng.uniform(0, 6.28)) * rng.uniform(0.1, 0.8)
        way = np.cross(up, ring(rng.uniform(0, 6.28)))
        way /= np.linalg.norm(way)
        size = wide * rng.uniform(0.8, 1.2)
        leaf(bush, spots[-1] - way * size / 2, way, up, size, size, heads[rng.integers(0, len(heads))], 2, 0.0)
        for _ in range(blades):
            b = rng.uniform(0, 6.28)
            bush.strip(arch(root, b, rng.uniform(0.06, 0.16), 0.4, 0.5, 3), [0.012, 0.011, 0.006], ring(b + 1.57), BLADES[3], UP)
    return bush.done()


def meadow(rng, tufts, thick, spread_):
    """Scanned grass tufts gathered into one patch, so a meadow needs fewer, larger instances."""
    source = [np.load(stock.TAKEN / f"Blades{k}.npz") for k in "ABC"]
    bush = Bush()
    for k in range(tufts):
        pack = source[k % 7 == 3 and 2 or k % 2]
        points, faces = pack["points0"].copy(), pack["faces0"]
        a, s = rng.uniform(0, 6.28), rng.uniform(0.8, 1.35)
        turn = np.array([[np.cos(a), 0, np.sin(a)], [0, 1, 0], [-np.sin(a), 0, np.cos(a)]])
        at = ring(rng.uniform(0, 6.28)) * spread_ * np.sqrt(rng.uniform())
        points[:, :3] = points[:, :3] @ turn.T * [s * thick, s, s * thick] + at
        points[:, 3:6] = points[:, 3:6] @ turn.T
        bush.mesh(points, faces)
    return bush.done()


def main():
    paint()
    rng = np.random.default_rng(77)
    stock.write_model("Sedge", [sedge(rng, 46, 6, 1), sedge(rng, 24, 4, 1.7), sedge(rng, 9, 3, 3.6)], "Herbs")
    stock.write_model("Reed", [reed(rng, 9, 6, 5), reed(rng, 7, 4, 3), reed(rng, 5, 2, 2)], "Herbs")
    stock.write_model("Pondweed", [pondweed(rng, 12, 0.05), pondweed(rng, 9, 0.12), pondweed(rng, 5, 0.3)], "Herbs")
    stock.write_model("Ivy", [climber(5, 13, 1, 20, 0.085), climber(5, 13, 1, 5, 0.105), climber(5, 11, 3, 4, 0.19)], "Herbs")
    stock.write_model("Seedling", [seedling(rng, 11, 5, 1), seedling(rng, 9, 4, 1.25), seedling(rng, 7, 2, 2.0)], "Herbs")
    stock.write_model("Rootlets", [rootlets(rng, 60, 6, 1), rootlets(rng, 34, 4, 1.5), rootlets(rng, 14, 3, 2.6)], "Herbs")
    stock.write_model("Turf", [turf(rng, 26, 1), turf(rng, 12, 1.5), turf(rng, 5, 2.4)], "Grass")
    stock.write_model("Litter", [mat(rng, 60, FALLEN, 0.6, 0.062, 0.018, 0.5), mat(rng, 32, FALLEN, 0.6, 0.075, 0.015, 0.4),
                                 mat(rng, 11, FALLEN, 0.6, 0.12, 0.015, 0.3)], "Herbs")
    stock.write_model("Alpenrose", [alpenrose(rng, 230, 6, 1.1), alpenrose(rng, 130, 4, 1.6), alpenrose(rng, 60, 3, 2.6)], "Herbs")
    stock.write_model("Daisies", [flowers(rng, 9, [DAISY], 0.34, 0.036, 3), flowers(rng, 7, [DAISY], 0.34, 0.042, 1),
                                  flowers(rng, 5, [DAISY], 0.34, 0.055, 0)], "Herbs")
    stock.write_model("Buttercups", [flowers(rng, 12, [BUTTERCUP], 0.4, 0.024, 3), flowers(rng, 9, [BUTTERCUP], 0.4, 0.03, 1),
                                     flowers(rng, 6, [BUTTERCUP], 0.4, 0.045, 0)], "Herbs")
    stock.write_model("Bells", [flowers(rng, 9, [BELL], 0.3, 0.030, 3), flowers(rng, 7, [BELL], 0.3, 0.036, 1),
                                flowers(rng, 5, [BELL], 0.3, 0.05, 0)], "Herbs")
    stock.write_model("Meadow", [meadow(rng, 14, 1, 0.42), meadow(rng, 7, 1.5, 0.42), meadow(rng, 3, 2.4, 0.36)], "Grass")


if __name__ == "__main__":
    main()
