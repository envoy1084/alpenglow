"""A small solid modelling kit. Builders add shapes in the game's own axes and save one .model.

Axes: X right, Y up, -Z front, metres. The file layout is the one Art/Models/export_model.py writes.
"""

import json
import struct
from contextlib import contextmanager

import numpy as np

from atlas import BOARDS, PILE, WALL

# Metres covered by one repeat of each skin.
SCALE = dict(Deck=2.0, Siding=2.0, Timber=0.8, Concrete=2.7, Paint=1.2, SteelZinc=0.4, Rust=0.8, Canvas=0.5,
             Bark=0.7, Window=1.0, Ends=1.0, Tile=1.3, Rope=1.0)

SHADED = ("Varnish", "Deck", "Siding", "Wall", "Concrete")


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def shift(x=0.0, y=0.0, z=0.0):
    m = np.eye(4)
    m[:3, 3] = x, y, z
    return m


def spin(degrees, axis="y"):
    """Right handed about an axis, so +Y turns the front (-Z) towards -X."""
    a, i = np.radians(degrees), "xyz".index(axis)
    j, k = (i + 1) % 3, (i + 2) % 3
    m = np.eye(4)
    m[j, j] = m[k, k] = np.cos(a)
    m[k, j], m[j, k] = np.sin(a), -np.sin(a)
    return m


def octahedral(n):
    n = n / np.maximum(np.abs(n).sum(1, keepdims=True), 1e-9)
    side = np.where(n[:, :2] >= 0, 1, -1)
    flat = np.where(n[:, 2:3] >= 0, n[:, :2], (1 - np.abs(n[:, 1::-1])) * side)
    return np.round(flat * 32767).astype("<i2")


def write_model(path, groups, panels=()):
    """`groups` maps (part, origin, skin, tint) to pieces of (vertices, triangles). Returns triangles and draws."""
    parts, blocks, indices, base, start = [], [], [], 0, 0
    for (name, origin, skin, tint), pieces in sorted(groups.items()):
        offset, tables, faces = 0, [], []
        for table, triangles in pieces:
            tables.append(table)
            faces.append(triangles + offset)
            offset += len(table)
        blocks.append(np.concatenate(tables))
        indices.append((np.concatenate(faces).reshape(-1) + base).astype("<u4"))
        parts.append(dict(name=name, skin=skin, tint=tint, origin=origin, start=start, count=len(indices[-1])))
        base += offset
        start += len(indices[-1])
    header = dict(vertices=base, indices=start, parts=parts)
    if panels:
        header["panels"] = panels
    head = json.dumps(header).encode()
    head += b" " * (-(8 + len(head)) % 16)
    with open(path, "wb") as sink:
        sink.write(b"AMDL" + struct.pack("<I", len(head)) + head)
        for block in blocks + indices:
            sink.write(block.tobytes())
    return start // 3, len(parts)


