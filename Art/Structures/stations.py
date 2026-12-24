"""Giessbach See and Giessbach Hotel. A stepped boarding platform follows the same line as the rails."""

from copy import copy
from dataclasses import replace

import numpy as np
import shapely

import joinery
import ornament
import relief
import roofing
from house import House, Style, spread
from joinery import CREAM
from mesh import swatch, unit
from railway import END, START, IRON, ZINC, frame, track
from surveyed import UP

BEAM, STEEL = "Built_Beam", "Built_Metal"
STAIN = (0.48, 0.34, 0.25)


class Station(House):
    upper = False

    def entrance(self, wall, floor, high):
        a, bottom, b, top = wall.shape.bounds
        centre = (track(float(self.upper)) - self.building.centre - wall.origin) @ wall.u
        half = 2.11
        opening = shapely.box(centre - half, floor - 0.41, centre + half, high)
        wall.holes.append(opening)
        # Keep the foundation cap and string course out of the train's path too.
        wall.shape = wall.shape.difference(opening)
        self.surfaces(wall, floor - 0.48, a, b, bottom, top)
        wall.box(BEAM, (centre - half - 0.18, centre + half + 0.18), (high - 0.09, high + 0.12), (-0.22, 0.15), "", tint=STAIN)
        for s in (-1, 1):
            x = centre + s * half
            wall.box(BEAM, (x - 0.094, x + 0.094), (floor - 0.42, high), (-0.22, 0.16), "", tint=STAIN)
            wall.box("Built_Limestone", (x - 0.14, x + 0.14), (floor - 0.52, floor + 0.48), (-0.23, 0.2), "", tint=(1.2, 1.2, 1.2))
            joinery.rail(wall, BEAM, STAIN, (x, high - 0.85), (x - s * 0.74, high), 0.129, (-0.12, 0.06))
            if self.fine:
                for dy in (-0.89, -0.66):
                    wall.mesh.tube(STEEL, [wall.at(x, high + dy, z) for z in (0.15, 0.184)], 0.031, 8, tint=IRON)
        if self.fine:
            sign = copy(wall)
            sign.origin = wall.at(centre, high, 0.87)
            for u in (-0.73, 0.73):
                sign.box(STEEL, (u - 0.02, u + 0.02), (-0.08, 0.11), (-0.85, -0.045), "", tint=IRON)
            sign.box("Built_Paint", (-1.02, 1.02), (-0.19, 0.11), (-0.064, 0.01), "", tint=swatch("21382C"))
            ornament.lettering(self.mesh, sign, "GIESSBACH", 0, -0.142, 0.195, CREAM)

    def build(self):
        mesh = super().build()
        start, stop = (1 - 0.65 / 305, END) if self.upper else (START, 1.54 / 305)
        points = np.linspace(start, stop, 1 + (23 if self.upper else 30))
        p = track(points) - self.building.centre
        side = frame(start)[2]
        level = unit(np.cross(UP, side))
        upright = np.stack([level, UP, side])
        slope = frame((start + stop) / 2)
        span = np.linalg.norm(p[-1] - p[0])
        mesh.box("Built_Ashlar", p[0], slope, (0, -1.44, -2.19), (span, -0.216, 2.19), tint=(1.2, 1.1, 1.0))
        for s in (-1, 1):
            if not self.fine:
                mesh.box("Built_GreyBoard", p[0], slope, (0, 0.01, s * 1.16), (span, 0.49, s * 2.31), tint=STAIN)
                continue
            for a, b in zip(p, p[1:]):
                width = (b - a) @ level
                mesh.box("Built_Limestone", a, upright, (0, -0.29, s * 1.14), (width, 0.48, s * 2.34), tint=(1.2, 1.1, 1.02), grime=0.61)
                mesh.box(STEEL, a, upright, (-0.015, 0.47, s * 1.14), (0.032, 0.493, s * 2.34), tint=ZINC)
            for a in p[::4]:
                post = a + side * s * 2.025
                mesh.tube(STEEL, [post + UP * 0.42, post + UP * 1.35], 0.023, 8, tint=IRON)
            for y in (0.87, 1.35):
                mesh.tube(STEEL, [a + side * s * 2.025 + UP * y for a in (p[0], p[-1])], 0.031, 10, tint=ZINC)
            for a in p[1::6]:
                mesh.box(BEAM, a, upright, (-0.09, 0.32, s * 2.15), (0.09, 3.36, s * 2.32), tint=STAIN)
                for y in (0.58, 3.21):
                    mesh.box(STEEL, a, upright, (-0.1, y, s * 2.14), (0.1, y + 0.055, s * 2.33), tint=IRON)
        # A partition separates the track pit from the ticket office behind the buffer.
        end = p[-1] if self.upper else p[0]
        sign = 1 if self.upper else -1
        partition = end + sign * 0.98 * level
        mesh.box("Built_Board", partition, upright, (-0.04, -0.48, -2.53), (0.04, 3.38, 2.53), tint=(1.2, 0.95, 0.74))
        if self.fine:
            self.ticket_window(partition, upright, sign)
            for a in p[1::6]:
                mesh.box(BEAM, a, upright, (-0.09, 3.24, -2.29), (0.09, 3.4, 2.29), tint=STAIN)
                for s in (-1, 1):
                    join = a + side * s * 2.22
                    mesh.tube(BEAM, [join + UP * 2.66, join + UP * 3.31 - side * s * 0.81], 0.087, 4, tint=STAIN)
                    lamp = a + s * 1.73 * side + UP * 3.06
                    mesh.tube(STEEL, [lamp + UP * 0.39, lamp + UP * 0.074, lamp], [0.014, 0.015, 0.145], 12, tint=IRON)
                    mesh.tube("Built_Gloss", [lamp + UP * dy for dy in (0.008, -0.109, -0.144)], [0.066, 0.06, 0.026], 12, tint=CREAM)
            self.machinery(end, upright)
        return mesh

    def ticket_window(self, at, axes, sign):
        frame = np.stack([axes[2] * sign, UP, -axes[0] * sign])
        def panel(skin, a, b, tone):
            self.mesh.box(skin, at, frame, a, b, tint=tone)
        for u in np.linspace(-2.31, 2.31, 7):
            panel(BEAM, (u - 0.034, 0.39, 0.032), (u + 0.034, 3.39, 0.11), STAIN)
        panel("Built_Window", (-0.96, 1.35, 0.098), (0.96, 2.37, 0.121), CREAM)
        for u in (-0.96, -0.48, 0, 0.48, 0.96):
            panel("Built_Paint", (u - 0.021, 1.32, 0.122), (u + 0.021, 2.41, 0.155), CREAM)
        for y in (1.32, 2.09, 2.37):
            panel("Built_Paint", (-0.98, y, 0.122), (0.98, y + 0.042, 0.155), CREAM)
        panel(BEAM, (-1.02, 1.268, 0.02), (1.02, 1.345, 0.36), (1.3, 0.81, 0.44))
        panel("Built_Board", (1.15, 0.43, 0.11), (2.08, 2.54, 0.15), (0.58, 0.46, 0.36))
        panel("Built_Window", (1.26, 1.49, 0.15), (1.97, 2.35, 0.165), CREAM)
        panel(STEEL, (1.21, 1.329, 0.15), (1.36, 1.363, 0.208), ZINC)
        # Enamel clock face below the ridge.
        centre = at + 2.876 * UP + 0.17 * frame[2]
        for r, h, tint in ((0.309, 0.02, IRON), (0.277, 0.031, CREAM)):
            self.mesh.tube("Built_Paint", [centre - 0.09 * frame[2], centre + h * frame[2]], r, 48, tint=tint)
        for k in range(60):
            angle = k * np.pi / 30
            unit = UP * np.cos(angle) + frame[0] * np.sin(angle)
            base = centre + 0.032 * frame[2]
            self.mesh.tube(STEEL, [base + r * unit for r in (0.21 if k % 5 == 0 else 0.24, 0.258)], 0.005, 5, tint=IRON)
        for k, size in ((-1.03, 0.152), (1.05, 0.225)):
            hand = UP * np.cos(k) + frame[0] * np.sin(k)
            self.mesh.tube(STEEL, [base + t * hand for t in (-0.021, size)], 0.011, 6, tint=IRON)

    def machinery(self, at, axes):
        # Haul rope return wheel behind the buffer beam, flanked by two bearing blocks.
        s = 1 if self.upper else -1
        centre = at + axes[0] * s * 0.31 + 0.16 * UP
        for z in (-0.73, 0.73):
            self.mesh.box(STEEL, at, axes, (-0.36, -0.12, z - 0.07), (0.34, 0.77, z + 0.07), tint=IRON)
        self.mesh.box(BEAM, at, axes, (-0.14, 0.47, -1.024), (0.12, 0.73, 1.024), tint=STAIN)
        angle = np.linspace(0, 2 * np.pi, 37)
        ring = centre + 0.48 * (np.sin(angle)[:, None] * axes[0] + np.cos(angle)[:, None] * axes[2])
        self.mesh.tube(STEEL, ring, 0.065, 9, caps=False, tint=IRON)
        for p in ring[:-1:6]:
            self.mesh.tube(STEEL, [centre, p], 0.034, 6, tint=IRON)
        self.mesh.tube(STEEL, [centre - 0.4 * UP, centre + 0.16 * UP], 0.13, 16, tint=ZINC)


