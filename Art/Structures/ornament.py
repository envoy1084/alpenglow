"""Parts that only a few buildings have: dormers, turrets, cornices, lettering, railings, roof stones, firewood."""

import numpy as np
import shapely
from matplotlib.font_manager import FontProperties
from matplotlib.textpath import TextPath

import joinery
import roofing
from joinery import Wall
from mesh import WHITE, swatch, unit
from surveyed import UP, Plane


def turning(mesh, skin, foot, profile, sides=8, **look):
    """A turned or faceted upright body: (height, radius) pairs from the bottom up."""
    profile = np.array(profile, float)
    path = np.asarray(foot, float) + profile[:, :1] * UP
    if sides > 8:
        mesh.tube(skin, path, profile[:, 1], sides, **look)
        return
    # Facets keep hard edges.
    turn = (np.arange(sides + 1) + 0.5) * 2 * np.pi / sides
    ring = np.stack([np.cos(turn), 0 * turn, -np.sin(turn)], 1)
    for (low, r0), (high, r1) in zip(profile[:-1], profile[1:]):
        a, b = foot + low * UP + ring * r0, foot + high * UP + ring * r1
        corners = np.stack([a[:-1], a[1:], b[1:], b[:-1]], 1)
        wide = 2 * np.pi / sides
        slant = np.hypot(high - low, r1 - r0)
        k = np.arange(sides)
        uv = np.stack([np.stack([k * wide * r0, 0 * k], 1), np.stack([(k + 1) * wide * r0, 0 * k], 1),
                       np.stack([k * wide * r0 + wide * (r0 + r1) / 2, 0 * k + slant], 1),
                       np.stack([k * wide * r0 + wide * (r0 - r1) / 2, 0 * k + slant], 1)], 1) / 2.5
        mesh.quads(skin, corners, uv, **look)


def finial(mesh, tip, size=1.0, vane=False):
    gold, iron = swatch("B8923E"), (0.12, 0.12, 0.13)
    turning(mesh, "Built_Metal", tip, [(k * size, r * size) for k, r in [(-0.2, 0.1), (0.25, 0.07), (0.32, 0.16), (0.42, 0.21), (0.52, 0.16),
                                                                        (0.6, 0.05), (1.9, 0.02), (2.0, 0.0)]], 10, tint=iron)
    turning(mesh, "Built_Metal", tip + 1.15 * size * UP, [(0, 0), (0.05, 0.08), (0.1, 0.1), (0.15, 0.08), (0.2, 0)], 10, tint=gold)
    if vane:
        flag = shapely.Polygon([(0, 1.45), (0.55, 1.5), (0.42, 1.62), (0.55, 1.76), (0, 1.8)])
        mesh.prism("Built_Metal", flag, tip, np.array([0.8, 0, 0.6]), UP, 0.015, tint=gold)


def dormers(house, piece, up, pitch, w, h, style, cap, margin=1.6, clear=0):
    """A row of small gabled windows standing on a slope, `up` metres above the eave, none within `clear` of its middle."""
    if piece.n[1] > 0.97 or piece.n[1] < 0.2:
        return
    west, south, east, north = piece.shape.bounds
    out = unit(np.array([piece.n[0], 0, piece.n[2]]))
    deep = (h + 0.75) * piece.n[1] / np.hypot(piece.n[0], piece.n[2])
    for left in _spread(east - west - 2 * margin, pitch):
        spot = np.array([west + margin + left, south + up])
        if abs(spot[0] - (west + east) / 2) < clear:
            continue
        if not piece.shape.contains(shapely.box(spot[0] - w / 2 - 0.5, spot[1] - 0.2, spot[0] + w / 2 + 0.5, min(spot[1] + 1.2, north - 0.1))):
            continue
        front = piece.at(spot)
        side = np.cross(UP, out)
        plane = Plane(out, front)
        a, y = (front - plane.n * (plane.n @ front)) @ plane.u, front[1]
        half = w / 2 + 0.2
        gable = shapely.Polygon([(a - half, y - 0.4), (a + half, y - 0.4), (a + half, y + h + 0.3), (a, y + h + 0.3 + half * 0.75), (a - half, y + h + 0.3)])
        plane.shape = gable
        wall = Wall(house.mesh, plane, house.near)
        joinery.window(wall, a - w / 2, y + 0.14, w, h, style)
        shape = wall.shape
        for hole in wall.holes:
            shape = shape.difference(hole)
        skin, tint = style.upper
        house.mesh.sheet(skin, shape, wall.at(0, 0), wall.u, UP, 0, tint=tint, grime=0.4)
        for s in (-1, 1):
            cheek = [wall.at(a + s * half, y - 0.4), wall.at(a + s * half, y - 0.4, -deep), wall.at(a + s * half, y + h + 0.3, -deep), wall.at(a + s * half, y + h + 0.3)]
            house.mesh.quads(cap.skin, [cheek if s > 0 else cheek[::-1]], [[[0, 0], [0.5, 0], [0.5, 0.4], [0, 0.4]]], tint=cap.tint)
            top = np.array([wall.at(a, y + h + 0.36 + half * 0.75), wall.at(a + s * (half + 0.22), y + h + 0.36 - 0.17)])
            along = unit(top[1] - top[0])
            face = np.cross(along, -out) if s > 0 else np.cross(-out, along)
            axes = np.stack([along, unit(np.cross(along, out)) * (1 if np.cross(along, out)[1] > 0 else -1), out])
            size = np.linalg.norm(top[1] - top[0])
            house.mesh.box(cap.skin, top[0], axes, (0, 0, -deep - 0.3), (size, 0.05, 0.26), tint=cap.tint, moss=cap.moss)
            trim, stain = cap.trim
            house.mesh.box(trim, top[0], axes, (0, -0.13, 0.2), (size, 0.02, 0.24), tint=stain)


