"""Windows, shutters, doors, balconies and flower boxes, in the frame of one wall: u along it, v up, d out of it."""

import numpy as np
import shapely

import relief
from flower_boxes import flower_box
from mesh import swatch, unit
from surveyed import UP

CREAM = swatch("E9E4D6")
IRON = swatch("3D3630")


class Wall:
    """One wall being furnished. `near` asks for real joinery, otherwise flat stand-ins of the same size and colour."""

    def __init__(self, mesh, plane, near):
        self.mesh, self.near = mesh, near
        self.n = plane.n
        self.u = plane.u
        self.origin = plane.origin.copy()
        self.origin[1] = 0
        self.axes = np.stack([self.u, UP, self.n])
        self.shape = shapely.transform(plane.shape, lambda p: np.stack([(plane.at(p) - self.origin) @ self.u, plane.at(p)[:, 1]], 1)).buffer(0)
        self.holes = []
        self.fine = near
        self.detail = None

    def at(self, u, v, d=0.0):
        return self.origin + self.u * u + UP * v + self.n * d

    def box(self, skin, u, v, d, skip="-w", **look):
        self.mesh.box(skin, self.origin, self.axes, (u[0], v[0], d[0]), (u[1], v[1], d[1]), skip, **look)

    def face(self, skin, u, v, d, uv=None, **look):
        a, b = u
        c, e = v
        corners = [self.at(a, c, d), self.at(b, c, d), self.at(b, e, d), self.at(a, e, d)]
        self.mesh.quads(skin, [corners], [uv or [[0, 0], [1, 0], [1, 1], [0, 1]]], **look)

    def room_for(self, u, v, w, h, margin=0.3):
        return self.shape.buffer(1e-6).contains(shapely.box(u - margin, v - margin * 0.6, u + w + margin, v + h + margin * 0.5))