class UpperStation(Station):
    upper = True
    dress = Style(lower=("Built_Ashlar", (1.5, 1.45, 1.32)), upper=("Built_Board", (0.81, 0.61, 0.45)),
                  balconies=False, flowers=False, window=(0.82, 1.08), pitch=1.9, trim=STAIN,
                  roof=roofing.Look(tint=(0.66, 0.42, 0.34)), chimneys=0)

    def furnish(self, wall, show):
        a, foot, b, top = wall.shape.bounds
        if wall.n[0] < -0.95 and b - a > 4:
            self.entrance(wall, 95.97, 99.14)
        elif abs(wall.n[2]) > 0.92:
            for u in np.arange(a + 0.72, b - 1.3, 1.95):
                x = (wall.at(u, 0) + self.building.centre)[0]
                y = min(99.1, track((x - 3363) / 305)[1] + 1.6)
                if wall.room_for(u, y, 0.93, 1.22, 0.14):
                    joinery.window(wall, u, y, 0.93, 1.22, self.style)
            self.surfaces(wall, 95.7, a, b, foot, top)
        else:
            super().furnish(wall, show)


class Landing(Station):
    """Giessbach See: a waiting hall, a roofed ramp on a limestone wall and the funicular's lower station."""

    dress = Style(lower=("Built_Ashlar", (1.75, 1.8, 1.85)), upper=("Built_GreyBoard", (1.5, 1.35, 1.2)), base=("Built_Ashlar", (1.75, 1.8, 1.85)), base_high=0,
                  windows=False, chimneys=0, trim=(0.6, 0.5, 0.42), roof=roofing.Look(tint=(0.76, 0.46, 0.36), moss=0.25))

    def __init__(self, building, ground, style, near):
        # Both planes of the ramp canopy extend into the hall in the survey. End them
        # at the outside wall, including the strip between that wall and the posts.
        side = frame(0)[2]
        wall = max((w for w in building.walls if w.n @ side < -0.98), key=lambda w: w.shape.area)
        line = track([START, 1.57 / 305]) - building.centre
        rim = line - ((line - wall.origin) @ wall.n)[:, None] * wall.n
        corners = np.vstack([rim, line[::-1] + side])
        hall = copy(building)
        hall.roofs = []
        for piece in building.roofs:
            points = piece.at(shapely.get_coordinates(piece.shape))
            # The station's own eaves overhang the wall by less than a metre.
            if np.max((points - wall.origin) @ wall.n) > 1:
                rise = (piece.origin - corners) @ piece.n / piece.n[1]
                cut = shapely.Polygon(piece.flat(corners + rise[:, None] * UP))
                if piece.shape.intersects(cut):
                    piece = copy(piece)
                    piece.shape = piece.shape.difference(cut)
            if not piece.shape.is_empty:
                hall.roofs.append(piece)
        super().__init__(hall, ground, style, near)

    def furnish(self, wall, show):
        a, foot, b, top = wall.shape.bounds
        mesh, style = self.mesh, self.style
        if wall.n[0] > 0.95 and b - a > 5:
            self.entrance(wall, 9.74, 13.38)
            return
        ramp = top - wall.shape.centroid.y > 0 and b - a > 20 and top > 7.2
        if b - a < 1.2:
            self.surfaces(wall, 7.6 if top > 9.5 else 2.2, a, b, foot, top)
            return
        if top > 10 and not ramp:
            # The octagon: a band of windows on the stone tower.
            for left in spread(b - a, 1.15, 0.95, False):
                if wall.room_for(a + left, 9.35, 0.95, 1.2, 0.08):
                    joinery.window(wall, a + left, 9.35, 0.95, 1.2, replace(style, panes=3))
                    if self.fine:
                        self.inner_sash(wall, a + left, 9.35)
            self.surfaces(wall, 8.6, a, b, foot, top)
            return
        # Open sides: posts carry the roof above a wall or a parapet.
        roof_at = lambda u: shapely.intersection(wall.shape, shapely.LineString([(u, -50), (u, 50)])).bounds[3]
        us = np.linspace(a + 0.15, b - 0.15, max(2, int((b - a) / 2.4) + 1))
        tops = np.array([roof_at(u) for u in us])
        us, tops = us[np.isfinite(tops)], tops[np.isfinite(tops)]
        if len(us) < 2:
            return
        rail_at = tops - 2.45
        solid = shapely.Polygon([(us[0] - 0.15, foot - 1), (us[-1] + 0.15, foot - 1), *zip(us[::-1] + 0.0, rail_at[::-1])]).buffer(0)
        mesh.sheet("Built_Ashlar", solid, wall.at(0, 0), wall.u, UP, 1.3 if self.fine else 6, tint=style.lower[1], grime=0.6, moss=0.4)
        relief.surface(wall, solid, wall.at(0, 0), wall.u, UP, "Built_Ashlar", tint=style.lower[1], grime=0.6, moss=0.4)
        for u, y, t in zip(us, rail_at, tops):
            wall.box("Built_Beam", (u - 0.07, u + 0.07), (y, t), (-0.14, 0), "", tint=style.trim)
            if self.fine:
                for s in (-1, 1):
                    joinery.rail(wall, "Built_Beam", style.trim, (u, t - 0.75), (u + s * 0.6, t - 0.12), 0.09, (-0.11, -0.03))
        for k in range(len(us) - 1):
            p, q = (us[k], rail_at[k]), (us[k + 1], rail_at[k + 1])
            # The ramp spans the gap between the two open colonnades.
            joinery.rail(wall, "Built_GreyBoard", (1.4, 1.3, 1.2), p, q, 0.14, (-1.88, -0.12))
            for up, wide in ((0.95, 0.09), (0.12, 0.07), (2.25, 0.16)):
                joinery.rail(wall, "Built_Beam", style.trim, (p[0], p[1] + up), (q[0], q[1] + up), wide, (-0.11, -0.03))
            for s in np.linspace(0, 1, 14)[1:-1] if self.fine else ():
                u, y = p[0] + (q[0] - p[0]) * s, p[1] + (q[1] - p[1]) * s
                wall.box("Built_Beam", (u - 0.035, u + 0.035), (y + 0.12, y + 0.92), (-0.085, -0.055), tint=style.trim)
            if self.fine and k % 2 == 0:
                joinery.flower_box(wall, (p[0] + 0.3, q[0] - 0.3), (p[1] + q[1]) / 2 + 0.62, 0.0, style,
                                   detail=wall.detail)
        cap = shapely.LineString(list(zip(us, rail_at))).buffer(0.09, cap_style="flat").intersection(shapely.box(a, -9, b, 99))
        mesh.prism("Built_Limestone", cap, wall.at(0, 0, -0.35), wall.u, UP, 0.42, tint=(1.3, 1.3, 1.3), grime=0.5, moss=0.4)

    def inner_sash(self, wall, left, sill):
        # The boarding hall is open to the track. Its windows are seen from both sides.
        back = -self.style.reveal - 0.02
        for u in (left, left + 0.475, left + 0.95):
            wall.box(BEAM, (u - 0.035, u + 0.035), (sill, sill + 1.2), (back - 0.063, back), "", tint=STAIN)
        for h in (0, 0.4, 0.8, 1.2):
            r = 0.044 if h in (0, 1.2) else 0.014
            wall.box(BEAM, (left - 0.031, left + 0.981), (sill + h - r, sill + h + r),
                     (back - 0.055, back), "", tint=STAIN)
        wall.box(BEAM, (left - 0.076, left + 1.026), (sill - 0.085, sill - 0.043),
                 (back - 0.19, back), "", tint=self.style.trim)
