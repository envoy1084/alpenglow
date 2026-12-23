"""Civil works: the Giessbach funicular, the footbridge over its gorge and the lakeside road's wall."""

import numpy as np
import shapely

import ornament
from joinery import CREAM
from mesh import Mesh, swatch, unit
from surveyed import UP

RAIL = (0.32, 0.27, 0.24)
IRON = (0.16, 0.15, 0.15)
ZINC = (0.55, 0.57, 0.58)
OLD_WOOD = (0.75, 0.68, 0.6)
# Rails from the lower station house to the upper one: world X, Y, Z at the ends, and how far the middle rides above the chord.
TRACK = (np.array([3363.0, 9.3, -1992.5]), np.array([3668.0, 95.4, -2039.3]), 8.0)
RED = swatch("B3201B")


def track(t):
    """Place on the line, at a share of its length."""
    a, b, rise = TRACK
    t = np.asarray(t, float)[..., None]
    return a + (b - a) * t + rise * 4 * t * (1 - t) * UP


def frame(t):
    along = unit(track(t + 1e-3) - track(t - 1e-3))
    side = unit(np.cross(along, UP))
    return np.stack([along, np.cross(side, along), side])


def apart(t, size):
    """Half the gap between the two tracks: they part around the middle so that the cars can pass."""
    loop = 34 / size
    return 1.45 * np.clip((loop - np.abs(t - 0.5)) / (14 / size), 0, 1)


def funicular(ground, near, pieces=8):
    """The line in pieces: rails, rack, sleepers, walkway, and a lattice viaduct on stone piers."""
    size = float(np.linalg.norm(TRACK[1] - TRACK[0]))
    for piece in range(pieces):
        lo, hi = piece / pieces, (piece + 1) / pieces
        middle = track((lo + hi) / 2)
        mesh = Mesh(400 + piece)
        steps = 10
        for k in range(steps):
            t0, t1 = lo + (hi - lo) * k / steps, lo + (hi - lo) * (k + 1) / steps
            p, q = track(t0) - middle, track(t1) - middle
            axes = frame((t0 + t1) / 2)
            long = np.linalg.norm(q - p)
            here = float(ground.height(*(p + middle)[[0, 2]]))
            clear = p[1] + middle[1] - here
            gap = apart((t0 + t1) / 2, size)
            lanes = (-gap, gap) if gap > 0.05 else (0,)
            wide = 1.5 + gap
            for lane in lanes:
                bend = (apart(t1, size) - apart(t0, size)) * np.sign(lane)
                turned = np.stack([unit(axes[0] * long + axes[2] * bend), axes[1], unit(np.cross(axes[0] * long + axes[2] * bend, axes[1]))])
                start = p + axes[2] * apart(t0, size) * np.sign(lane)
                for s in (-0.5, 0.5):
                    mesh.box("Built_Metal", start, turned, (0, -0.05, s - 0.03), (long * 1.003, 0.09, s + 0.03), tint=RAIL)
                    mesh.box("Built_Metal", start, turned, (0, -0.06, s - 0.06), (long * 1.003, -0.03, s + 0.06), tint=RAIL)
                mesh.box("Built_Metal", start, turned, (0, -0.02, -0.05), (long * 1.003, 0.05, 0.05), tint=IRON)
            for s in np.arange(0.2, long, 0.8 if near else 2.4):
                mesh.box("Built_Beam", p, axes, (s, -0.2, -wide), (s + 0.2, -0.06, wide), tint=OLD_WOOD, grime=0.5)
            # Boarded walkway and rail beside the rails.
            mesh.box("Built_GreyBoard", p, axes, (0, -0.1, wide), (long, -0.05, wide + 0.75), tint=(1.6, 1.5, 1.4), grime=0.4)
            for s in np.arange(0, long, 0.95 if near else 3.8):
                mesh.box("Built_Metal", p + axes[0] * s + axes[2] * (wide + 0.7), np.stack([axes[2], UP, unit(np.cross(axes[2], UP))]), (-0.02, -0.2, -0.02),
                         (0.02, 1.05, 0.02), tint=ZINC)
            for y in (0.35, 0.7, 1.05):
                mesh.box("Built_Metal", p, axes, (0, y - 0.02, wide + 0.68), (long, y + 0.02, wide + 0.72), tint=ZINC)
            if clear > 2.4:
                viaduct(mesh, p, axes, long, wide, k)
                if k % 4 == 1:
                    pier(mesh, p, axes, wide, here - middle[1] - 1.5)
            else:
                low = min(clear, 0.4)
                mesh.box("Built_Ashlar", p, axes, (0, -max(1.2, low + 2.0), -wide - 0.1), (long, -0.2, wide + 0.1), tint=(1.2, 1.2, 1.2), grime=0.5, moss=0.5)
        yield mesh, middle


