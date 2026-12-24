"""Civil works: the Giessbach funicular, the footbridge over its gorge and the lakeside road's wall."""

import numpy as np

import ornament
import relief
from cable_car import Car
from mesh import Mesh, unit
from railway import END, START, IRON, ZINC, apart, frame, rails, ties, track
from surveyed import UP

OLD_WOOD = (0.75, 0.68, 0.6)


def funicular(ground, near, pieces=8, only=None):
    """The line in pieces, with a maintenance walk outside the passing loop."""
    for piece in range(pieces) if only is None else (only,):
        lo, hi = piece / pieces, (piece + 1) / pieces
        middle = track((lo + hi) / 2)
        mesh = Mesh(400 + piece)
        spans = [(lo, hi)]
        if lo == 0:
            spans.append((START, lo))
        if hi == 1:
            spans.append((hi, END))
        for a, b in spans:
            rails(mesh, middle, a, b, near)
            ties(mesh, middle, a, b, near)
        for k in range(10):
            t0, t1 = lo + (hi - lo) * k / 10, lo + (hi - lo) * (k + 1) / 10
            p, q = track(t0) - middle, track(t1) - middle
            axes = frame((t0 + t1) / 2)
            long = np.linalg.norm(q - p)
            here = float(ground.height(*(p + middle)[[0, 2]]))
            clear = p[1] + middle[1] - here
            wide = 1.14 + apart((t0 + t1) / 2)
            if clear > 2.4:
                viaduct(mesh, p, axes, long, wide, near)
                if k % 5 == 1:
                    pier(mesh, p, axes, wide, here - middle[1] - 1.5)
            else:
                mesh.box("Built_Ashlar", p, axes, (0, -2.55, -wide - 0.1), (long, -0.2, wide + 0.1),
                         tint=(1.2, 1.2, 1.2), grime=0.5, moss=0.5)
        yield mesh, middle


def viaduct(mesh, p, axes, long, wide, near):
    """Two riveted lattice girders, tied across."""
    deep, half = 1.7, wide - 0.25
    for s in (-half, half):
        for y in (-0.22, -0.22 - deep):
            mesh.box("Built_Metal", p, axes, (0, y - 0.16, s - 0.09), (long, y, s + 0.09), tint=IRON)
        bays = 3 if near else 1
        for bay in range(bays):
            a, b = long * bay / bays, long * (bay + 1) / bays
            mesh.box("Built_Metal", p, axes, (a - 0.05, -0.3 - deep, s - 0.05), (a + 0.05, -0.3, s + 0.05), tint=IRON)
            if near:
                for y in (-0.34, -0.27 - deep):
                    mesh.box("Built_Metal", p, axes, (a - 0.156, y - 0.115, s - 0.061),
                             (a + 0.156, y + 0.115, s + 0.061), tint=IRON)
                    for u in (-0.096, 0.096):
                        rivet = p + axes[0] * (a + u) + axes[1] * y + axes[2] * s
                        mesh.tube("Built_Metal", [rivet - axes[2] * 0.076, rivet + axes[2] * 0.076], 0.023, 6, tint=ZINC)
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


def cars():
    """Both cars just before they reach the passing loop."""
    for number, t in ((1, 0.36), (2, 0.64)):
        yield Car(number, frame(t)), track(t)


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


def road_wall(ground, near, pieces=3, only=None):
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
    for piece in range(pieces) if only is None else (only,):
        lo, hi = share[piece : piece + 2]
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
            look = dict(tint=(1.25, 1.27, 1.3), grime=0.8, moss=0.5)
            mesh.quads("Built_Ashlar", [corners], [uv], **look)
            if near:
                relief.revetment(mesh, corners, uv, look)
            way = unit(q - p + (tops[k + 1] - tops[k]) * UP)
            axes = np.stack([way, unit(np.cross(np.cross(way, UP), way)), unit(np.cross(way, UP))])
            s = 1 if axes[2] @ out[k] > 0 else -1
            for x in np.arange(0, long - 0.1, long / 2):
                mesh.box("Built_Limestone", p + tops[k] * UP, axes, (x + 0.006, -0.02, -0.55 * s), (x + long / 2 - 0.006, 0.2, 0.09 * s), tint=(1.15, 1.15, 1.15), moss=0.45, grime=0.5)
            run += long
        rail = line[lo : hi + 1] - middle + (tops[lo : hi + 1, None] + 0.18) * UP - out[lo : hi + 1] * 0.2
        ornament.railing(mesh, rail, 0.95, 0.14, near=near, tint=(0.09, 0.12, 0.1))
        yield mesh, middle