def _spread(width, pitch):
    count = max(1, int(width / pitch))
    return width * (np.arange(count) + 0.5) / count


def cornice(house, wall, top, tint, scale=1.0):
    """Stacked mouldings and small consoles under the eaves of a stone house."""
    a, _, b, _ = wall.shape.bounds
    if b - a < 0.8:
        return
    for low, high, out in [(-0.95, -0.82, 0.09), (-0.42, -0.3, 0.16), (-0.3, -0.14, 0.3), (-0.14, 0.0, 0.42)]:
        wall.box("Built_Plaster", (a - out * scale, b + out * scale), (top + low * scale, top + high * scale), (0, out * scale), tint=tint, grime=0.4)
    if house.near:
        for x in np.arange(a + 0.3, b - 0.2, 0.62):
            wall.box("Built_Plaster", (x, x + 0.18), (top - 0.72 * scale, top - 0.3 * scale), (0, 0.26 * scale), tint=tint, grime=0.4)


def lettering(mesh, wall, text, u, v, high, tint):
    """Raised letters centred on u. DejaVu Serif, a free typeface."""
    path = TextPath((0, 0), text, size=1, prop=FontProperties(family="DejaVu Serif", weight="bold"))
    rings = [shapely.Polygon(p) for p in path.to_polygons() if len(p) > 3]
    shape = shapely.Polygon()
    for ring in sorted(rings, key=lambda r: -r.area):
        shape = shape.symmetric_difference(ring.buffer(0))
    a, c, b, e = shape.bounds
    size = high / (e - c)
    shape = shapely.transform(shape, lambda p: (p - [(a + b) / 2, c]) * size + [u, v])
    mesh.prism("Built_Paint", shape, wall.at(0, 0, 0.01), wall.u, getattr(wall, "v", UP), 0.05, back=False, tint=tint)


def signboard(mesh, piece, text, high):
    """A dark arched board standing on a roof slope, with the name in white."""
    west, south, east, north = piece.shape.bounds
    front = piece.at([(west + east) / 2, south + (north - south) * 0.3])
    plane = Plane(unit(np.array([piece.n[0], 0, piece.n[2]])), front)
    half, foot = high * len(text) * 0.36 + 0.5, front[1]
    u = (front - plane.origin) @ plane.u
    top = [(u + half * t, foot + high * 2.1 + high * 0.9 * (1 - t * t)) for t in np.linspace(1, -1, 13)]
    plane.shape = shapely.Polygon([(u - half, foot - 0.6), (u + half, foot - 0.6), *top])
    wall = Wall(mesh, plane, True)
    mesh.prism("Built_Board", plane.shape, wall.at(0, 0, -1.6), wall.u, UP, 1.6, tint=(0.3, 0.25, 0.22), grime=0.3)
    lettering(mesh, wall, text, u, foot + high * 0.8, high, (1.1, 1.08, 1.0))