class Mesh:
    """`far` asks builders for the version seen from a distance: same outline, no bolts or bevels."""

    def __init__(self, far=False, seed=1):
        self.far = far
        self.rng = np.random.default_rng(seed)
        self.place = np.eye(4)
        self.part = ("", (0.0, 0.0, 0.0))
        self.groups = {}
        self.wear = None
        # Boxes the kayak can bump into: centre, half size, degrees about +Y.
        self.solids = []

    # Placing

    @contextmanager
    def at(self, *moves):
        before = self.place
        for move in moves:
            self.place = self.place @ move
        yield
        self.place = before

    @contextmanager
    def moving(self, name, x, y, z):
        """A part the game can turn about its own origin."""
        before = self.part
        self.part = (name, tuple(float(v) for v in (self.place @ [x, y, z, 1])[:3]))
        yield
        self.part = before

    def solid(self, x, y, z, w, h, d):
        """A box for collisions, by its full size."""
        centre = (self.place @ [x, y, z, 1])[:3]
        turn = np.degrees(np.arctan2(self.place[0, 2], self.place[2, 2]))
        self.solids.append([round(float(v), 3) for v in (*centre, w / 2, h / 2, d / 2, turn)])

    # Raw geometry

    def add(self, skin, points, normals, uvs, faces, tint=(1, 1, 1)):
        """`tint` is linear and multiplies the skin."""
        tint = (tint,) * 3 if np.isscalar(tint) else tint
        if skin in SHADED:
            # Boards and stones differ in tone, but only by steps, so that a thousand of them share a few draws.
            step = 2 if self.far else 5
            tint = 2 ** (np.round(np.log2(np.maximum(tint, 1e-3)) * step) / step)
        points = np.asarray(points, float) @ self.place[:3, :3].T + self.place[:3, 3] - self.part[1]
        normals = unit(np.asarray(normals, float) @ np.linalg.inv(self.place[:3, :3]))
        table = np.empty(len(points), [("p", "<f4", 3), ("n", "<i2", 2), ("t", "<f4", 2)])
        table["p"], table["n"], table["t"] = points, octahedral(normals), uvs
        key = (*self.part, "Shore_" + skin, tuple(round(float(t), 3) for t in tint))
        self.groups.setdefault(key, []).append((table, np.asarray(faces, np.int64).reshape(-1, 3)))

    def grid(self, skin, points, tint=(1, 1, 1), uv=None, scale=None, closed=False, flip=False):
        """A smooth surface through rows of points. UV defaults to metres along both ways."""
        points = np.asarray(points, float)
        rows, columns = points.shape[:2]
        if uv is None:
            scale = scale or SCALE.get(skin, 1)
            steps = np.linalg.norm(np.diff(points, axis=1), axis=2).mean(0)
            rises = np.linalg.norm(np.diff(points, axis=0), axis=2).mean(1)
            u, v = np.r_[0, np.cumsum(steps)] / scale, np.r_[0, np.cumsum(rises)] / scale
            uv = np.stack(np.meshgrid(u, v), 2)
        a = np.gradient(points, axis=1) if columns > 1 else np.zeros_like(points)
        b = np.gradient(points, axis=0)
        if closed:
            a[:, [0, -1]] = (points[:, [1]] - points[:, [-2]]) / 2
        normal = np.cross(b, a)
        # Poles have no width of their own. They take the mean direction of the ring next to them.
        for row, near in ((0, 1), (-1, -2)):
            if np.linalg.norm(normal[row], axis=1).max() < 1e-7:
                normal[row] = unit(normal[near]).mean(0)
        normal = unit(normal) * (-1 if flip else 1)
        i = np.arange((rows - 1) * columns).reshape(rows - 1, columns)[:, :-1]
        quads = np.stack([i, i + columns, i + 1, i + 1, i + columns, i + columns + 1], 2)
        self.add(skin, points.reshape(-1, 3), normal.reshape(-1, 3), np.asarray(uv, float).reshape(-1, 2), quads,
                 tint)

    # Solids

    def box(self, skin, x, y, z, w, h, d, tint=(1, 1, 1), bevel=0.006, board=None):
        """Centre and size. `board` picks the photographed board of a plank skin. Grain follows the longest side."""
        half = np.array([w, h, d]) / 2
        inner = half - (0 if self.far else min(bevel, half.min() * 0.45))
        corners, normals, faces = [], [], []
        index = {}
        for axis in range(3):
            for sign in (-1, 1):
                for s in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    v, n = np.zeros(3), np.zeros(3)
                    v[axis], n[axis] = sign * half[axis], sign
                    v[(axis + 1) % 3], v[(axis + 2) % 3] = s[0] * inner[(axis + 1) % 3], s[1] * inner[(axis + 2) % 3]
                    key = tuple(np.sign(v).astype(int)) + (axis,)
                    index[key] = len(corners)
                    corners.append(v)
                    normals.append(n)
                base = len(corners) - 4
                order = [0, 1, 2, 0, 2, 3] if sign > 0 else [0, 2, 1, 0, 3, 2]
                faces += [base + k for k in order]
        if not self.far and bevel:
            for axis in range(3):
                j, k = (axis + 1) % 3, (axis + 2) % 3
                for a in (-1, 1):
                    for b in (-1, 1):
                        def corner(end, face):
                            s = [0, 0, 0]
                            s[axis], s[j], s[k] = end, a, b
                            return index[(*s, face)]
                        p, q, r, s = corner(-1, j), corner(1, j), corner(-1, k), corner(1, k)
                        faces += [p, q, r, r, q, s]
            for sx in (-1, 1):
                for sy in (-1, 1):
                    for sz in (-1, 1):
                        faces += [index[(sx, sy, sz, axis)] for axis in range(3)]
        points = np.array(corners)
        uvs = self.wood(points, normals, half, skin, board, y)
        self.add(skin, points + [x, y, z], normals, uvs, faces, tint)
        if self.wear is not None and board is not None and skin in ("Deck", "Siding"):
            axis = 1 if skin == "Deck" else 2
            if axis == np.argmin(half) and inner.min() > 0:
                face = slice(8 * axis + 4, 8 * axis + 8)
                self.wear.plank(self.place, skin, points[face] + [x, y, z], uvs[face], tint)

    def wood(self, points, normals, half, skin, board, y):
        scale = SCALE.get(skin, 1)
        axis = np.argmax(np.abs(normals), 1)
        grain = int(np.argmax(half))
        u, v = np.empty(len(points)), np.empty(len(points))
        for face in range(3):
            here = axis == face
            others = [i for i in range(3) if i != face]
            along = grain if grain in others else others[0]
            across = next(i for i in others if i != along)
            u[here], v[here] = points[here, along], points[here, across]
            if board is not None:
                width = max(half[i] for i in range(3) if i != grain)
                v[here] = points[here, across] / width * 0.46 + 0.5
        start = self.rng.uniform(0, 1)
        if board is not None:
            return np.stack([u / scale + start, (v + int(board) % BOARDS) / BOARDS], 1)
        if skin == "Wall":
            # Courses stay level and weed stays at the waterline.
            u = np.where(axis == 0, points[:, 2], points[:, 0])
            height = np.where(axis == 1, points[:, 2], points[:, 1] + y + self.place[1, 3])
            return np.stack([u / (WALL[1] - WALL[0]) + start, (WALL[1] - height) / (WALL[1] - WALL[0])], 1)
        return np.stack([u, v], 1) / scale + [start, self.rng.uniform(0, 1)]

    def board(self, skin, x, y, z, w, h, d, tint=(1, 1, 1), loose=1.0, bevel=0.005):
        """One plank out of eight, never quite straight."""
        r = self.rng
        lean = shift(x, y + r.normal(0, 0.0012) * loose, z) @ spin(r.normal(0, 0.22) * loose)
        with self.at(lean @ spin(r.normal(0, 0.25) * loose, "x") @ spin(r.normal(0, 0.12) * loose, "z")):
            self.box(skin, 0, 0, 0, w, h, d, tint, bevel, board=r.integers(0, BOARDS))

    def beam(self, skin, a, b, w, h, tint=(1, 1, 1), bevel=0.008, board=None):
        """A squared timber from a to b, `h` tall in the vertical plane."""
        a, b = np.asarray(a, float), np.asarray(b, float)
        along = unit(b - a)
        side = np.cross([0, 1, 0], along) if abs(along[1]) < 0.999 else np.array([1.0, 0, 0])
        side = unit(side)
        m = np.eye(4)
        m[:3, 0], m[:3, 1], m[:3, 2], m[:3, 3] = side, np.cross(along, side), along, (a + b) / 2
        with self.at(m):
            self.box(skin, 0, 0, 0, w, h, np.linalg.norm(b - a), tint, bevel, board)

    def tube(self, skin, path, radius, sides=10, tint=(1, 1, 1), closed=False, scale=None, caps=True, around=None):
        """`around` is how many times the skin goes round. Ropes need whole twists."""
        path = np.asarray(path, float)
        if self.far:
            sides = max(4, sides // 2)
        along = unit(np.gradient(path, axis=0))
        if closed:
            along[[0, -1]] = unit(path[1] - path[-2])
        side = np.empty_like(path)
        first = np.cross(along[0], [0, 1, 0] if abs(along[0][1]) < 0.9 else [1, 0, 0])
        side[0] = unit(first)
        for i in range(1, len(path)):
            side[i] = unit(side[i - 1] - along[i] * (side[i - 1] @ along[i]))
        up = np.cross(along, side)
        a = np.linspace(0, 2 * np.pi, sides + 1)
        normal = side[:, None] * np.cos(a)[None, :, None] + up[:, None] * np.sin(a)[None, :, None]
        r = np.broadcast_to(np.asarray(radius, float), len(path))
        points = path[:, None] + normal * r[:, None, None]
        length = np.r_[0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]
        scale = scale or SCALE.get(skin, 1)
        turns = around or max(1, round(2 * np.pi * r.mean() / scale)) if scale > 0 else 1
        if around is None and 2 * np.pi * r.mean() < scale * 0.5:
            turns = 2 * np.pi * r.mean() / scale
        uv = np.stack(np.broadcast_arrays(a / (2 * np.pi) * turns, (length / scale)[:, None]), 2)
        rows, columns = len(path), sides + 1
        i = np.arange((rows - 1) * columns).reshape(rows - 1, columns)[:, :-1]
        faces = np.stack([i, i + 1, i + columns, i + 1, i + columns + 1, i + columns], 2)
        self.add(skin, points.reshape(-1, 3), normal.reshape(-1, 3), uv.reshape(-1, 2), faces, tint)
        if caps and not closed:
            for end, sign in ((0, -1), (-1, 1)):
                if r[end] > 0.004:
                    self.disc(skin, points[end, :-1], along[end] * sign, tint)

    def rope(self, path, radius, tint=(1, 1, 1), sides=8, closed=False):
        self.tube("Rope", path, radius, sides, tint, closed, scale=radius * 7, around=1)

    def disc(self, skin, ring, normal, tint=(1, 1, 1), uv=None):
        ring = np.asarray(ring, float)
        middle = ring.mean(0)
        a = np.linspace(0, 2 * np.pi, len(ring), endpoint=False)
        if uv is None:
            reach = 0.49 if skin == "Ends" else np.linalg.norm(ring[0] - middle) / SCALE.get(skin, 1)
            uv = 0.5 + reach * np.stack([np.cos(a), np.sin(a)], 1)
        k = np.arange(len(ring))
        faces = np.stack([np.full(len(ring), len(ring)), k, (k + 1) % len(ring)], 1)
        self.add(skin, np.vstack([ring, middle]), np.tile(normal, (len(ring) + 1, 1)), np.vstack([uv, uv.mean(0)]),
                 faces, tint)

    def lathe(self, skin, profile, sides=20, tint=(1, 1, 1), scale=None):
        """Turn (radius, height) pairs about Y. A repeated point makes a sharp edge."""
        profile = np.asarray(profile, float)
        if self.far:
            sides = max(6, sides // 2)
        cuts = [0] + [i for i in range(1, len(profile)) if np.allclose(profile[i], profile[i - 1])] + [len(profile)]
        a = np.linspace(0, 2 * np.pi, sides + 1)
        for low, high in zip(cuts, cuts[1:]):
            piece = profile[low:high]
            if len(piece) > 1:
                points = np.stack(np.broadcast_arrays(piece[:, :1] * np.cos(a), piece[:, 1:], piece[:, :1] * np.sin(a)), 2)
                self.grid(skin, points, tint, scale=scale, closed=True)

    def lathe_at(self, skin, place, profile, sides=20, tint=(1, 1, 1), scale=None):
        with self.at(shift(*place)):
            self.lathe(skin, profile, sides, tint, scale)

    def ball(self, skin, x, y, z, r, tint=(1, 1, 1), sides=16, squash=1.0):
        a = np.linspace(-np.pi / 2, np.pi / 2, sides // 2 + 1)
        with self.at(shift(x, y, z)):
            self.lathe(skin, np.stack([np.cos(a) * r, np.sin(a) * r * squash], 1), sides, tint)

    def pile(self, x, z, r, low, high, tint=(1, 1, 1), cap="Ends", solid=True):
        """A driven tree trunk, slightly bent and out of true. Heights are above the lake."""
        rng, rows = self.rng, 3 if self.far else 34
        sides = 7 if self.far else 36
        y = np.linspace(low, high - 0.012, rows)
        a = np.linspace(0, 2 * np.pi, sides + 1)
        lobes = 1 + sum(rng.normal(0, 0.014) * np.cos(k * a + rng.uniform(0, 6)) for k in (2, 3, 5))
        taper = r * (1.04 - 0.05 * (y - low) / (high - low))
        lean = rng.normal(0, 0.008, 2)
        ring = (taper[:, None] * lobes)
        if not self.far:
            # Growth checks follow the grain. Around the waterline wear is rounded and uneven.
            cracks = np.maximum(0, np.cos(11 * a + 1.3 * np.sin(3 * a))) ** 12
            tide = np.exp(-((y[:, None] + 0.058 * np.sin(a * 5)) / 0.18) ** 2)
            ring *= 1 - 0.025 * cracks - tide * (0.021 + 0.016 * np.cos(6 * a))
        points = np.stack([x + ring * np.cos(a) + lean[0] * (y - high)[:, None], np.repeat(y[:, None], sides + 1, 1),
                           z + ring * np.sin(a) + lean[1] * (y - high)[:, None]], 2)
        u = a / (2 * np.pi) * max(0.35, 2 * np.pi * r / 0.9) + rng.uniform(0, 1)
        v = (PILE[1] - y - self.place[1, 3]) / (PILE[1] - PILE[0])
        top = points[-1].copy()
        rim = np.concatenate([points, [top]])
        # The sawn edge is worn round.
        inner = np.array([x, high, z]) + (top - [x, y[-1], z]) * [0.93, 0, 0.93]
        self.grid("Pile", rim[:-1], tint, np.stack(np.broadcast_arrays(u, v[:, None]), 2), closed=True)
        self.grid("Pile", np.stack([top, inner]), tint, np.stack(np.broadcast_arrays(u, [[v[-1]], [v[-1] - 0.004]]), 2),
                  closed=True)
        if cap:
            self.disc(cap, inner[:-1], [0, 1, 0], np.array(tint) * 0.8)
        if solid:
            self.solid(x, (low + high) / 2, z, 2 * r, high - low, 2 * r)

    def plate(self, skin, outline, depth, tint=(1, 1, 1), uv=None):
        """An outline in XY (counter clockwise, convex) with a thickness along Z, centred."""
        outline = np.asarray(outline, float)
        n, k = len(outline), np.arange(len(outline))
        for sign in (1, -1):
            ring = np.column_stack([outline, np.full(n, sign * depth / 2)])
            self.disc(skin, ring, [0, 0, sign], tint, outline / SCALE.get(skin, 1) if uv is None else uv)
        for i in k:
            a, b = outline[i], outline[(i + 1) % n]
            out = [b[1] - a[1], a[0] - b[0], 0]
            edge = [[*a, depth / 2], [*b, depth / 2], [*b, -depth / 2], [*a, -depth / 2]]
            self.add(skin, edge, [out] * 4, np.zeros((4, 2)) + 0.3, [0, 1, 2, 0, 2, 3], tint)

    def sign(self, rect, x, y, z, w, h, tint=(1, 1, 1)):
        """A picture from the lettering sheet, facing +Z."""
        l, t, r, b = rect
        self.add("Signs", [[x - w / 2, y - h / 2, z], [x + w / 2, y - h / 2, z], [x + w / 2, y + h / 2, z],
                           [x - w / 2, y + h / 2, z]], [[0, 0, 1]] * 4, [[l, b], [r, b], [r, t], [l, t]],
                 [0, 1, 2, 0, 2, 3], tint)

    def bolt(self, x, y, z, r=0.011, axis="y", skin="Rust"):
        """A coach screw's head with its washer."""
        if self.far:
            return
        turn = {"y": np.eye(4), "z": spin(90, "x"), "x": spin(-90, "z"), "-z": spin(-90, "x"),
                "-x": spin(90, "z")}[axis]
        with self.at(shift(x, y, z), turn):
            self.lathe(skin, [(r * 1.9, 0), (r * 1.9, 0.002), (r * 1.9, 0.002), (r, 0.002), (r, 0.002), (r, r * 0.6),
                              (r * 0.7, r), (0, r * 1.05)], 10)

    def save(self, path):
        panels = self.wear.save(path) if self.wear else []
        return write_model(path, self.groups, panels)
