"""Two timber cars for the Giessbach line. Posts stay upright. The cornice follows the gradient."""

import numpy as np
import shapely

import ornament
from mesh import Mesh, swatch, unit
from surveyed import UP

IRON = swatch("383634")
TYRE = swatch("817771")
HONEY = (1.61, 0.94, 0.54)
CREAM = swatch("E8E2CE")
BRASS = swatch("C89240")
PAINT, METAL, WOOD = "Built_Paint", "Built_Metal", "Built_Beam"


class Panel:
    def __init__(self, point, across, normal):
        self.origin, self.u, self.n = point, across, normal

    def at(self, u, v, d):
        return self.origin + self.u * u + UP * v + self.n * d


class Car:
    def __init__(self, number, frame, near):
        self.number, self.near = number, near
        self.mesh = Mesh(90 + number)
        self.frame = frame
        self.grade = frame[0, 1] / frame[1, 1]
        self.level = np.stack([unit(np.cross(UP, frame[2])), UP, frame[2]])
        self.body, self.edge = ((swatch("164735"), swatch("D2A15A")) if number == 1 else
                                (swatch("B31810"), swatch("DE3322")))

    def at(self, x, y, z):
        return np.array([x - self.grade * (y - 0.6), y, z]) @ self.frame

    def box(self, skin, tint, low, high, **look):
        self.mesh.box(skin, np.zeros(3), self.frame, low, high, tint=tint, **look)

    def bar(self, tint, path, radius, sides=8, skin=METAL):
        self.mesh.tube(skin, [self.at(*p) for p in path], radius, sides, tint=tint)

    def running_gear(self):
        for z in (-0.71, 0.71):
            self.box(METAL, IRON, (-4.76, 0.31, z - 0.043), (4.76, 0.56, z + 0.043), grime=0.55)
            if self.near:
                for y in (0.30, 0.54):
                    self.box(METAL, TYRE, (-4.76, y, z - 0.075), (4.76, y + 0.021, z + 0.075))
        for x in np.arange(-4.5, 4.6, 0.75 if self.near else 3):
            self.box(METAL, IRON, (x - 0.05, 0.46, -0.98), (x + 0.05, 0.57, 0.98))
        for x in (-2.98, 2.98):
            hub = np.array([x, 0.38, 0]) @ self.frame
            axle = lambda z: hub + z * self.frame[2]
            turn = lambda z, r, tint: self.mesh.tube(METAL, [axle(i) for i in z], r, 28 if self.near else 10, tint=tint)
            turn([-0.8, 0.8], 0.078, IRON)
            for sign in (-1, 1):
                # Abt wheels have two flanges on the outer side and a broad plain tyre on the other.
                guided = (self.number == 1) == (sign > 0)
                shape = [0.42, 0.44, 0.45, 0.55, 0.56, 0.58] if guided else [0.38, 0.62]
                radius = [0.319, 0.319, 0.29, 0.29, 0.319, 0.319] if guided else 0.29
                turn(np.array(shape) * sign, radius, TYRE)
                if not self.near:
                    continue
                turn(np.array([0.57, 0.64]) * sign, [0.226, 0.19], IRON)
                turn(np.array([0.77, 0.84]) * sign, [0.11, 0.086], TYRE)
                for i in range(4):
                    z = 0.83 * sign
                    length = 0.36 - 0.05 * i
                    y = 0.41 + i * 0.026
                    self.box(METAL, IRON, (x - length, y, z - 0.035), (x + length, y + 0.018, z + 0.035))
            if self.near:
                turn([-0.032, 0.032], 0.245, IRON)
                for angle in np.arange(16) * np.pi / 8:
                    radial = np.cos(angle) * self.frame[0] + np.sin(angle) * self.frame[1]
                    axes = np.stack([radial, np.cross(self.frame[2], radial), self.frame[2]])
                    self.mesh.box(METAL, hub, axes, (0.235, -0.019, -0.03), (0.284, 0.019, 0.03), tint=TYRE)
        for s in (-1, 1):
            self.box(METAL, IRON, (s * 4.98, 0.18, -0.11), (s * 4.0, 0.36, 0.11))
            self.box(METAL, TYRE, (s * 4.8, 0.14, -0.14), (s * 4.95, 0.2, 0.14))

    def bench(self, x):
        base = self.at(x, 0.73, 0)
        def slat(a, b, tint=HONEY, skin=WOOD):
            self.mesh.box(skin, base, self.level, a, b, tint=tint, grime=0.22)
        slat((-0.52, -0.15, -0.93), (0.52, -0.08, 0.93))
        if not self.near:
            slat((0.03, 0.29, -0.92), (0.46, 0.35, 0.92))
            slat((0.41, 0.35, -0.92), (0.47, 0.86, 0.92))
            return
        for i in range(7):
            a = 0.005 + i * 0.061
            y = 0.324 + 0.0019 * (i - 3) ** 2
            tone = tuple(np.array(HONEY) * self.mesh.random.uniform(0.83, 1.16))
            slat((a, y, -0.905), (a + 0.057, y + 0.026, 0.905), tone)
            c = 0.38 + i * 0.073
            slat((0.42 + i * 0.009, c, -0.905), (0.446 + i * 0.009, c + 0.067, 0.905), tone)
        for z in (-0.76, 0, 0.76):
            slat((0.025, -0.095, z - 0.022), (0.075, 0.33, z + 0.022), IRON, METAL)
            slat((0.45, -0.095, z - 0.021), (0.499, 0.88, z + 0.021), IRON, METAL)
            slat((0.002, 0.281, z - 0.018), (0.469, 0.326, z + 0.018), IRON, METAL)
            for y in (0.409, 0.85):
                p = base + [0, y, 0] + z * self.level[2] + (0.413 if y < 0.5 else 0.465) * self.level[0]
                self.mesh.tube(METAL, [p, p + 0.011 * self.level[0]], 0.008, 8, tint=BRASS)

    def curtain(self, x, side):
        # A cinched pair of pleated canvas curtains at each upright.
        y = np.array([1.42, 1.49, 1.85, 1.91, 2.34, 2.74, 2.8])
        width = np.array([0.13, 0.11, 0.045, 0.05, 0.09, 0.154, 0.154])
        s, t = np.meshgrid(np.linspace(-1, 1, 23), np.arange(len(y)))
        pleat = np.sin(s * 5.5 * np.pi + 0.09 * t)
        z = (0.928 + 0.022 * pleat + 0.008 * s) * side
        p = np.stack([x + s * width[t] - self.grade * (y[t] - 0.6), y[t], z], 2) @ self.frame
        dy, dx = np.gradient(p, axis=(0, 1))
        n = unit(np.cross(dx, dy)) * side
        k = (t[:-1, :-1] * s.shape[1] + np.arange(s.shape[1] - 1)).ravel()
        f = (k[:, None] + [0, 1, 24, 0, 24, 23]).reshape(-1, 3)
        uv = np.stack([s * 0.22, y[t]], 2)
        self.mesh.add(PAINT, p.reshape(-1, 3), n.reshape(-1, 3), uv.reshape(-1, 2), f[:, ::side],
                      tint=swatch("236465"), grime=0.23)
        self.bar(CREAM, [(x - 0.064, 1.88, side * 0.962), (x, 1.88, side * 0.875),
                         (x + 0.064, 1.88, side * 0.962)], 0.014)

    def sides(self):
        bays = np.linspace(-3.96, 3.96, 8)
        for a, b in zip(bays, bays[1:]):
            self.bench((a + b) / 2)
        for s in (-1, 1):
            for x in bays:
                base = self.at(x, 0.57, 0.974 * s)
                self.mesh.box(PAINT, base, self.level, (-0.035, -0.01, -0.036), (0.035, 2.39, 0.036), tint=self.edge)
                if self.near:
                    self.curtain(x, s)
                    self.bar(BRASS, [(x, y, z * s) for y, z in ((1.49, 1.0), (1.52, 1.043), (1.79, 1.043), (1.82, 1.0))], 0.012)
            for a, b in zip(bays, bays[1:]):
                # Tongue and groove infill panels between the upright door stiles.
                p = [self.at(x, y, 0.974 * s) for x, y in ((a, 0.59), (b, 0.59), (b, 1.46), (a, 1.46))]
                self.mesh.quads(PAINT, [p[::s]], [[[0, 0], [1.1, 0], [1.1, 0.86], [0, 0.86]]], tint=self.body)
                if self.near:
                    for x in np.linspace(a, b, 10)[1:-1]:
                        self.bar(tuple(np.array(self.body) * 0.56), [(x, y, s * 0.976) for y in (0.65, 1.4)], 0.004, 4, PAINT)
                    for y in (0.72, 1.29):
                        self.bar(TYRE, [(a + 0.034, y, s * 1.01), (a + 0.034, y + 0.078, s * 1.01)], 0.013)
                    self.bar(BRASS, [(b - 0.062, 1.34, s * 0.972), (b - 0.062, 1.34, s * 1.024),
                                     (b - 0.177, 1.34, s * 1.024)], 0.014)
            for y, height, tint in ((0.54, 0.098, self.edge), (1.39, 0.065, self.edge), (2.71, 0.121, self.edge)):
                shift = self.grade * (y - 0.6)
                self.box(PAINT, tint, (-3.99 - shift, y, 0.974 * s - 0.044), (3.99 - shift, y + height, 0.974 * s + 0.044))
            self.bar(HONEY, [(-3.99, 1.46, s * 0.971), (3.99, 1.46, s * 0.971)], 0.033, 10, WOOD)

    def ends(self):
        for s in (-1, 1):
            x = s * 4.65
            base = self.at(x, 0.58, 0)
            rail = CREAM if self.number == 2 else self.edge
            for z in (-0.954, 0.954):
                self.bar(rail, [(x, 0.57, z), (x, 2.84, z)], 0.023)
                self.bar(rail, [(x, 1.44, z), (3.96 * s, 1.44, z)], 0.026)
                if self.near:
                    for h in (-1, 1):
                        self.bar(rail, [(x, 1 + h * 0.4, z), (3.96 * s, 1 - h * 0.4, z)], 0.013)
            self.bar(HONEY, [(x, 1.45, -0.99), (x, 1.45, 0.99)], 0.037, 10, WOOD)
            if self.number == 2:
                gate = self.at(s * 3.96, 0.58, 0)
                self.mesh.box(PAINT, gate, self.level, (-0.039, 0, -0.956), (0.039, 0.95, 0.956), tint=self.body)
                self.mesh.box(WOOD, gate, self.level, (-0.054, 0.95, -0.97), (0.054, 1.0, 0.97), tint=HONEY)
            if self.number == 1:
                self.mesh.box(PAINT, base, self.level, (-0.019, 0, -0.957), (0.019, 0.901, 0.957), tint=self.body)
                for z in np.linspace(-0.95, 0.95, 5):
                    self.mesh.box(PAINT, base, self.level, (-0.024, 0, z - 0.023), (0.024, 0.923, z + 0.023), tint=rail)
            else:
                for z in np.linspace(-0.96, 0.96, 5)[:-1]:
                    for end in (0, 0.48):
                        self.bar(rail, [(x, 0.6, z + end), (x, 1.43, z + 0.48 - end)], 0.013, 5)
                self.mesh.box(PAINT, base, self.level, (-0.025, 0.16, -0.348), (0.025, 0.72, 0.348), tint=self.body)
            if self.near:
                panel = Panel(base + self.level[0] * s * 0.019, -self.frame[2] * s, s * self.level[0])
                ornament.lettering(self.mesh, panel, str(self.number), -0.687 if self.number == 1 else 0,
                                   0.4 if self.number == 1 else 0.3, 0.18 if self.number == 1 else 0.275, CREAM)
                for z in (-0.845, 0.845):
                    self.bar(IRON, [(x + s * d, 0.69, z) for d in (0, 0.12)], 0.087, 16)
                    self.bar(CREAM, [(x + s * d, 0.69, z) for d in (0.118, 0.145)], [0.076, 0.054], 16, "Built_Gloss")

    def build(self):
        self.running_gear()
        self.box("Built_NewBoard", HONEY, (-4.73, 0.54, -1.026), (4.73, 0.625, 1.026), grime=0.34)
        self.sides()
        self.ends()
        turn = np.linspace(-1, 1, 31 if self.near else 7)
        rim = np.stack([turn * 1.052, 2.88 + 0.167 * (1 - turn**2)], 1)
        for x in [None, *np.linspace(-4.65, 4.65, 10)] if self.near else [None]:
            roof = x is None
            strip = rim if roof else rim - [0, 0.052]
            shape = shapely.Polygon(np.concatenate([strip, (strip - [0, 0.062])[::-1]]))
            start = self.at(-4.77 if roof else x, 2.86, 0) - self.frame[1] * 2.86
            self.mesh.prism(PAINT, shape, start, -self.frame[2], self.frame[1], 9.56 if roof else 0.056,
                            tint=CREAM if roof else self.edge, grime=0.27)
        if self.near:
            # Standing seams of the zinc roof and bolts through each end of the curved bows.
            for r in np.linspace(-0.9, 0.9, 13):
                y = 2.88 + 0.167 * (1 - r * r)
                self.bar(CREAM, [(x, y - self.grade * 0.006, r * 1.052) for x in (-4.69, 4.75)], 0.006, 6)
            for x in np.linspace(-4.65, 4.65, 10):
                for s in (-1, 1):
                    self.bar(TYRE, [(x, 2.789, s * z) for z in (1.043, 1.059)], 0.016)
        for s in (-1, 1):
            self.bar(self.edge, [(x, 2.84, 1.03 * s) for x in (-4.77, 4.79)], 0.032, 10, PAINT)
        if self.near:
            self.mesh.shade(-4, fine=True)
        return self.mesh
