"""Plants of damp limestone and the shallow lake bed. All sizes in metres."""

import numpy as np

import stock
from cards import UP, Bush, Painting, arch, leaf, ring
from herbs import oval
from limestone import surface

FRONDS = [(0, 0, 2, 16), (2, 0, 4, 16), (4, 0, 6, 16)]
LEAVES = [(6, 0, 11, 6), (11, 0, 16, 6), (6, 6, 11, 12)]
CANE, THREAD, SHOOT = (6, 12, 7, 16), (7, 12, 8, 16), (8, 12, 10, 16)
MOSS, SHELL = (11, 6, 16, 11), (11, 11, 16, 16)


def paint():
    p = Painting(472)
    for cell, green in zip(FRONDS, [(57, 83, 23), (81, 100, 31), (43, 69, 25)]):
        t = np.linspace(.01, .93, 120)
        half = .42 * np.minimum(1., t * 3.8) ** .6 * (.92 + .07 * np.sin(64 * t))
        edge = list(zip(.5 - half, t)) + [(.34, .96), (.5, .90), (.66, .96)] + list(zip(.5 + half[::-1], t[::-1]))
        p.shape(cell, edge, green)
        for side in (-1, 1):
            for h in np.linspace(.09, .91, 47):
                end = .5 + side * np.interp(h, t, half) * .95
                p.line(cell, [(.5, h), (end, h - .034)], p.shade(np.add(green, 8), 6), 3, 170)
        p.line(cell, [(.5, .018), (.5, 1)], np.add(green, 28), 13)
    for cell, green in zip(LEAVES, [(43, 66, 18), (63, 78, 29), (78, 92, 37)]):
        oval(p, cell, green, np.add(green, 21), .062)
    for cell, base in [(CANE, (79, 54, 26)), (THREAD, (76, 88, 32)), (MOSS, (53, 67, 17)), (SHELL, (164, 151, 122))]:
        p.shape(cell, [(0, 0), (1, 0), (1, 1), (0, 1)], base)
    for i in range(21):
        root = p.rng.uniform(.08, .92)
        p.line(SHOOT, [(root, 1), (.5 + (root - .5) * .84, p.rng.uniform(.015, .42))],
               p.shade((82, 103, 27)), 13, 155 + i * 4)
    for i in range(30):
        t = np.linspace(-.5, .5, 42)
        p.line(SHELL, list(zip(t + .5, .19 + .022 * i + t**2 * .42)), p.shade((146, 130, 105)), 4, 175)
    p.finish("Margin")


def hart(rows):
    bush = Bush()
    rng = np.random.default_rng(43)
    for i in range(15):
        angle = i * 2.4
        length = rng.uniform(.32, .44)
        side = np.cross(ring(angle), UP)
        # Keep the arc length and the tip position as the outer fronds droop.
        curve = arch(np.zeros(3), angle, length, .16 + i * .05, .22 + i * .058, 19)
        t = np.linspace(0, 1, 19)
        curve += side * (.009 * np.sin(t * 8 + angle) * t)[:, None]
        curve *= length / np.linalg.norm(np.diff(curve, axis=0), axis=1).sum()
        spots = ring(angle) * .016 + curve[np.linspace(0, 18, rows).round().astype(int)]
        t = np.linspace(0, 1, rows)
        wide = rng.uniform(.045, .058) * (1 - .18 * t)
        bush.strip(spots, wide, side, FRONDS[i % 3], UP)
    return bush.done()


def bramble(level):
    bush = Bush()
    rng = np.random.default_rng(56)
    for i in range(6):
        a = i * 2.4 + rng.uniform(-.25, .25)
        side = np.cross(ring(a), UP)
        spots = arch(ring(a) * .04, a, rng.uniform(.68, 1.03), .38 + i * .07, .59 + i * .08, 11)
        bush.strip(spots, np.linspace(.009, .003, 11), side, CANE, UP)
        for j in range(2, 11):
            angle = a + (-1 if j % 2 else 1) * rng.uniform(.8, 1.5)
            joint = spots[j] + .068 * ring(angle) + UP * .038
            if level == 2 and j % 2:
                continue
            bush.strip([spots[j], joint], [.0045, .003], np.cross(ring(angle), UP), CANE, UP)
            for k in range((5, 3, 1)[level]):
                way = ring(angle + (0, -.83, .83, -1.47, 1.47)[k])
                length = (.102 if k == 0 else .081 if k < 3 else .062) * (1, 1.17, 2)[level]
                leaf(bush, joint, way + UP * (.55 - .12 * k), UP, length, length * .73,
                     LEAVES[(i + j + k) % 3], (5, 3, 2)[level], .38)
    return bush.done()


def chara(level):
    """Short branchlets in whorls at each node of the lime-coated stems."""
    bush = Bush()
    rng = np.random.default_rng(841)
    for k in range((13, 8, 5)[level]):
        a = k * 2.4
        root = ring(a) * rng.uniform(.03, .18)
        spots = arch(root, a, rng.uniform(.21, .43), .24, .11, 9)
        bush.strip(spots, np.full(9, .002 + .0012 * level), ring(a + 1.57), THREAD)
        for j in range(8, 1, -(level + 1)):
            count = (7, 5, 3)[level]
            for i in range(count):
                angle = a + j * 2.18 + i * 2 * np.pi / count
                length = .032 + .022 * np.sin(j * .44)
                tip = spots[j] + length * (ring(angle) + UP * (.2 + .09 * j))
                bush.strip([spots[j], tip], [.0024 * (1 + level), .001 * (1 + level)], ring(angle + 1.57), THREAD)
    return bush.done()


def pebble(bush, centre, radii, divisions, cell, seed):
    rays, faces = surface(divisions)
    q = rays / np.linalg.norm(rays, axis=1, keepdims=True)
    normal = q / radii
    normal /= np.linalg.norm(normal, axis=1, keepdims=True)
    place = centre + q * radii * (1 + .052 * np.sin(q[:, :1] * 8 + q[:, 2:] * 5 + seed))
    left, top, right, bottom = cell
    uv = ([left, top] + (.5 + .46 * q[:, ::2]) * [right - left, bottom - top]) / 16
    bush.mesh(np.column_stack([place, normal, uv]), faces)


def moss(level):
    bush = Bush()
    for i in range(7):
        a = i * 2.4
        centre = ring(a) * .15 * np.sqrt(i / 6)
        radii = np.array([.104, .071, .095]) * (1 - i * .065)
        pebble(bush, centre, radii, (6, 3, 2)[level], MOSS, i)
        rng = np.random.default_rng(i)
        for j in range((54, 12, 0)[level]):
            h = rng.uniform(.2, 1)
            direction = UP * h + ring(j * 2.4) * np.sqrt(1 - h**2)
            pos = centre + direction * radii * .88
            bush.strip([pos, pos + direction * .022], [.018, .018], ring(j * 2.4 + 1.57), SHOOT, UP)
    return bush.done()


def shells(level):
    bush = Bush()
    for i in range(3):
        pos = ring(i * 2.15) * (.037 + .011 * i)
        pebble(bush, pos, np.array([.022, .009, .014]) * (1 - .14 * i), (6, 3, 2)[level], SHELL, i)
    return bush.done()


if __name__ == "__main__":
    paint()
    stock.write_model("Hartstongue", [hart(n) for n in (19, 8, 4)], "Margin")
    for name, build in [("Bramble", bramble), ("Chara", chara), ("Cushion", moss), ("Shells", shells)]:
        stock.write_model(name, [build(i) for i in range(3)], "Margin")
