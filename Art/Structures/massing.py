"""A light version of a house, for the villages seen from across the water: walls, roof, flat windows and shutters."""

import numpy as np
import shapely

from house import House, spread
from joinery import CREAM, Wall
from surveyed import UP

PANE = [[0, 0], [1, 0], [1, 1], [0, 1]]


class Massing(House):
    """Without `trim` it keeps only walls, roof and glass, for villages kilometres away."""

    trim = True

    def build(self):
        gables = self.gables()
        for plane in self.building.walls:
            self.furnish(Wall(self.mesh, plane, False), plane is gables)
        look = self.style.roof
        for piece in self.building.roofs:
            shape = piece.shape.simplify(0.15)
            if piece.n[1] < 0.05 or shape.area < 1:
                continue
            if self.trim:
                self.mesh.prism(look.skin, shape, piece.at([0, 0]) - 0.12 * piece.n, piece.u, piece.v, 0.18, tint=look.tint, moss=look.moss)
            else:
                self.mesh.sheet(look.skin, shape, piece.at([0, 0]), piece.u, piece.v, 0, tint=look.tint, moss=look.moss)
        if not self.building.walls:
            self.posts()
        if self.trim and self.style.chimneys and len(self.building.roofs) > 1:
            self.chimney(0)
        return self.mesh

    def furnish(self, wall, show):
        style = self.style
        a, foot, b, top = wall.shape.bounds
        floors = self.level + 0.25 + style.storey * np.arange(12)
        wide, high = style.window
        for k, floor in enumerate(floors[(floors < top - 1.6) & (floors > foot - 1)] if style.windows and b - a > 2 else ()):
            sill = floor + style.storey - 0.42 - high
            for left in spread(b - a, max(style.pitch, 2 * wide + 0.4), wide, False):
                u = a + left
                p = wall.at(u + wide / 2, 0, 0.8)
                if not wall.room_for(u, sill, wide, high) or self.ground(p[0], p[2]) > sill - 0.15:
                    continue
                wall.holes.clear()
                if self.trim:
                    wall.face("Built_Paint", (u - 0.09, u + wide + 0.09), (sill - 0.09, sill + high + 0.09), 0.03, tint=CREAM)
                corners = [wall.at(x, y, 0.045) for x, y in ((u, sill), (u + wide, sill), (u + wide, sill + high), (u, sill + high))]
                self.mesh.quads("Built_Window", [corners], [PANE], moss=1)
                for x in (u - 0.52, u + wide + 0.1) if style.shutter and self.trim else ():
                    wall.face("Built_Paint", (x, x + 0.42), (sill, sill + high), 0.05, tint=style.shutter)
            if self.trim and show and style.balconies and k > 0 and b - a > 4:
                line = wall.shape.intersection(shapely.box(a, floor + 1.7, b, floor + 1.9)).bounds
                if len(line) == 4 and line[2] - line[0] > 2.6:
                    wall.box("Built_Beam", (line[0] + 0.1, line[2] - 0.1), (floor - 0.12, floor + 0.85), (0, 1.0), tint=style.balcony)
        self.surfaces(wall, min(self.level + 0.25 + style.storey * style.lower_floors, top + 1), a, b, foot, top)

    def surfaces(self, wall, lower_top, a, b, foot, top):
        shape = wall.shape.simplify(0.1)
        if foot < self.level + 1.5:
            deep = min(float(self.ground(*wall.at(u, 0)[[0, 2]])) for u in np.linspace(a, b, 5)) - 1
            west, _, east, _ = shape.intersection(shapely.box(a, foot, b, foot + 0.4)).bounds or (a, 0, b, 0)
            shape = shape.union(shapely.box(west, min(deep, foot), east, foot + 0.41)) if np.isfinite([west, east]).all() else shape
        for (skin, tint), low, high in ((self.style.lower, -1e3, lower_top), (self.style.upper, lower_top, 1e3)):
            part = shape.intersection(shapely.box(a - 1, low, b + 1, high))
            if not part.is_empty:
                self.mesh.sheet(skin, part, wall.at(0, 0), wall.u, UP, 0, tint=tint, grime=0.45)

    def posts(self):
        """An open shelter: the survey gives only its roof."""
        inner = self.building.foot.buffer(-0.3)
        if inner.is_empty:
            return
        for x, z in np.array(inner.minimum_rotated_rectangle.exterior.coords)[:4]:
            top = self.building.roof_height(x, z)
            foot = float(self.ground(x, z)) - 0.5
            if top > foot:
                self.mesh.box("Built_Beam", (x, 0, z), np.eye(3), (-0.09, foot, -0.09), (0.09, top, 0.09), tint=self.style.trim)


class Speck(Massing):
    trim = False