def viaduct(mesh, p, axes, long, wide, k):
    """Two riveted lattice girders, tied across."""
    deep, half = 1.7, wide - 0.25
    for s in (-half, half):
        for y in (-0.22, -0.22 - deep):
            mesh.box("Built_Metal", p, axes, (0, y - 0.16, s - 0.09), (long, y, s + 0.09), tint=IRON)
        bays = 2
        for bay in range(bays):
            a, b = long * bay / bays, long * (bay + 1) / bays
            mesh.box("Built_Metal", p, axes, (a - 0.05, -0.3 - deep, s - 0.05), (a + 0.05, -0.3, s + 0.05), tint=IRON)
            for start, end in (((a, -0.3 - deep), (b, -0.3)), ((a, -0.3), (b, -0.3 - deep))):
                base = p + axes[0] * start[0] + axes[1] * start[1]
                run = axes[0] * (end[0] - start[0]) + axes[1] * (end[1] - start[1])
                way = unit(run)
                turned = np.stack([way, unit(np.cross(axes[2], way)), axes[2]])
                mesh.box("Built_Metal", base, turned, (0, -0.04, s - 0.03), (np.linalg.norm(run), 0.04, s + 0.03), tint=IRON)
    mesh.box("Built_Metal", p, axes, (-0.05, -0.4 - deep, -half), (0.05, -0.28 - deep, half), tint=IRON)
    mesh.box("Built_Metal", p, axes, (-0.05, -0.4, -half), (0.05, -0.28, half), tint=IRON)


def pier(mesh, p, axes, wide, foot):
    level = unit(np.array([axes[0][0], 0, axes[0][2]]))
    upright = np.stack([level, UP, np.cross(level, UP)])
    top = p[1] - 2.35
    count = max(1, int(np.ceil((top - foot) / 2.2)))
    for k in range(count):
        a, b = foot + (top - foot) * k / count, foot + (top - foot) * (k + 1) / count
        grow = 0.09 * (count - k - 1)
        mesh.box("Built_Ashlar", np.array([p[0], 0, p[2]]), upright, (-0.8 - grow, a, -wide - grow), (0.8 + grow, b, wide + grow), tint=(1.1, 1.1, 1.1), grime=0.8,
                 moss=0.55)
    mesh.box("Built_Limestone", np.array([p[0], 0, p[2]]), upright, (-0.95, top, -wide - 0.15), (0.95, top + 0.3, wide + 0.15), tint=(1.1, 1.1, 1.1), grime=0.6, moss=0.4)


def cars(ground, near):
    """Both cars, just before they meet at the loop."""
    size = float(np.linalg.norm(TRACK[1] - TRACK[0]))
    for number, t in ((1, 0.36), (2, 0.64)):
        yield car(number, t), track(t) + frame(t)[2] * apart(t, size) * (1 if number == 1 else -1)