def rail(wall, skin, tint, a, b, wide, d):
    """A flat bar between two points of the wall's plane, from depth d[0] to d[1]."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    if np.linalg.norm(b - a) < 1e-3:
        return
    along = (b - a) / np.linalg.norm(b - a)
    side = np.array([-along[1], along[0]])
    axes = np.stack([wall.u * along[0] + UP * along[1], wall.u * side[0] + UP * side[1], wall.n])
    wall.mesh.box(skin, wall.at(*a), axes, (0, -wide / 2, d[0]), (np.linalg.norm(b - a), wide / 2, d[1]), tint=tint)


def window(wall, u, v, w, h, style, arch=False):
    """A casement window with two sashes, set into the wall."""
    paint = "Built_Paint"
    frame, casing = style.frame, style.casing
    wall.mesh.random.random()
    seed = float(wall.mesh.random.random())
    if not wall.near:
        wall.face(paint, (u - 0.06, u + w + 0.06), (v - 0.06, v + h + 0.06), 0.02, tint=casing or frame, grime=0.2)
        half = w / 2
        for k in (0, 1):
            wall.face("Built_Window", (u + 0.05 + k * half, u + half - 0.05 + k * half), (v + 0.06, v + h - 0.06), 0.032,
                      [[k / 2, 0], [k / 2 + 0.5, 0], [k / 2 + 0.5, 1], [k / 2, 1]], seed=seed, moss=1)
        return
    opening = shapely.box(u, v, u + w, v + h)
    if arch:
        opening = opening.difference(shapely.box(u, v + h - w / 2, u + w, v + h)).union(
            shapely.Point(u + w / 2, v + h - w / 2).buffer(w / 2, quad_segs=8))
    wall.holes.append(opening)
    deep = style.reveal
    ring = np.array(shapely.geometry.polygon.orient(opening).exterior.coords)
    p = np.array([wall.at(*k) for k in ring])
    run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(ring, axis=0), axis=1))])
    corners = np.stack([p[1:], p[:-1], p[:-1] - wall.n * deep, p[1:] - wall.n * deep], 1)
    uv = np.stack([np.stack([run[1:], 0 * run[1:]], 1), np.stack([run[:-1], 0 * run[1:]], 1),
                   np.stack([run[:-1], 0 * run[1:] + deep], 1), np.stack([run[1:], 0 * run[1:] + deep], 1)], 1) / 2
    wall.mesh.quads(style.reveal_skin, corners, uv, tint=style.reveal_tint, grime=0.2)
    back = -deep - 0.02
    glass = opening.bounds
    uv = lambda q: (q - [glass[0], glass[1]]) / [w, h]
    wall.mesh.sheet("Built_Window", opening, wall.at(0, 0, back), wall.u, UP, 0, uv=uv, seed=seed)
    # Fixed frame, then two sashes with their own rebate, then glazing bars.
    border = opening.difference(opening.buffer(-0.055, join_style="mitre"))
    wall.mesh.prism(paint, border, wall.at(0, 0, back), wall.u, UP, 0.075, back=False, tint=frame)
    if not wall.fine:
        wall.box(paint, (u + w / 2 - 0.036, u + w / 2 + 0.036), (v, v + h), (back, back + 0.054), tint=frame)
        wall.box(style.sill[0], (u - 0.104, u + w + 0.104), (v - 0.07, v), (-deep, 0.116), tint=style.sill[1])
        if casing:
            surround = opening.buffer(style.casing_wide, join_style="mitre").difference(opening)
            wall.mesh.sheet(paint, surround, wall.at(0, 0, 0.02), wall.u, UP, 0, tint=casing)
        return
    inner = opening.buffer(-0.055, join_style="mitre")
    sashes = [inner] if w < 0.62 else [inner.intersection(shapely.box(u, v, u + w / 2 - 0.004, v + h + 1)),
                                       inner.intersection(shapely.box(u + w / 2 + 0.004, v, u + w, v + h + 1))]
    for sash in sashes:
        wall.mesh.prism(paint, sash.difference(sash.buffer(-0.048, join_style="mitre")), wall.at(0, 0, back), wall.u, UP, 0.058, back=False,
                        tint=frame)
        if wall.detail is not None:
            relief.sash_bead(wall, sash, back, frame)
        a, c, b, e = sash.buffer(-0.04, join_style="mitre").bounds
        for k in range(1, style.panes):
            y = c + (e - c) * k / style.panes
            wall.box(paint, (a, b), (y - 0.012, y + 0.012), (back, back + 0.04), tint=frame)
        if style.panes > 2 and b - a > 0.42:
            wall.box(paint, ((a + b) / 2 - 0.011, (a + b) / 2 + 0.011), (c, e), (back, back + 0.036), tint=frame)
    if casing and not arch:
        t, wide = 0.028, style.casing_wide
        d = (0.0, t)
        wall.box(paint, (u - wide, u), (v - 0.02, v + h), d, tint=casing, grime=0.25)
        wall.box(paint, (u + w, u + w + wide), (v - 0.02, v + h), d, tint=casing, grime=0.25)
        wall.box(paint, (u - wide - 0.03, u + w + wide + 0.03), (v + h, v + h + wide * 1.15), (0, t + 0.012), tint=casing, grime=0.25)
        for centre in (u - wide * 0.72, u + w + wide * 0.72):
            wall.box(paint, (centre - 0.009, centre + 0.009), (v, v + h), (t, t + 0.014), tint=casing, grime=0.4)
        wall.box(paint, (u - wide - 0.035, u + w + wide + 0.035), (v + h + wide, v + h + wide + 0.024),
                 (0, 0.067), tint=casing, grime=0.48)
        if style.hood:
            wall.box(paint, (u - wide - 0.08, u + w + wide + 0.08), (v + h + wide * 1.15, v + h + wide * 1.15 + 0.05), (0, 0.1), tint=casing)
    elif casing:
        around = opening.buffer(style.casing_wide, quad_segs=10, join_style="mitre").difference(opening)
        around = around.intersection(shapely.box(u - 1, v, u + w + 1, v + h + 1))
        wall.mesh.prism(paint, around, wall.at(0, 0, 0), wall.u, UP, 0.05, back=False, tint=casing, grime=0.25)
        key = shapely.Polygon([(u + w / 2 - 0.09, v + h - 0.03), (u + w / 2 + 0.09, v + h - 0.03), (u + w / 2 + 0.14, v + h + 0.3),
                               (u + w / 2 - 0.14, v + h + 0.3)])
        wall.mesh.prism(paint, key, wall.at(0, 0, 0), wall.u, UP, 0.11, back=False, tint=casing)
    skin, tint = style.sill
    wall.box(skin, (u - 0.11, u + w + 0.11), (v - 0.084, v), (-deep, 0.112), tint=tint, grime=0.5)
    wall.box(skin, (u - 0.125, u + w + 0.125), (v - 0.042, v), (-deep, 0.143), tint=tint, grime=0.53)


def shutters(wall, u, v, w, h, style):
    """Two leaves folded back against the wall, with slats."""
    tint, leaf = style.shutter, w / 2 + 0.02
    for side in (-1, 1):
        a = u - 0.07 - leaf if side < 0 else u + w + 0.07
        if not wall.shape.contains(shapely.box(a - 0.04, v, a + leaf + 0.04, v + h)):
            continue
        if not wall.fine:
            wall.box("Built_Paint", (a, a + leaf), (v, v + h), (0.0, 0.05), "-w-v", tint=tint, grime=0.2)
            continue
        d = (0.03, 0.068)
        s = 0.055
        look = dict(tint=tint, grime=0.3)
        wall.box("Built_Paint", (a, a + s), (v, v + h), d, "", **look)
        wall.box("Built_Paint", (a + leaf - s, a + leaf), (v, v + h), d, "", **look)
        rows = [(0, 0.09), (h * 0.48, h * 0.48 + 0.07), (h - 0.08, h)]
        for low, high in rows:
            wall.box("Built_Paint", (a + s, a + leaf - s), (v + low, v + high), d, "-u+u", **look)
        for (_, low), (high, _) in zip(rows[:-1], rows[1:]):
            count = max(3, int((high - low) / 0.062))
            pitch = (high - low) / count
            for k in range(count):
                y = v + low + pitch * k
                p = [wall.at(a + s, y, 0.066), wall.at(a + leaf - s, y, 0.066), wall.at(a + leaf - s, y + pitch * 1.15, 0.036),
                     wall.at(a + s, y + pitch * 1.15, 0.036)]
                wall.mesh.quads("Built_Paint", [p], [[[0, 0], [leaf, 0], [leaf, 0.06], [0, 0.06]]], **look)
                q = [p[1], p[0], p[0] - 0.006 * UP - 0.012 * wall.n, p[1] - 0.006 * UP - 0.012 * wall.n]
                wall.mesh.quads("Built_Paint", [q], [[[0, 0], [leaf, 0], [leaf, 0.01], [0, 0.01]]], **look)
        hinge = a + (0.025 if side > 0 else leaf - 0.025)
        for y in (v + 0.044, v + h - 0.04):
            wall.mesh.tube("Built_Metal", [wall.at(hinge, y + dy, 0.078) for dy in (-0.046, 0.046)], 0.013, 6, tint=IRON)
            wall.box("Built_Metal", (hinge, hinge + side * leaf * 0.61), (y - 0.014, y + 0.014), (0.068, 0.075), tint=IRON)
            if wall.detail is not None:
                for dy in (-0.047, 0.047):
                    cap = wall.at(hinge, y + dy, 0.078)
                    step = UP * np.sign(dy)
                    wall.detail.tube("Built_Metal", [cap - step * 0.002, cap + step * 0.004, cap + step * 0.01],
                                     [0.015, 0.015, 0.007], 10, tint=IRON, seed=0.4)
            for t in (0.16, 0.54):
                wall.mesh.tube("Built_Metal", [wall.at(hinge + side * t * leaf, y, z) for z in (0.074, 0.081)],
                               0.009, 5, tint=(0.16, 0.14, 0.115))
        # The iron catch that holds it back.
        wall.box("Built_Metal", (a + leaf / 2 - 0.012, a + leaf / 2 + 0.012), (v - 0.06, v + 0.03), (0, 0.085), tint=(0.06, 0.06, 0.06))


def door(wall, u, v, w, h, style, wide_leaf=False):
    skin, tint = style.door
    if not wall.fine:
        wall.face(skin, (u, u + w), (v, v + h), 0.03, [[0, 0], [w / 2, 0], [w / 2, h / 2], [0, h / 2]], tint=tint, grime=0.4)
        return
    wall.holes.append(shapely.box(u, v, u + w, v + h))
    for a, b in ((u, u), (u + w, u + w)):
        side = [wall.at(a, v), wall.at(a, v, -0.14), wall.at(a, v + h, -0.14), wall.at(a, v + h)]
        wall.mesh.quads(style.reveal_skin, [side if a > u else side[::-1]], [[[0, 0], [0.1, 0], [0.1, 1], [0, 1]]], tint=style.reveal_tint)
    top = [wall.at(u, v + h, -0.14), wall.at(u + w, v + h, -0.14), wall.at(u + w, v + h), wall.at(u, v + h)]
    wall.mesh.quads(style.reveal_skin, [top], [[[0, 0], [1, 0], [1, 0.1], [0, 0.1]]], tint=style.reveal_tint)
    wall.box(skin, (u, u + w), (v, v + h), (-0.16, -0.12), tint=tint, grime=0.5)
    post, stain = "Built_Beam", style.trim
    for a in (u - 0.12, u + w):
        wall.box(post, (a, a + 0.12), (v, v + h), (-0.02, 0.04), tint=stain, grime=0.4)
    wall.box(post, (u - 0.16, u + w + 0.16), (v + h, v + h + 0.15), (-0.02, 0.06), tint=stain)
    wall.box("Built_Limestone", (u - 0.15, u + w + 0.15), (v - 0.35, v), (-0.15, 0.42), tint=(0.8, 0.8, 0.8), moss=0.3, grime=0.5)
    if wide_leaf:
        for y in (v + 0.35, v + h - 0.45):
            wall.box(post, (u + 0.04, u + w - 0.04), (y, y + 0.13), (-0.12, -0.08), tint=stain)
        rail(wall, post, stain, (u + 0.1, v + 0.5), (u + w - 0.1, v + h - 0.4), 0.12, (-0.12, -0.08))
    else:
        for low, high in ((0.16, 0.9), (1.05, h - 0.15)):
            pane = (u + 0.13, u + w - 0.13), (v + low, v + high)
            glazed = low > 1
            if glazed:
                wall.face("Built_Window", *pane, -0.112, seed=float(wall.mesh.random.random()))
            for a, b in (((pane[0][0], pane[0][0] + 0.03), pane[1]), ((pane[0][1] - 0.03, pane[0][1]), pane[1]),
                         (pane[0], (pane[1][0], pane[1][0] + 0.03)), (pane[0], (pane[1][1] - 0.03, pane[1][1]))):
                wall.box(skin, a, b, (-0.12, -0.095), tint=tint)
        entrance(wall, u, v, w, h)
        wall.box("Built_Metal", (u + w - 0.12, u + w - 0.1), (v + 0.98, v + 1.1), (-0.12, -0.06), tint=(0.35, 0.33, 0.28))


def entrance(wall, u, v, w, h):
    """Letter box, enamel shade, bracket and an exposed cable."""
    shade = swatch("344335")
    x = u - 0.4 if wall.room_for(u - 0.58, v + 0.9, 0.38, 1.2, 0) else u + w + 0.4
    if not wall.room_for(x - 0.18, v + 0.9, 0.36, 1.2, 0):
        return
    for wide, y, top, d, tint in ((0.18, 0.92, 1.21, 0.15, shade), (0.195, 1.21, 1.24, 0.17, IRON),
                                  (0.135, 1.135, 1.16, 0.152, IRON), (0.065, 1.03, 1.065, 0.154, CREAM)):
        wall.box("Built_Metal", (x - wide, x + wide), (v + y, v + top), (0, d), tint=tint, grime=0.48)
    wall.mesh.tube("Built_Metal", [wall.at(x, v + h + y, z) for y, z in [(-0.18, 0), (-0.18, 0.19), (-0.21, 0.25), (-0.29, 0.25)]],
                   0.018, 8, tint=IRON)
    wall.mesh.tube("Built_Metal", [wall.at(x, v + h - 0.28 - y, 0.25) for y in (0, 0.04, 0.1, 0.116)],
                   [0.04, 0.06, 0.145, 0.15], 12, tint=shade)
    wall.mesh.tube("Built_Gloss", [wall.at(x, v + h - y, 0.25) for y in (0.38, 0.43, 0.49, 0.51)],
                   [0.058, 0.066, 0.045, 0.013], 10, tint=CREAM)
    wall.mesh.tube("Built_Metal", [wall.at(x, v + y, 0.027) for y in (1.24, h - 0.19)], 0.008, 5, tint=IRON)


# Half outlines of sawn balcony boards: height share, half width in metres.
BOARDS = [
    [(0, 0.062), (0.12, 0.062), (0.2, 0.03), (0.3, 0.058), (0.5, 0.036), (0.7, 0.058), (0.8, 0.03), (0.88, 0.062), (1, 0.062)],
    [(0, 0.066), (0.3, 0.066), (0.42, 0.032), (0.5, 0.026), (0.58, 0.032), (0.7, 0.066), (1, 0.066)],
    [(0, 0.05), (0.18, 0.05), (0.24, 0.033), (0.31, 0.05), (0.69, 0.05), (0.76, 0.033), (0.82, 0.05), (1, 0.05)],
]


def balcony(wall, u, v, deep, style, flowers=True, ends=True):
    """A timber balcony on joists, with a sawn board, bar or crossed railing."""
    wood, stain = style.balcony_skin, style.balcony
    a, b = u
    high = 0.98
    wall.box(wood, u, (v - 0.09, v), (0, deep + 0.05), tint=stain, grime=0.3)
    if not wall.fine:
        for low, top in ((v + 0.06, v + high),):
            wall.box(wood, u, (low, top), (deep - 0.03, deep), "", tint=stain, grime=0.3)
        for x in u if ends else ():
            wall.box(wood, (x - 0.02, x + 0.02), (v, v + high), (0, deep), "", tint=stain)
        if flowers:
            flower_box(wall, (a + 0.1, b - 0.1), v + high - 0.24, deep + 0.01, style)
        return
    count = max(2, int((b - a) / 1.1) + 1)
    for x in np.linspace(a + 0.12, b - 0.12, count):
        wall.box(wood, (x - 0.06, x + 0.06), (v - 0.27, v - 0.09), (0, deep - 0.05), tint=stain)
        if style.brackets and not any(h.intersects(shapely.box(x - 0.08, v - 0.91, x + 0.08, v - 0.31)) for h in wall.holes):
            brace = shapely.Polygon([(0, -0.27), (deep * 0.75, -0.27), (deep * 0.7, -0.36), (deep * 0.25, -0.5), (0.1, -0.85), (0, -0.9)])
            wall.mesh.prism(wood, brace, wall.at(x + 0.045, v), wall.n, UP, 0.09, tint=stain)
    runs = [(wall.at(a, v, deep), wall.u, wall.n, b - a)]
    if ends:
        runs += [(wall.at(a, v, 0), wall.n, -wall.u, deep), (wall.at(b, v, 0), wall.n, wall.u, deep)]
    for start, along, out, size in runs:
        axes = np.stack([along, UP, np.cross(along, UP)])
        near = lambda low, top, **k: wall.mesh.box(wood, start, axes, low, top, tint=stain, grime=0.3, **k)
        near((-0.02, high - 0.05, -0.055), (size + 0.02, high, 0.055))
        near((0, 0.07, -0.03), (size, 0.14, 0.03))
        near((0, high - 0.16, -0.03), (size, high - 0.1, 0.03))
        posts = max(1, int(size / 1.7))
        for x in np.linspace(0, size, posts + 1):
            near((x - 0.045, -0.1, -0.045), (x + 0.045, high, 0.045))
        low, top = 0.13, high - 0.13
        if style.railing == "crossed":
            bays = max(1, round(size / 0.62))
            for k in range(bays):
                x0, x1 = size * k / bays, size * (k + 1) / bays
                for p, q in (((x0, low), (x1, top)), ((x0, top), (x1, low))):
                    p3, q3 = start + along * p[0] + UP * p[1], start + along * q[0] + UP * q[1]
                    way = unit(q3 - p3)
                    turned = np.stack([way, np.cross(axes[2], way), axes[2]])
                    wall.mesh.box(wood, p3, turned, (0, -0.022, -0.016), (np.linalg.norm(q3 - p3), 0.022, 0.016), tint=stain)
                near(((x0 + x1) / 2 - 0.018, low, -0.014), ((x0 + x1) / 2 + 0.018, top, 0.014))
        elif style.railing == "iron":
            for x in np.arange(0.06, size, 0.115):
                near((x - 0.008, low, -0.008), (x + 0.008, top, 0.008))
        else:
            half = np.array(BOARDS[style.railing])
            outline = np.concatenate([half * [1, 1], (half * [1, -1])[::-1]])
            profile = np.stack([outline[:, 1], low + outline[:, 0] * (top - low)], 1)
            pitch = half[:, 1].max() * 2 + 0.022
            bays = max(1, int(size / pitch))
            face = np.cross(along, UP)
            for x in (np.arange(bays) + 0.5) * size / bays:
                offset = wall.mesh.random.random(2) * 0.6
                board = shapely.Polygon(profile + offset)
                origin = start + along * (x - offset[0]) - UP * offset[1] - face * 0.012
                tone = tuple(np.array(stain) * wall.mesh.random.uniform(0.82, 1.1))
                wall.mesh.prism(wood, board, origin, along, UP, 0.024, tint=tone, grime=0.3)
                if wall.detail is not None:
                    centre = start + along * x + UP * (low + top) / 2 + face * 0.013
                    relief.rosette(wall.detail, centre, along, face, tone)
    if flowers:
        wall_length = b - a - 0.2
        boxes = max(1, round(wall_length / 1.0))
        for k in range(boxes):
            x = a + 0.1 + wall_length * k / boxes
            if boxes < 3 or wall.mesh.random.random() < 0.96:
                flower_box(wall, (x + 0.03, x + wall_length / boxes - 0.03), v + high - 0.22, deep + 0.05, style)
