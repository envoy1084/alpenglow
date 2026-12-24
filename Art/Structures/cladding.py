"""Saw the boards around openings. A separate cut through the scan follows the grain of each board."""

import numpy as np
import shapely

import relief
from mesh import Mesh, REACH, unit
from surveyed import UP

# Number of boards across each scan and the centre of its first board, measured in repeats.
BOARDS = {"Built_Log": (13, 0), "Built_NewBoard": (9, 0.062), "Built_Board": (9, 0.0)}


def boards(wall, shape, skin, tint, start, seed):
    """Dark joints behind individual boards, with the two arrises planed off."""
    vertical = skin == "Built_Board"
    count, centre = BOARDS[skin]
    repeat = REACH[skin][0]
    pitch = repeat / count
    a, b, c, d = shape.bounds
    if vertical:
        a, b, c, d = -d, a, -b, c
        shape = shapely.transform(shape, lambda p: p[:, ::-1] * [-1, 1])
        along, across = -UP, wall.u
        start = b
    else:
        along, across = wall.u, UP
    mesh = Mesh(seed)
    # The shadow gap also closes the back of boards where the wall meets a window reveal.
    mesh.sheet(skin, shape, wall.origin, along, across, 0, tint=tuple(k * 0.29 for k in tint))
    for y in np.arange(start + np.floor((b - start) / pitch) * pitch, d, pitch):
        thick = mesh.random.uniform(0.014, 0.022)
        grain = mesh.random.uniform()
        row = centre + mesh.random.integers(count) / count

        def uv(p):
            length = grain + p[:, 0] / repeat
            cross = row + ((p[:, 1] - y) / pitch - 0.5) * 0.82 / count
            return np.stack([cross, -length] if vertical else [length, cross], 1)

        tone = np.array(tint) * np.exp(mesh.random.normal(0, 0.13))
        for lo, hi, z0, z1 in ((0.001, 0.009, 0, thick), (0.009, pitch - 0.009, thick, thick),
                               (pitch - 0.009, pitch - 0.001, thick, 0)):
            strip = shapely.intersection(shape, shapely.box(a - 0.01, y + lo, c + 0.01, y + hi))
            if strip.is_empty or strip.area < 0.0001:
                continue
            slope = (z1 - z0) / (hi - lo)
            origin = wall.origin + wall.n * (z0 - (y + lo) * slope)
            mesh.sheet(skin, strip, origin, along, across + wall.n * slope, 1.15 if z0 == z1 else 0,
                       uv=uv, tint=tuple(tone * (1 if z0 == z1 else 0.78)), grime=0.48)
            if z0 == z1:
                relief.surface(wall, strip, origin, along, across, skin, uv, tint=tuple(tone), grime=0.48)
    wall.mesh.join(mesh)


def log_ends(wall, shape, bottom, tint):
    """Squared log tails project in alternate courses. A chamfer surrounds the exposed end grain."""
    a, _, b, top = shape.bounds
    step = REACH["Built_Log"][1] / BOARDS["Built_Log"][0]
    for k, y in enumerate(np.arange(bottom, top - 0.08, step)):
        for u, side in ((a, -1), (b, 1)):
            if shape.distance(shapely.Point(u, y + step * 0.8)) > 0.045:
                continue
            end = u + side * (0.2 if k % 2 else 0.135)
            wall.box("Built_Beam", (u - side * 0.04, end), (y + 0.004, y + step - 0.005), (-0.18, 0.014),
                     "+u" if side == 1 else "-u", tint=tint, grime=0.35)
            base = wall.at(end, y + step / 2, -0.083)
            rim = np.array([[-1, -1], [1, -1], [1, 1], [-1, 1]])
            span = rim[:, :1] * (-side * wall.n) + rim[:, 1:] * UP
            outside = base + span * 0.096
            inside = base + span * 0.084 + wall.u * side * 0.012
            tint_end = tuple(np.array(tint) * (1.28, 1.15, 1.05))
            uv = rim * 0.42 + 0.5
            wall.mesh.quads("Built_Beam", np.stack([outside, np.roll(outside, -1, 0), np.roll(inside, -1, 0), inside], 1),
                            np.tile(uv, (4, 1, 1)), tint=tint_end)
            wall.mesh.quads("Built_End", [inside], [uv], tint=tint_end, grime=0.35)


def drain(mesh, along, level, size, out, foot, ground, colour):
    """A half-round trough with a rolled lip, hooks and a swan neck back to a corner of the wall."""
    normal = unit(np.array([out[0], 0, out[2]]))
    angle = np.linspace(-1.55, 1.55, 9)
    rim = level + 0.072 * (np.sin(angle)[:, None] * normal - np.cos(angle)[:, None] * UP)
    end = rim + size * along
    corners = np.stack([rim[:-1], rim[1:], end[1:], end[:-1]], 1)
    metal = "Built_Metal"
    mesh.quads(metal, corners, np.tile([[0, 0], [0.03, 0], [0.03, size], [0, size]], (len(angle) - 1, 1, 1)),
               tint=colour, grime=0.4)
    mesh.tube(metal, [rim[-1], end[-1]], 0.012, 6, tint=colour)
    for x in np.arange(0.23, size, 0.83):
        mesh.tube(metal, rim[::2] + x * along - 0.006 * UP, 0.011, 5, caps=False, tint=colour)
    if size < 4:
        return
    # Seek the wall below the overhang, avoiding pipes that hang in the air by dormers.
    for s in (1.0, 1.45, 0.65):
        p = level + s * along
        line = shapely.LineString([p[[0, 2]], (p - normal * 2.4)[[0, 2]]])
        cut = line.intersection(foot.boundary)
        if cut.is_empty:
            continue
        depth = cut.distance(shapely.Point(p[[0, 2]])) - 0.095
        if depth < 0.08:
            continue
        base = p - normal * depth
        floor = float(ground(base[0], base[2])) + 0.14
        drop = p[1] - floor
        if drop < 1.6 or drop > 17:
            return
        path = [p, p - UP * 0.23, base - UP * 0.57, base - UP * (drop - 0.22), base - UP * drop + normal * 0.2]
        mesh.tube(metal, path, 0.054, 10, caps=False, tint=colour, grime=0.4)
        mesh.tube(metal, path[:2], [0.11, 0.06], 10, caps=False, tint=colour)
        for y in np.arange(0.78, drop - 0.25, 1.8):
            mesh.tube(metal, [base - UP * y, base - UP * (y + 0.04)], 0.063, 8, tint=colour)
            mesh.tube(metal, [base - UP * y, base - UP * y - normal * 0.12], 0.018, 6, caps=False, tint=colour)
        return