def car(number, t):
    """An open-sided car: red panels, cream roof, benches across. It lies along the slope at its place on the line."""
    mesh = Mesh(90 + number)
    axes = frame(t)
    size, half, high = 8.6, 1.12, 2.55
    box = lambda skin, low, high_, tint, **k: mesh.box(skin, np.zeros(3), axes, low, high_, tint=tint, **k)
    a, b = -size / 2, size / 2
    box("Built_Metal", (a + 0.4, 0.12, -0.75), (b - 0.4, 0.5, 0.75), IRON)
    for x in (a + 1.7, b - 1.7):
        for s in (-0.5, 0.5):
            c = axes[0] * x + axes[1] * 0.42 + axes[2] * s
            mesh.tube("Built_Metal", [c - axes[2] * 0.05, c + axes[2] * 0.05], 0.34, 16, tint=IRON)
    box("Built_GreyBoard", (a, 0.5, -half), (b, 0.58, half), (1.6, 1.5, 1.4))
    bays = 6
    for s in (-1, 1):
        z = sorted((s * half, s * (half - 0.05)))
        box("Built_Paint", (a, 0.42, z[0]), (b, 1.38, z[1]), RED)
        for y in (0.55, 1.28):
            box("Built_Paint", (a + 0.1, y, s * half - 0.008), (b - 0.1, y + 0.022, s * half + 0.008), swatch("E8DFC2"))
        box("Built_Beam", (a, 1.38, z[0] - 0.02), (b, 1.44, z[1] + 0.02), (0.7, 0.45, 0.3))
        box("Built_Paint", (a, high - 0.22, z[0]), (b, high, z[1]), RED)
        for k in range(bays + 1):
            x = a + size * k / bays
            box("Built_Paint", (np.clip(x - 0.04, a, b - 0.08), 0.42, z[0] - 0.012), (np.clip(x + 0.04, a + 0.08, b), high, z[1] + 0.012), RED)
    for x in (a, b - 0.05):
        box("Built_Paint", (x, 0.42, -half), (x + 0.05, 1.5, half), RED)
        box("Built_Paint", (x, high - 0.3, -half), (x + 0.05, high, half), RED)
        for s in (-half, -0.4, 0.4 - 0.07, half - 0.07):
            box("Built_Paint", (x, 1.5, s), (x + 0.05, high - 0.3, s + 0.07), RED)
        for low, top in ((-half + 0.07, -0.4), (-0.33, 0.33), (0.4, half - 0.07)):
            corners = [np.array([x + 0.025, y, z]) @ axes for y, z in ((1.5, low), (1.5, top), (high - 0.3, top), (high - 0.3, low))]
            mesh.quads("Built_Window", [corners], [[[0.3, 0], [0.7, 0], [0.7, 1], [0.3, 1]]], seed=0.1)
    for k in range(bays):
        x = a + size * (k + 0.5) / bays
        box("Built_NewBoard", (x - 0.22, 0.95, -half + 0.08), (x + 0.22, 1.0, half - 0.08), (1.3, 1.1, 0.8))
        box("Built_NewBoard", (x + 0.2, 1.0, -half + 0.08), (x + 0.24, 1.5, half - 0.08), (1.3, 1.1, 0.8))
    # A bowed roof with a white edge.
    turn = np.linspace(-1, 1, 11)
    rim = np.stack([turn * (half + 0.16), high + 0.16 * (1 - turn**2)], 1)
    shape = shapely.Polygon(np.concatenate([rim, (rim - [0, 0.06])[::-1]]))
    mesh.prism("Built_Paint", shape, axes[0] * (a - 0.35), -axes[2], axes[1], size + 0.7, tint=CREAM, grime=0.3)
    for s in (-1, 1):
        panel = Panel(axes[0] * s, axes[1], axes[2] * s, half)
        ornament.lettering(mesh, panel, str(number), 0, 0.72, 0.36, swatch("E8DFC2"))
    return mesh


class Panel:
    """The side of a car as a wall that letters can stand on."""

    def __init__(self, u, v, n, out):
        self.u, self.v, self.n, self.out = u, v, n, out

    def at(self, u, v, d):
        return self.u * u + self.v * v + self.n * (self.out + d)


