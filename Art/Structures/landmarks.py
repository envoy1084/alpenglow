"""The buildings people know this shore by, each on its surveyed shape. Photographs: Wikimedia Commons."""

from dataclasses import replace

import numpy as np
import shapely

import facades
import joinery
import ornament
import roofing
from house import House, Style, spread
from joinery import CREAM
from mesh import swatch
from surveyed import UP

WHITE_PLASTER = (1.75, 1.75, 1.7)
OXBLOOD = swatch("75281F")
STONE = (1.55, 1.5, 1.38)


class Villa(House):
    """A house whose floors are given one by one: (sill, width, height, arched, pitch, balcony on every nth)."""

    floors = ()
    balcony_deep = 1.0

    def windows(self, wall, show, floors, a, b, foot, top):
        for sill, w, h, arch, pitch, every in self.floors:
            # The survey gives a separate wall patch above each recessed gallery.
            line = shapely.intersection(wall.shape, shapely.LineString([(a, sill + h / 2), (b, sill + h / 2)]))
            lefts = [run.bounds[0] - a + left for run in shapely.get_parts(line)
                     if run.length > w for left in spread(run.length, pitch, w, False)]
            for k, left in enumerate(lefts):
                u = a + left
                opening = shapely.box(u - 0.25, sill, u + w + 0.25, sill + h)
                if not wall.room_for(u, sill, w, h, 0.22) or any(opening.intersects(hole) for hole in wall.holes):
                    continue
                p = wall.at(u + w / 2, 0, 0.8)
                if self.ground(p[0], p[2]) > sill - 0.1:
                    continue
                joinery.window(wall, u, sill, w, h, self.style, arch)
                if isinstance(self, Seeburg) and self.near and sill > 10:
                    facades.stucco(wall, u, sill, w, h, arch, STONE)
                if self.style.shutter and not arch:
                    joinery.shutters(wall, u, sill, w, h, self.style)
                if every and self.faces_guests(wall) and (k + len(lefts) // 2) % every == 0 and wall.room_for(u, sill, w, h, 0.6):
                    self.perch(wall, u, sill, w)

    def faces_guests(self, wall):
        return True

    def perch(self, wall, u, sill, w):
        joinery.balcony(wall, (u - 0.55, u + w + 0.55), sill - 0.08, self.balcony_deep, self.style, self.style.flowers)


class Seeburg(Villa):
    """Schloss Seeburg, 1907: white stucco, arched main floor, slate mansard with dormers, roof terrace and spire."""

    dress = Style(lower=("Built_Plaster", WHITE_PLASTER), upper=("Built_Plaster", WHITE_PLASTER), lower_floors=9,
                  base=("Built_Ashlar", (1.35, 1.35, 1.4)), base_high=0.2, storey=4.6, frame=swatch("99A399"), casing=STONE, casing_wide=0.17,
                  hood=True, panes=2, reveal=0.2, sill=("Built_Plaster", STONE), reveal_tint=STONE, balcony=(0.05, 0.05, 0.055),
                  railing="iron", chimneys=0, flowers=False, balcony_skin="Built_Metal",
                  roof=roofing.Look("Built_Slate", (0.22, 0.27, 0.34), moss=0.12, trim=("Built_Plaster", STONE), boards=("Built_Plaster", STONE),
                                    gutter=("Built_Metal", (0.2, 0.22, 0.22))))
    floors = [(6.9, 0.8, 1.0, False, 2.6, 0), (10.9, 1.25, 2.7, True, 2.45, 0), (15.6, 1.15, 2.35, False, 2.45, 2)]

    def perch(self, wall, u, sill, w):
        a, b = u - 0.5, u + w + 0.5
        for y, d in ((-0.12, 1.02), (-0.22, 0.92)):
            wall.box("Built_Plaster", (a, b), (sill + y - 0.02, sill + y + 0.1), (0, d), tint=STONE, grime=0.6)
        for x in (a + 0.18, b - 0.38):
            shape = shapely.Polygon([(0, -0.22), (0.85, -0.22), (0.8, -0.38), (0.45, -0.52), (0.28, -0.85), (0, -1.0)])
            self.mesh.prism("Built_Plaster", shape, wall.at(x + 0.2, sill), wall.n, UP, 0.2, tint=STONE, grime=0.5)
        ring = [wall.at(a + 0.05, sill, 0), wall.at(a + 0.05, sill, 0.95), wall.at(b - 0.05, sill, 0.95), wall.at(b - 0.05, sill, 0)]
        ornament.railing(self.mesh, ring, 0.95, 0.16, near=self.near)
        if self.near:
            facades.ironwork(self.mesh, wall, a + 0.05, b - 0.05, sill)

    def surfaces(self, wall, lower_top, a, b, foot, top):
        super().surfaces(wall, lower_top, a, b, foot, top)
        if foot > 15 or b - a < 0.8:
            return
        top = min(top, 21.0)
        ornament.cornice(self, wall, top, STONE, 1.0 if top > 19 else 0.7)
        for y, high in ((10.0, 0.3), (14.75, 0.26)):
            if y < top - 1:
                wall.box("Built_Plaster", (a - 0.05, b + 0.05), (y, y + high), (0, 0.09), tint=STONE, grime=0.5)
        # Rusticated corners.
        for k, y in enumerate(np.arange(10.4, top - 1.2, 0.42) if self.near and b - a > 4 else ()):
            long = 0.62 if k % 2 else 0.42
            for u in ((a - 0.03, a + long), (b - long, b + 0.03)):
                wall.box("Built_Plaster", u, (y, y + 0.39), (0, 0.045), tint=STONE, grime=0.4)

    def build(self):
        super().build()
        slope = replace(self.style, window=(0.8, 1.25), casing_wide=0.1, hood=False)
        for piece in self.building.roofs:
            if 0.3 < piece.n[1] < 0.6:
                ornament.dormers(self, piece, 0.55, 2.35, 0.85, 1.35, slope, self.style.roof, 1.0)
                ornament.dormers(self, piece, 4.6, 3.0, 0.6, 0.55, slope, self.style.roof, 3.2)
            elif piece.n[1] > 0.99 and piece.shape.area > 60:
                ring = np.array(piece.shape.buffer(-0.2).exterior.coords)
                ornament.railing(self.mesh, piece.at(ring), 0.95, 0.16, near=self.near)
                self.crown(piece)
        return self.mesh

    def crown(self, terrace):
        slate = dict(tint=(0.5, 0.52, 0.57))
        corners = np.array(terrace.shape.minimum_rotated_rectangle.exterior.coords)[:4]
        middle = corners.mean(0)
        inner = middle + (corners - middle) * 0.82
        north = terrace.at(inner)[np.argmin(terrace.at(inner)[:, 2])]
        mesh = self.mesh
        ornament.turning(mesh, "Built_Plaster", north, [(-1.0, 1.35), (1.7, 1.35)], 8, tint=WHITE_PLASTER, grime=0.5)
        ornament.turning(mesh, "Built_Plaster", north, [(1.7, 1.6), (1.85, 1.6), (1.9, 1.3)], 8, tint=STONE)
        ornament.turning(mesh, "Built_Slate", north, [(1.8, 1.65), (2.5, 1.05), (4.2, 0.52), (4.3, 0.62), (4.9, 0.62), (4.95, 0.75), (5.4, 0.4), (9.3, 0.08)], 8, **slate)
        ornament.finial(mesh, north + 9.3 * UP, 1.3, vane=True)
        for corner in inner:
            p = terrace.at(corner)
            if np.linalg.norm(p - north) < 3:
                continue
            axes = np.stack([terrace.u, UP, np.cross(terrace.u, UP)])
            mesh.box("Built_Plaster", p, axes, (-0.75, -1.5, -0.35), (0.75, 2.1, 0.35), tint=WHITE_PLASTER, grime=0.8)
            mesh.box("Built_Plaster", p, axes, (-0.85, 2.1, -0.45), (0.85, 2.3, 0.45), tint=STONE, grime=0.5)
            for x in (-0.45, 0, 0.45):
                ornament.turning(mesh, "Built_Clay", p + terrace.u * x + 2.3 * UP, [(0, 0.15), (0.55, 0.12), (0.6, 0.16), (0.7, 0.16)], 8, tint=(0.8, 0.6, 0.5))


class Giessbach(Villa):
    """Grandhotel Giessbach, 1884: cream walls laced with oxblood timber, three towers with slate spires."""

    dress = Style(lower=("Built_Plaster", (1.72, 1.6, 1.36)), upper=("Built_Plaster", (1.72, 1.6, 1.36)), lower_floors=9,
                  base=("Built_Ashlar", (1.2, 1.2, 1.2)), base_high=0.5, storey=3.7, frame=swatch("7A2A20"), casing=swatch("B9B7A2"), casing_wide=0.13,
                  hood=True, panes=2, reveal=0.12, sill=("Built_Paint", OXBLOOD), shutter=OXBLOOD, balcony=OXBLOOD, balcony_skin="Built_Paint",
                  railing="crossed", brackets=True, chimneys=2, belts=None, corners=None, trim=OXBLOOD, flowers=False,
                  roof=roofing.Look("Built_Slate", (0.58, 0.65, 0.7), moss=0.1, trim=("Built_Paint", OXBLOOD), boards=("Built_Paint", swatch("9A9C86")),
                                    gutter=("Built_Metal", (0.3, 0.12, 0.09))))

    def __init__(self, *rest):
        super().__init__(*rest)
        self.floors = [(y, 1.18, h, False, 2.6, every) for y, h, every in
                       [(103.0, 2.1, 0), (106.55, 2.45, 1), (111.22, 2.42, 1), (114.95, 2.55, 1), (119.0, 2.0, 0)]]

    def surfaces(self, wall, lower_top, a, b, foot, top):
        super().surfaces(wall, lower_top, a, b, foot, top)
        if b - a < 6 and top > 114 and foot < 108:
            for height in (102.5, 106.0, 110.8, 114.5, 118.2):
                self.ledge(wall, wall.shape, height, "Built_Paint", OXBLOOD, 0.24, 0.16)
            for edge in (a, b):
                wall.box("Built_Paint", (edge - 0.06, edge + 0.06), (max(102.4, foot), top - 0.2),
                         (0, 0.09), tint=OXBLOOD, grime=0.32)
        facades.gallery(wall, OXBLOOD)

    def faces_guests(self, wall):
        a, _, b, _ = wall.shape.bounds
        return (wall.n[0] < 0.3 or wall.n[2] > 0.3) and b - a > 6

    def build(self):
        super().build()
        for piece in self.building.roofs:
            if 0.75 < piece.n[1] < 0.96 and piece.shape.area > 35:
                ornament.dormers(self, piece, 0.7, 3.1, 0.75, 1.0, replace(self.style, upper=("Built_Paint", CREAM), hood=False), self.style.roof, 1.2)
        tips = {}
        for piece in self.building.roofs:
            if piece.n[1] < 0.5 and piece.shape.geom_type == "Polygon":
                corners = piece.at(np.array(piece.shape.exterior.coords))
                tip = corners[np.argmax(corners[:, 1])]
                tips[tuple(np.round(tip / 2).astype(int))] = tip
        for tip in tips.values():
            ornament.finial(self.mesh, tip, 1.5)
        return self.mesh


class Strand(Villa):
    """The lakeside hotel at the landing stage: warm plaster, brown shutters, a broad tiled roof with dormers."""

    dress = Style(lower=("Built_Plaster", (1.78, 1.7, 1.53)), upper=("Built_Plaster", (1.78, 1.7, 1.53)), lower_floors=9, storey=2.95,
                  shutter=swatch("5A3A26"), casing=swatch("D8C49A"), sill=("Built_Limestone", (1.3, 1.1, 0.8)), panes=3, chimneys=1, window=(0.95, 1.5),
                  balcony=(0.53, 0.36, 0.25), railing=2, roof=roofing.Look(tint=(0.46, 0.30, 0.24), moss=0.24))
    sign = "STRAND HOTEL"

    def __init__(self, *rest):
        super().__init__(*rest)
        base = self.level + 0.2
        self.floors = [(base + 2.95 * k + 0.95, 0.95, 1.5, False, 2.05, 0 if k not in (1, 2) else 3) for k in range(6)]

    def perch(self, wall, u, sill, w):
        """On the gable the balcony hangs a floor lower, below the hotel's name."""
        if wall.n[0] < -0.9 and sill < self.level + 6:
            return
        super().perch(wall, u, sill - 2.95 * (wall.n[0] < -0.9), w)

    def build(self):
        super().build()
        for piece in self.building.roofs:
            if piece.n[1] < 0.95 and piece.shape.area > 45:
                ornament.dormers(self, piece, 1.6, 4.2, 1.0, 1.1, replace(self.style, upper=("Built_Board", (1.1, 0.8, 0.6))), self.style.roof, 1.8,
                                 3.8 if self.sign and piece.n[2] < -0.5 else 0)
        if not self.sign:
            return self.mesh
        # Gold letters on the gable towards the landing stage, white ones on a dark dormer towards the open lake.
        wall = joinery.Wall(self.mesh, max(self.building.walls, key=lambda p: p.shape.area * (p.n[0] < -0.9)), self.near)
        a, _, b, _ = wall.shape.bounds
        ornament.lettering(self.mesh, wall, self.sign, (a + b) / 2, self.level + 6.1, 0.5, swatch("9A6510"))
        slope = max(self.building.roofs, key=lambda p: p.shape.area * (p.n[2] < -0.5))
        facades.strand_dormer(self, slope)
        return self.mesh


class Church(Villa):
    """A plain reformed church: white walls, tall round-headed windows, a small belfry."""

    dress = Style(lower=("Built_Plaster", WHITE_PLASTER), upper=("Built_Plaster", WHITE_PLASTER), lower_floors=9, storey=9, frame=(0.18, 0.18, 0.18),
                  casing=swatch("BDB6A6"), casing_wide=0.14, panes=6, reveal=0.32, sill=("Built_Limestone", (1.2, 1.2, 1.15)), reveal_tint=(0.9, 0.9, 0.88),
                  chimneys=0, balconies=False, flowers=False, base_high=0.35, roof=roofing.Look(tint=(0.6, 0.52, 0.48), moss=0.35))
    belfry = ("Built_Shingle", (0.5, 0.42, 0.36))
    arched = (2.0, 1.05, 3.3, True, 3.3, 0)

    def __init__(self, *rest):
        super().__init__(*rest)
        sill, *more = self.arched
        self.floors = [(self.level + sill, *more)]

    def furnish(self, wall, show):
        a, foot, b, top = wall.shape.bounds
        tower = b - a < 7 and top > self.eaves() + 2.5
        if not tower:
            super().furnish(wall, show)
            return
        plain, self.style = self.style, replace(self.style, upper=self.belfry, lower=self.belfry if foot > self.level + 4 else self.style.lower)
        w, h = min(1.1, (b - a) * 0.45), 1.7
        louvres = shapely.box((a + b) / 2 - w / 2, top - h - 0.6, (a + b) / 2 + w / 2, top - 0.6)
        if wall.shape.contains(louvres):
            wall.holes.append(louvres)
            x0, y0, x1, y1 = louvres.bounds
            wall.face("Built_Paint", (x0, x1), (y0, y1), -0.35, tint=(0.02, 0.02, 0.02))
            for y in np.arange(y0, y1 - 0.05, 0.16):
                slat = [wall.at(x0, y, 0.0), wall.at(x1, y, 0.0), wall.at(x1, y + 0.13, -0.16), wall.at(x0, y + 0.13, -0.16)]
                self.mesh.quads("Built_Beam", [slat], [[[0, 0], [1, 0], [1, 0.2], [0, 0.2]]], tint=(0.5, 0.42, 0.36))
            if b - a > 3.5:
                self.clock(wall, (a + b) / 2, y0 - 2.0)
        self.surfaces(wall, top + 1 if foot < self.level + 4 else foot - 1, a, b, foot, top)
        self.style = plain

    def windows(self, wall, show, floors, a, b, foot, top):
        middle, floor = (a + b) / 2, self.level + 0.1
        if show and wall.room_for(middle - 0.9, floor, 1.8, 2.7):
            joinery.door(wall, middle - 0.9, floor, 1.8, 2.7, self.style, True)
        super().windows(wall, show, floors, a, b, foot, top)

    def clock(self, wall, u, v):
        dial = shapely.Point(u, v).buffer(1.0, quad_segs=12)
        self.mesh.prism("Built_Paint", dial, wall.at(0, 0), wall.u, UP, 0.06, back=False, tint=(0.03, 0.05, 0.1))
        gold = swatch("C9A24A")
        rim = dial.difference(dial.buffer(-0.07))
        self.mesh.prism("Built_Paint", rim, wall.at(0, 0), wall.u, UP, 0.08, back=False, tint=gold)
        for k in range(12):
            t = k * np.pi / 6
            joinery.rail(wall, "Built_Paint", gold, (u + 0.72 * np.sin(t), v + 0.72 * np.cos(t)), (u + 0.88 * np.sin(t), v + 0.88 * np.cos(t)), 0.05, (0.06, 0.075))
        for t, size in ((1.2, 0.5), (2.9, 0.78)):
            joinery.rail(wall, "Built_Paint", gold, (u, v), (u + size * np.sin(t), v + size * np.cos(t)), 0.06, (0.075, 0.09))

    def eaves(self):
        big = max(self.building.roofs, key=lambda r: r.shape.area)
        return big.at(np.array(big.shape.convex_hull.exterior.coords))[:, 1].max()

    def build(self):
        super().build()
        points = np.concatenate([r.at(np.array(r.shape.convex_hull.exterior.coords)) for r in self.building.roofs])
        ornament.finial(self.mesh, points[np.argmax(points[:, 1])], 1.0, vane=True)
        return self.mesh


class SpireChurch(Church):
    """The church at Bönigen, whose slender shingled spire shows from far down the lake."""

    dress = replace(Church.dress, roof=roofing.Look("Built_Shingle", (0.62, 0.5, 0.44), moss=0.2))
    belfry = ("Built_Plaster", WHITE_PLASTER)


class RuinChurch(Church):
    """The castle church at Ringgenberg: a white nave against the rubble keep."""

    dress = replace(Church.dress, roof=roofing.Look(tint=(0.5, 0.43, 0.4), moss=0.4))
    belfry = ("Built_Rubble", (0.85, 0.85, 0.85))


class Landing(House):
    """Giessbach See: a waiting hall, a roofed ramp on a limestone wall and the funicular's lower station."""

    dress = Style(lower=("Built_Ashlar", (1.75, 1.8, 1.85)), upper=("Built_GreyBoard", (1.5, 1.35, 1.2)), base=("Built_Ashlar", (1.75, 1.8, 1.85)), base_high=0,
                  windows=False, chimneys=0, trim=(0.6, 0.5, 0.42), roof=roofing.Look(tint=(0.76, 0.46, 0.36), moss=0.25))

    def furnish(self, wall, show):
        a, foot, b, top = wall.shape.bounds
        mesh, style = self.mesh, self.style
        ramp = top - wall.shape.centroid.y > 0 and b - a > 20 and top > 7.2
        if b - a < 1.2:
            self.surfaces(wall, 7.6 if top > 9.5 else 2.2, a, b, foot, top)
            return
        if top > 10 and not ramp:
            # The octagon: a band of windows on the stone tower.
            for left in spread(b - a, 1.15, 0.95, False):
                if wall.room_for(a + left, 9.35, 0.95, 1.2, 0.08):
                    joinery.window(wall, a + left, 9.35, 0.95, 1.2, replace(style, panes=3))
            self.surfaces(wall, 8.6, a, b, foot, top)
            return
        # Open sides: posts carry the roof above a wall or a parapet.
        line = np.array(shapely.get_parts(wall.shape)[0].exterior.coords)
        roof_at = lambda u: shapely.intersection(wall.shape, shapely.LineString([(u, -50), (u, 50)])).bounds[3]
        us = np.linspace(a + 0.15, b - 0.15, max(2, int((b - a) / 2.4) + 1))
        tops = np.array([roof_at(u) for u in us])
        us, tops = us[np.isfinite(tops)], tops[np.isfinite(tops)]
        if len(us) < 2:
            return
        rail_at = tops - 2.45
        solid = shapely.Polygon([(us[0] - 0.15, foot - 1), (us[-1] + 0.15, foot - 1), *zip(us[::-1] + 0.0, rail_at[::-1])]).buffer(0)
        mesh.sheet("Built_Ashlar", solid, wall.at(0, 0), wall.u, UP, 1.3 if self.near else 6, tint=style.lower[1], grime=0.6, moss=0.4)
        for u, y, t in zip(us, rail_at, tops):
            wall.box("Built_Beam", (u - 0.07, u + 0.07), (y, t), (-0.14, 0), "", tint=style.trim)
            if self.near:
                for s in (-1, 1):
                    joinery.rail(wall, "Built_Beam", style.trim, (u, t - 0.75), (u + s * 0.6, t - 0.12), 0.09, (-0.11, -0.03))
        for k in range(len(us) - 1):
            p, q = (us[k], rail_at[k]), (us[k + 1], rail_at[k + 1])
            for up, wide in ((0.95, 0.09), (0.12, 0.07), (2.25, 0.16)):
                joinery.rail(wall, "Built_Beam", style.trim, (p[0], p[1] + up), (q[0], q[1] + up), wide, (-0.11, -0.03))
            for s in np.linspace(0, 1, 14)[1:-1] if self.near else ():
                u, y = p[0] + (q[0] - p[0]) * s, p[1] + (q[1] - p[1]) * s
                wall.box("Built_Beam", (u - 0.035, u + 0.035), (y + 0.12, y + 0.92), (-0.085, -0.055), tint=style.trim)
            if self.near and k % 2 == 0:
                joinery.flower_box(wall, (p[0] + 0.3, q[0] - 0.3), (p[1] + q[1]) / 2 + 0.62, 0.0, style)
        cap = shapely.LineString(list(zip(us, rail_at))).buffer(0.09, cap_style="flat").intersection(shapely.box(a, -9, b, 99))
        mesh.prism("Built_Limestone", cap, wall.at(0, 0, -0.35), wall.u, UP, 0.42, tint=(1.3, 1.3, 1.3), grime=0.5, moss=0.4)


class Barn(House):
    """A farm barn under a shingle roof weighted with stones, firewood stacked along one side."""

    dress = Style(lower=("Built_Rubble", (0.95, 0.93, 0.9)), upper=("Built_Board", (1.05, 0.95, 0.86)), barn=True, windows=False, balconies=False, chimneys=0,
                  trim=(0.4, 0.33, 0.28), roof=roofing.Look("Built_Shingle", (0.72, 0.7, 0.68), moss=0.5, gutter=None))

    def build(self):
        super().build()
        for piece in self.building.roofs:
            if 0.6 < piece.n[1] < 0.985:
                ornament.weighted_roof(self, piece)
        side = max(self.building.walls, key=lambda p: (p is not self.gables()) * (p.shape.bounds[2] - p.shape.bounds[0]), default=None)
        if side is not None:
            wall = joinery.Wall(self.mesh, side, self.near)
            a, _, b, _ = wall.shape.bounds
            ends = [wall.at(u, 0, 0.3) for u in (a + 0.4, b - 0.4)]
            y = max(float(self.ground(p[0], p[2])) for p in ends)
            ornament.firewood(self.mesh, wall.at(a + 0.4, y - 0.02, 0.05), wall.u, wall.n, min(5.0, b - a - 0.8), 1.25, self.near)
        return self.mesh


class HayHut(Barn):
    """A small log hut for hay on the meadow above the village."""

    dress = replace(Barn.dress, lower=("Built_Log", (0.75, 0.68, 0.62)), upper=("Built_Log", (0.75, 0.68, 0.62)), base_high=0.3, lower_floors=0)


def chalet(**changes):
    return type("Chalet", (House,), {"dress": Style(**changes)})


# Survey number of each building, its name in Assets/Models, and how it is made.
OLD = dict(upper=("Built_Log", (0.6, 0.52, 0.46)), trim=(0.32, 0.25, 0.2), balcony=(0.42, 0.32, 0.25), window=(0.8, 1.08), pitch=1.62)
LANDMARKS = [
    (5233, "Seeburg", Seeburg),
    (5390, "ChurchIseltwald", Church),
    (1823, "ChurchBoenigen", SpireChurch),
    (1492, "ChurchRinggenberg", RuinChurch),
    (4581, "GrandhotelGiessbach", Giessbach),
    (4838, "GiessbachLanding", Landing),
    (4225, "GiessbachUpperStation", chalet(lower=("Built_Ashlar", (1.6, 1.6, 1.65)), upper=("Built_GreyBoard", (1.4, 1.25, 1.1)), balconies=False,
                                           shutter=None, roof=roofing.Look(tint=(0.66, 0.42, 0.34)), chimneys=0)),
    (5614, "StrandhotelIseltwald", Strand),
    (5615, "GuesthouseIseltwald", type("Guesthouse", (Strand,), {"sign": None, "dress": replace(
        Strand.dress, lower=("Built_Plaster", (1.65, 1.5, 1.25)), upper=("Built_Plaster", (1.65, 1.5, 1.25)), shutter=swatch("4C5A48"))})),
    (5639, "ChaletHarbour", chalet(**OLD, shutter=swatch("2F5140"), roof=roofing.Look(tint=(0.5, 0.35, 0.29), moss=0.4), railing=0)),
    (5453, "ChaletBay", chalet(upper=("Built_Log", (1.31, 0.93, 0.65)), shutter=swatch("6A1A15"), roof=roofing.Look(tint=(0.76, 0.46, 0.36), moss=0.2),
                               balcony=(0.97, 0.58, 0.31), railing=0, window=(0.92, 1.22))),
    (5126, "ChaletMeadow", chalet(**OLD, pairs=True, shutter=None, roof=roofing.Look("Built_Shingle", (0.7, 0.66, 0.63), moss=0.5), railing=0)),
    (5496, "ChaletPoint", chalet(upper=("Built_NewBoard", (0.95, 0.82, 0.7)), shutter=swatch("3D5F4A"), roof=roofing.Look(tint=(0.86, 0.52, 0.4), moss=0.08),
                                 balcony=(0.95, 0.65, 0.44), railing=2, window=(1.1, 1.3))),
    (5119, "BarnMeadow", Barn),
    (5542, "BarnRoad", Barn),
    (5643, "HayHut", HayHut),
    (5273, "WoodShed", HayHut),
]
