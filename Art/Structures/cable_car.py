"""Two timber cars for the Giessbach line. Posts stay upright. The cornice follows the gradient."""

import numpy as np
import shapely

from mesh import Mesh, swatch, unit
from surveyed import UP

IRON = swatch("383634")
TYRE = swatch("817771")
HONEY = (1.61, 0.94, 0.54)
CREAM = swatch("E8E2CE")
PAINT, METAL, WOOD = "Built_Paint", "Built_Metal", "Built_Beam"


class Car:
    def __init__(self, number, frame):
        self.number = number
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
        for x in np.arange(-4.5, 4.6, 3):
            self.box(METAL, IRON, (x - 0.05, 0.46, -0.98), (x + 0.05, 0.57, 0.98))
        for x in (-2.98, 2.98):
            hub = np.array([x, 0.38, 0]) @ self.frame
            axle = lambda z: hub + z * self.frame[2]
            turn = lambda z, r, tint: self.mesh.tube(METAL, [axle(i) for i in z], r, 10, tint=tint)
            turn([-0.8, 0.8], 0.078, IRON)
            for sign in (-1, 1):
                # Abt wheels have two flanges on the outer side and a broad plain tyre on the other.
                guided = (self.number == 1) == (sign > 0)
                shape = [0.42, 0.44, 0.45, 0.55, 0.56, 0.58] if guided else [0.38, 0.62]
                radius = [0.319, 0.319, 0.29, 0.29, 0.319, 0.319] if guided else 0.29
                turn(np.array(shape) * sign, radius, TYRE)

    def bench(self, x):
        base = self.at(x, 0.73, 0)
        def slat(a, b, tint=HONEY, skin=WOOD):
            self.mesh.box(skin, base, self.level, a, b, tint=tint, grime=0.22)
        slat((-0.52, -0.15, -0.93), (0.52, -0.08, 0.93))
        slat((0.03, 0.29, -0.92), (0.46, 0.35, 0.92))
        slat((0.41, 0.35, -0.92), (0.47, 0.86, 0.92))

    def sides(self):
        bays = np.linspace(-3.96, 3.96, 8)
        for a, b in zip(bays, bays[1:]):
            self.bench((a + b) / 2)
        for s in (-1, 1):
            for x in bays:
                base = self.at(x, 0.57, 0.974 * s)
                self.mesh.box(PAINT, base, self.level, (-0.035, -0.01, -0.036), (0.035, 2.39, 0.036), tint=self.edge)
            for a, b in zip(bays, bays[1:]):
                # Tongue and groove infill panels between the upright door stiles.
                p = [self.at(x, y, 0.974 * s) for x, y in ((a, 0.59), (b, 0.59), (b, 1.46), (a, 1.46))]
                self.mesh.quads(PAINT, [p[::s]], [[[0, 0], [1.1, 0], [1.1, 0.86], [0, 0.86]]], tint=self.body)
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

    def roof(self):
        turn = np.linspace(-1, 1, 7)
        strip = np.stack([turn * 1.052, 2.88 + 0.167 * (1 - turn**2)], 1)
        shape = shapely.Polygon(np.concatenate([strip, (strip - [0, 0.062])[::-1]]))
        start = self.at(-4.77, 2.86, 0) - self.frame[1] * 2.86
        self.mesh.prism(PAINT, shape, start, -self.frame[2], self.frame[1], 9.56, tint=CREAM, grime=0.27)

    def outline(self):
        self.box(METAL, IRON, (-4.75, 0.18, -0.74), (4.75, 0.59, 0.74))
        self.box(PAINT, self.body, (-4.66, 0.56, -0.98), (4.66, 1.45, 0.98))
        for x in (-3.95, -1.32, 1.32, 3.95):
            for z in (-0.95, 0.95):
                self.mesh.box(PAINT, self.at(x, 1.45, z), self.level, (-0.05, 0, -0.04), (0.05, 1.55, 0.04), tint=self.edge)
        self.roof()
        outline, self.mesh = self.mesh, Mesh(90 + self.number)
        return outline

    def build(self):
        self.running_gear()
        self.box("Built_NewBoard", HONEY, (-4.73, 0.54, -1.026), (4.73, 0.625, 1.026), grime=0.34)
        self.sides()
        self.ends()
        self.roof()
        for s in (-1, 1):
            self.bar(self.edge, [(x, 2.84, 1.03 * s) for x in (-4.77, 4.79)], 0.032, 10, PAINT)
        return self.mesh