def railing(mesh, line, high=1.0, gap=0.13, tint=(0.05, 0.05, 0.055), near=True, skin="Built_Metal"):
    """Iron bars along a line of 3D points."""
    line = np.asarray(line, float)
    for p, q in zip(line[:-1], line[1:]):
        size = np.linalg.norm(q - p)
        if size < 0.1:
            continue
        along = (q - p) / size
        level = unit(np.array([along[0], 0, along[2]]))
        axes = np.stack([along, unit(np.cross(np.cross(along, UP), along)), unit(np.cross(along, UP))])
        for y, r in ((high, 0.022), (0.1, 0.012)):
            mesh.box(skin, p + y * UP, axes, (0, -r, -r), (size, r, r), tint=tint)
        posts = max(1, round(size / 1.8))
        upright = np.stack([level, UP, np.cross(level, UP)])
        for k in range(posts + 1):
            mesh.box(skin, p + along * size * k / posts, upright, (-0.02, -0.05, -0.02), (0.02, high + 0.04, 0.02), tint=tint)
        for s in np.arange(gap, size - 0.02, gap) if near else ():
            mesh.box(skin, p + along * s, upright, (-0.007, 0.1, -0.007), (0.007, high, 0.007), "+v-v", tint=tint)


def boulder(mesh, centre, size, skin="Built_Limestone", tint=(0.75, 0.75, 0.76), moss=0.6):
    """A weathered field stone: a sphere pushed out of shape."""
    turn, tilt = np.meshgrid(np.linspace(0, 2 * np.pi, 9), np.linspace(0, np.pi, 6), indexing="ij")
    ball = np.stack([np.cos(turn) * np.sin(tilt), np.cos(tilt), np.sin(turn) * np.sin(tilt)], -1).reshape(-1, 3)
    lean = mesh.random.normal(0, 1, (5, 3))
    out = 1 + 0.12 * np.sin(ball @ lean.T * 1.6).sum(1, keepdims=True)
    points = centre + ball * out * np.asarray(size)
    i, j = np.meshgrid(np.arange(8), np.arange(5), indexing="ij")
    a = (i * 6 + j).ravel()
    faces = np.concatenate([np.stack([a, a + 6, a + 7], 1), np.stack([a, a + 7, a + 1], 1)])
    uv = np.stack([turn.ravel(), tilt.ravel()], 1) * np.mean(size) / 2
    mesh.add(skin, points, unit(ball / np.asarray(size)), uv, faces, tint=tint, moss=moss)


def weighted_roof(house, piece, step=1.15):
    """Split poles laid level across the shingles, held down with stones."""
    west, south, east, north = piece.shape.bounds
    axes = np.stack([piece.u, piece.v, piece.n])
    for y in np.arange(south + 0.5, north - 0.35, step):
        line = piece.shape.buffer(-0.12).intersection(shapely.LineString([(west, y), (east, y)]))
        for part in shapely.get_parts(line):
            if part.length < 0.6:
                continue
            a, b = part.bounds[0], part.bounds[2]
            house.mesh.box("Built_Beam", piece.at([a, y]), axes, (0, -0.05, 0.03), (b - a, 0.05, 0.12), tint=(0.62, 0.58, 0.54), moss=0.3)
            for x in np.arange(a + 0.4, b - 0.2, 0.95) if house.near else ():
                x = x + house.mesh.random.normal(0, 0.12)
                size = house.mesh.random.uniform([0.14, 0.08, 0.11], [0.24, 0.13, 0.17])
                boulder(house.mesh, piece.at([x, y + 0.13]) + piece.n * (0.03 + size[1] * 0.7), size)


def firewood(mesh, start, along, out, length, high, near=True):
    """Split logs stacked against a wall, cut ends outwards."""
    if not near:
        mesh.box("Built_Beam", start, np.stack([along, UP, out]), (0, 0, 0), (length, high, 0.42), tint=(1.5, 1.2, 0.85), grime=0.4)
        return
    random = mesh.random
    y = 0.06
    while y < high:
        x = 0.07 + random.uniform(0, 0.06)
        while x < length:
            r = random.uniform(0.045, 0.085)
            corners = int(random.integers(3, 7))
            turn = np.sort(random.uniform(0, 2 * np.pi, corners)) if corners < 4 else np.linspace(0, 2 * np.pi, corners, False) + random.uniform(0, 1)
            shape = shapely.Polygon(np.stack([x + np.cos(turn) * r, y + np.sin(turn) * r], 1)).convex_hull
            if shape.geom_type == "Polygon" and shape.area > 0.002:
                tone = random.uniform(0.75, 1.3)
                mesh.prism("Built_Beam", shape, start, along, UP, 0.36 + random.uniform(0, 0.07), back=False,
                           tint=(1.7 * tone, 1.3 * tone, 0.85 * tone), grime=0.2)
            x += r * 1.75
        y += 0.125