def footbridge(ground, near):
    """A timber deck on two steel girders across the gorge below the hotel's falls."""
    a, b = np.array([3701.0, 0, -1980.0]), np.array([3727.0, 0, -1980.0])
    level = 115.4
    middle = (a + b) / 2 + level * UP
    mesh = Mesh(77)
    along = unit(b - a)
    axes = np.stack([along, UP, np.cross(along, UP)])
    half, size = 0.95, np.linalg.norm(b - a)
    start = -along * size / 2
    for s in (-0.7, 0.7):
        mesh.box("Built_Metal", start, axes, (0, -0.75, s - 0.02), (size, -0.12, s + 0.02), tint=IRON)
        for y in (-0.77, -0.14):
            mesh.box("Built_Metal", start, axes, (0, y, s - 0.12), (size, y + 0.03, s + 0.12), tint=IRON)
    for s in np.arange(0, size, 0.2 if near else size):
        lean = mesh.random.normal(0, 0.006)
        mesh.box("Built_GreyBoard", start, axes, (s + 0.006, -0.08 + lean, -half), (s + (0.188 if near else size), -0.02 + lean, half), tint=tuple(np.array([1.7, 1.6, 1.5]) * mesh.random.uniform(0.8, 1.1)), moss=0.2)
    for s in (-half + 0.05, half - 0.05):
        for x in np.linspace(0.1, size - 0.1, int(size / 1.7)):
            mesh.box("Built_Beam", start, axes, (x - 0.055, -0.4, s - 0.055), (x + 0.055, 1.12, s + 0.055), tint=OLD_WOOD, moss=0.2)
        for y in (0.35, 0.7, 1.08):
            mesh.box("Built_Beam", start, axes, (0, y - 0.05, s - 0.035), (size, y + 0.05, s + 0.035), tint=OLD_WOOD, moss=0.15)
    for end, way in ((0, 1), (size, -1)):
        x = sorted((end - way * 2.5, end + way * 0.9))
        mesh.box("Built_Rubble", start, axes, (x[0], -16, -1.5), (x[1], -0.78, 1.5), moss=0.6, grime=0.8)
        mesh.box("Built_Limestone", start, axes, (x[0], -0.78, -1.6), (x[1], -0.1, 1.6), moss=0.5, grime=0.6)
    yield mesh, middle


def road_wall(ground, near, pieces=3):
    """East of the village quay the lakeside road stands on a stone wall in the water, with a coping and an iron rail."""
    xs = np.arange(-446.0, -318.0, 3.0)
    zs = []
    for x in xs:
        z = np.arange(380, 640, 0.5)
        h = ground.height(np.full_like(z, x), z)
        land = np.flatnonzero((h[:-6] > 0.9) & (h[5:-1] > 1.2))
        zs.append(z[land[0]])
    kernel = np.ones(5) / 5
    zs = np.convolve(np.pad(zs, 2, mode="edge"), kernel, "valid") - 0.5
    line = np.stack([xs, 0 * xs, zs], 1)
    inland = np.gradient(line, axis=0)
    out = unit(np.cross(unit(inland), UP)) * -1
    back = line - out * 1.6
    tops = np.convolve(np.pad(ground.height(back[:, 0], back[:, 2]), 2, mode="edge"), kernel, "valid") + 0.12
    share = np.linspace(0, len(line) - 1, pieces + 1).astype(int)
    for lo, hi in zip(share[:-1], share[1:]):
        middle = line[(lo + hi) // 2]
        mesh = Mesh(60 + lo)
        run = 0.0
        for k in range(lo, hi):
            p, q = line[k] - middle, line[k + 1] - middle
            long = np.linalg.norm(q - p)
            batter = 0.3
            corners = [q + out[k + 1] * batter - 1.6 * UP, p + out[k] * batter - 1.6 * UP, p + tops[k] * UP, q + tops[k + 1] * UP]
            uv = np.array([[-run - long, -1.6], [-run, -1.6], [-run, tops[k]], [-run - long, tops[k + 1]]]) / 3.4
            normal = np.cross(corners[1] - corners[0], corners[3] - corners[0])
            if normal @ out[k] < 0:
                corners, uv = corners[::-1], uv[::-1]
            mesh.quads("Built_Ashlar", [corners], [uv], tint=(1.25, 1.27, 1.3), grime=0.8, moss=0.5)
            way = unit(q - p + (tops[k + 1] - tops[k]) * UP)
            axes = np.stack([way, unit(np.cross(np.cross(way, UP), way)), unit(np.cross(way, UP))])
            s = 1 if axes[2] @ out[k] > 0 else -1
            for x in np.arange(0, long - 0.1, long / 2):
                mesh.box("Built_Limestone", p + tops[k] * UP, axes, (x + 0.006, -0.02, -0.55 * s), (x + long / 2 - 0.006, 0.2, 0.09 * s), tint=(1.15, 1.15, 1.15), moss=0.45, grime=0.5)
            run += long
        rail = line[lo : hi + 1] - middle + (tops[lo : hi + 1, None] + 0.18) * UP - out[lo : hi + 1] * 0.2
        ornament.railing(mesh, rail, 0.95, 0.14 if near else 9, near=False, tint=(0.09, 0.12, 0.1))
        yield mesh, middle
