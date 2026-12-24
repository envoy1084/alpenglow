"""Joinery specific to the castle and the two hotels."""

from dataclasses import replace

import numpy as np
import shapely

import joinery
import ornament
from mesh import swatch
from surveyed import UP, Plane


def strand_dormer(house, piece):
    """Four casements inside a barrel-roofed dormer over the terrace."""
    west, south, east, north = piece.shape.bounds
    front = piece.at([(west + east) / 2, south + 0.122 * (north - south)])
    outward = np.cross(piece.u, UP)
    plane = Plane(outward, front)
    u, y = front @ plane.u, front[1]
    half = 3.74
    turn = np.linspace(1, -1, 25)
    height = y + 1.86 + 1.56 * (1 - turn**2)
    top = np.stack([u + half * turn, height], 1)
    plane.shape = shapely.Polygon([(u - half, y - 0.62), (u + half, y - 0.62), *top])
    wall = joinery.Wall(house.mesh, plane, house.fine)
    style = replace(house.style, casing=swatch("684A35"), casing_wide=0.07, panes=2)
    for x in (-2.33, -0.81, 0.81, 2.33):
        joinery.window(wall, u + x - 0.52, y + 0.08, 1.04, 1.38, style)
    wood, tint = "Built_Board", (0.36, 0.28, 0.24)
    wall.mesh.sheet(wood, wall.shape.difference(shapely.union_all(wall.holes)), wall.origin, wall.u, UP, 0.8, tint=tint, grime=0.48)
    reach = (height - y) * piece.n[1] / piece.v[1] + 0.22
    rim = np.array([wall.at(x, t, 0.16) for x, t in top])
    back = rim - (reach + 0.16)[:, None] * outward
    roof = np.stack([rim[1:], rim[:-1], back[:-1], back[1:]], 1)
    wall.mesh.quads("Built_Metal", roof, np.tile([[0, 0], [0.3, 0], [0.3, 3], [0, 3]], (len(roof), 1, 1)), tint=(0.13, 0.085, 0.05))
    wall.mesh.tube("Built_Metal", rim, 0.085, 8, tint=(0.23, 0.14, 0.08))
    for i in (0, -1):
        points = [rim[i], back[i], wall.at(top[i, 0], y - 0.62, -reach[i]), wall.at(top[i, 0], y - 0.62)]
        wall.mesh.quads(wood, [points], [[[0, 1], [1, 1], [1, 0], [0, 0]]], tint=tint)
    joinery.balcony(wall, (u - half, u + half), y + 0.06, 0.64, style, False)
    ornament.lettering(house.mesh, wall, "Strandhotel", u, y + 2.19, 0.46, (1.1, 1.08, 1.0))


def stucco(wall, u, sill, wide, high, arch, stone):
    """Alternating voussoirs, stepped hood moulds and stone window aprons."""
    middle = u + wide / 2
    skin = "Built_Plaster"
    if arch:
        y = sill + high - wide / 2
        for k in range(11):
            arc = (np.array([k, k + 0.96]) + 0.02) * np.pi / 11
            radial = np.stack([np.cos(arc), np.sin(arc)], 1)
            outer = radial * (wide / 2 + (0.29 if k == 5 else 0.19))
            wedge = np.concatenate([radial * (wide / 2 + 0.04), outer[::-1]])
            wall.mesh.prism(skin, shapely.Polygon(wedge), wall.at(middle, y), wall.u, UP, 0.127 if k == 5 else 0.078,
                            tint=stone, back=False, grime=0.38)
    else:
        y = sill + high + 0.2
        for side in (-1, 1):
            joinery.rail(wall, skin, stone, (middle, y + 0.31), (middle + side * (wide / 2 + 0.36), y), 0.11, (0, 0.22))
            x = middle + side * (wide / 2 + 0.11)
            wall.box(skin, (x - 0.09, x + 0.09), (y - 0.29, y + 0.02), (0, 0.15), tint=stone)
        for h, r in ((0.14, 0.103), (0.20, 0.069), (0.25, 0.042)):
            wall.mesh.tube(skin, [wall.at(middle, y + 0.1, h - 0.12), wall.at(middle, y + 0.1, h)], r, 10, tint=stone)
    for s in (-1, 1):
        x = middle + s * (wide / 2 - 0.08)
        wall.box(skin, (x - 0.075, x + 0.075), (sill - 0.29, sill - 0.045), (0, 0.134), tint=stone, grime=0.5)


def ironwork(mesh, wall, a, b, sill):
    """Scrolled iron panels between the posts above each stone balcony."""
    count = max(1, round((b - a) / 0.42))
    for x in a + (np.arange(count) + 0.5) * (b - a) / count:
        for sign in (-1, 1):
            theta = np.linspace(0, 2.45 * np.pi, 16)
            r = np.linspace(0.175, 0.025, len(theta))
            u = x + sign * r * np.sin(theta)
            y = sill + 0.44 + sign * (0.14 + r * np.cos(theta))
            path = [wall.at(t, v, 0.974) for t, v in zip(u, y)]
            mesh.tube("Built_Metal", path, 0.012, 5, caps=False, tint=swatch("373931"))


def gallery(wall, colour):
    """Braced posts on the lake front and the hotel's glazed ground-floor veranda."""
    a, _, b, top = wall.shape.bounds
    if b - a < 6 or wall.n[0] > -0.86 or wall.n[2] < 0.3:
        return
    for y in (102.5, 106.0, 110.8, 114.5, 118.2):
        line = shapely.intersection(wall.shape, shapely.LineString([(a, y + 0.1), (b, y + 0.1)]))
        for run in shapely.get_parts(line):
            if run.length < 5:
                continue
            left, _, right, _ = run.bounds
            full = y < 103
            skin = "Built_Paint"
            deep = 1.66 if full else 0.21
            high = min(top - y, 3.44 if full else 3.13)
            if high < 2.8:
                continue
            wall.box(skin, (left, right), (y + high, y + high + 0.15), (0, deep + 0.09), tint=colour, grime=0.25)
            for x in (np.linspace(left + 0.12, right - 0.12, int(run.length / 2.4) + 1) if full else (left + 0.12, right - 0.12)):
                wall.box(skin, (x - 0.073, x + 0.073), (y, y + high), (deep - 0.15, deep), "", tint=colour)
                if wall.fine:
                    for sign in (-1, 1):
                        if left < x + sign * 0.55 < right:
                            joinery.rail(wall, skin, colour, (x, y + high - 0.63), (x + sign * 0.55, y + high),
                                         0.09, (deep - 0.11, deep - 0.02))
            if full:
                wall.box("Built_Limestone", (left, right), (y - 0.6, y), (0, deep + 0.11), tint=(1.2, 1.2, 1.15))
                ornament.railing(wall.mesh, [wall.at(left, y, deep), wall.at(right, y, deep)], near=wall.fine)
