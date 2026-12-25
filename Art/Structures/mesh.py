"""A mesh in game axes (X east, Y up, Z south, metres) that knows its skins, and writes itself as a `.model`.

Beside each vertex it keeps its dressing: tint, occlusion, moss, grime and a random number. See Shaders/Models/Structures.metal.
"""

import json
import struct

import numpy as np
import shapely

import occlusion

# Metres that one repeat of each skin covers, across and up.
REACH = {
    "Built_Clay": (2.6, 2.1), "Built_Slate": (4.2, 3.9), "Built_Shingle": (3.0, 3.0), "Built_Log": (2.6, 2.6),
    "Built_Board": (2.0, 2.0), "Built_GreyBoard": (1.5, 1.5), "Built_NewBoard": (1.9, 1.9), "Built_Beam": (0.6, 0.6),
    "Built_Plaster": (2.4, 2.4), "Built_Rubble": (3.4, 3.4), "Built_Ashlar": (3.4, 3.4), "Built_Limestone": (2.6, 2.6),
    "Built_Asphalt": (3.0, 3.0),
}
WHITE = (1.0, 1.0, 1.0)


def swatch(hexadecimal):
    """Linear colour of an sRGB swatch, as a tint for the plain skins (their maps are nearly white)."""
    return tuple(((int(hexadecimal[i : i + 2], 16) / 255) ** 2.2) / 0.84 for i in (0, 2, 4))


def unit(v):
    v = np.asarray(v, float)
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def triangles(shape):
    """Triangulate a polygon with holes. Returns points and faces."""
    points, faces = [], []
    for part in shapely.get_parts(shape):
        if part.geom_type != "Polygon" or part.area < 1e-5:
            continue
        for piece in shapely.get_parts(shapely.constrained_delaunay_triangles(part)):
            corner = np.array(piece.exterior.coords)[:3]
            a, b = corner[1] - corner[0], corner[2] - corner[0]
            if a[0] * b[1] - a[1] * b[0] < 0:
                corner = corner[::-1]
            faces.append(np.arange(3) + 3 * len(faces))
            points.append(corner)
    if not points:
        return np.zeros((0, 2)), np.zeros((0, 3), int)
    return np.concatenate(points), np.array(faces)


class Mesh:
    def __init__(self, seed=0):
        self.blocks = {}
        self.details = []
        self.random = np.random.default_rng(seed)

    def add(self, skin, points, normals, uv, faces, tint=WHITE, moss=0.0, grime=0.0, seed=None):
        n = len(points)
        if n == 0 or len(faces) == 0:
            return
        look = np.ones((n, 7), np.float32)
        look[:, :3], look[:, 3], look[:, 4] = tint, moss, grime
        look[:, 5] = self.random.random() if seed is None else seed
        self.blocks.setdefault(skin, []).append(
            (np.asarray(points, np.float32), np.asarray(normals, np.float32), np.asarray(uv, np.float32),
             np.asarray(faces, np.int64), look))

    def quads(self, skin, corners, uv, normals=None, **look):
        """Corners (n, 4, 3) run anticlockwise seen from the front."""
        corners = np.asarray(corners, float).reshape(-1, 4, 3)
        n = len(corners)
        if normals is None:
            normals = unit(np.cross(corners[:, 2] - corners[:, 0], corners[:, 3] - corners[:, 1]))
            normals = np.repeat(normals[:, None], 4, 1)
        faces = (np.arange(n)[:, None, None] * 4 + np.array([[0, 1, 2], [0, 2, 3]])).reshape(-1, 3)
        look = {k: np.repeat(v, 4, 0) if isinstance(v, np.ndarray) and len(v) == n else v for k, v in look.items()}
        self.add(skin, corners.reshape(-1, 3), normals.reshape(-1, 3), np.asarray(uv, float).reshape(-1, 2), faces, **look)

    def box(self, skin, origin, axes, low, high, skip="", **look):
        """A box between two corners of a local frame. The grain runs along its longest side. `skip` names axes ends."""
        origin, axes = np.asarray(origin, float), np.asarray(axes, float)
        low, high = np.minimum(low, high), np.maximum(low, high)
        size = high - low
        across, up = REACH.get(skin, (1, 1))
        grain = int(np.argmax(size))
        upright = skin in ("Built_Board", "Built_GreyBoard", "Built_Beam")
        # Masonry keeps its courses level whatever the shape of the box.
        stone = skin in ("Built_Ashlar", "Built_Rubble", "Built_Limestone", "Built_Plaster")
        offset = self.random.random(2)
        right_handed = np.linalg.det(axes) > 0
        corners, uvs = [], []
        for axis in range(3):
            b, c = (axis + 1) % 3, (axis + 2) % 3
            for side in (0, 1):
                if f"{'-+'[side]}{'uvw'[axis]}" in skip:
                    continue
                order = [(0, 0), (1, 0), (1, 1), (0, 1)]
                if (side == 0) == right_handed:
                    order = order[::-1]
                face, uv = [], []
                for i, j in order:
                    p = np.array([low, high])[[0, 0, 0], [0, 1, 2]].copy()
                    p[axis] = (low, high)[side][axis]
                    p[b], p[c] = (low, high)[i][b], (low, high)[j][c]
                    face.append(p)
                    s, t = p[b] - low[b], p[c] - low[c]
                    if (b == 1) if stone else (c == grain):
                        s, t = t, s
                    uv.append((t / across, s / up) if upright else (s / across, t / up))
                corners.append(origin + np.array(face) @ axes)
                uvs.append(np.array(uv) + offset)
        if corners:
            self.quads(skin, corners, uvs, **look)

    def sheet(self, skin, shape, origin, u, v, spacing=1.4, uv=None, lift=None, **look):
        """A flat polygon in the plane of u and v, facing u x v, cut fine enough to carry baked shade."""
        origin, u, v = (np.asarray(k, float) for k in (origin, u, v))
        across, up = REACH.get(skin, (1, 1))
        west, south, east, north = shape.bounds
        cells = [shape]
        if spacing and max(east - west, north - south) > spacing * 1.3:
            nx = max(1, int(np.ceil((east - west) / spacing)))
            ny = max(1, int(np.ceil((north - south) / spacing)))
            x, y = np.linspace(west, east, nx + 1), np.linspace(south, north, ny + 1)
            grid = shapely.box(*(k.ravel() for k in np.meshgrid(x[:-1], y[:-1])), *(k.ravel() for k in np.meshgrid(x[1:], y[1:])))
            cells = shapely.intersection(grid, shape)
        flat, faces, count = [], [], 0
        for cell in cells:
            p, f = triangles(cell)
            flat.append(p)
            faces.append(f + count)
            count += len(p)
        flat, faces = np.concatenate(flat), np.concatenate(faces)
        if not len(flat):
            return
        normal = unit(np.cross(u, v))
        points = origin + flat[:, :1] * u + flat[:, 1:2] * v
        if lift is not None:
            points = points + lift(flat)[:, None] * normal
        self.add(skin, points, np.repeat(normal[None], len(flat), 0), flat / [across, up] if uv is None else uv(flat),
                 faces, **look)

    def prism(self, skin, shape, origin, u, v, depth, spacing=0, back=True, **look):
        """A polygon in the u, v plane given thickness along u x v, from 0 to depth."""
        origin, u, v = (np.asarray(k, float) for k in (origin, u, v))
        w = unit(np.cross(u, v))
        self.sheet(skin, shape, origin + w * depth, u, v, spacing, **look)
        if back:
            p, f = triangles(shape)
            self.add(skin, origin + p[:, :1] * u + p[:, 1:2] * v, np.repeat(-w[None], len(p), 0),
                     p / REACH.get(skin, (1, 1)), f[:, ::-1], **look)
        across, up = REACH.get(skin, (1, 1))
        for part in shapely.get_parts(shape):
            if part.geom_type != "Polygon":
                continue
            for k, ring in enumerate([part.exterior, *part.interiors]):
                ccw = shapely.is_ccw(ring) == (k == 0)
                line = np.array(ring.coords)[:, :2]
                if not ccw:
                    line = line[::-1]
                a, b = line[:-1], line[1:]
                run = np.concatenate([[0], np.cumsum(np.linalg.norm(b - a, axis=1))])
                p, q = (origin + k[:, :1] * u + k[:, 1:2] * v for k in (a, b))
                corners = np.stack([p, q, q + w * depth, p + w * depth], 1)
                uv = np.stack([np.stack([run[:-1] / across, np.zeros(len(a))], 1), np.stack([run[1:] / across, np.zeros(len(a))], 1),
                               np.stack([run[1:] / across, np.full(len(a), depth / up)], 1),
                               np.stack([run[:-1] / across, np.full(len(a), depth / up)], 1)], 1)
                self.quads(skin, corners, uv, **look)

    def tube(self, skin, path, radius, sides=8, caps=True, **look):
        """A round bar along a path. The radius may change from point to point."""
        path = np.asarray(path, float)
        radius = np.broadcast_to(radius, len(path)).astype(float)
        way = unit(np.gradient(path, axis=0))
        start = np.array([0, 1, 0]) if abs(way[0][1]) < 0.9 else np.array([1, 0, 0])
        turn = np.linspace(0, 2 * np.pi, sides + 1)
        rings, normals = [], []
        for p, d, r in zip(path, way, radius):
            a = unit(np.cross(start, d))
            b = np.cross(d, a)
            out = np.cos(turn)[:, None] * a + np.sin(turn)[:, None] * b
            rings.append(p + out * r)
            normals.append(out)
            start = b
        slope = np.gradient(radius) / np.maximum(np.linalg.norm(np.gradient(path, axis=0), axis=1), 1e-9)
        normals = unit(np.array(normals) - slope[:, None, None] * way[:, None])
        across, up = REACH.get(skin, (1, 1))
        run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
        around = turn / (2 * np.pi) * max(1, round(2 * np.pi * radius.max() / across))
        uv = np.stack(np.broadcast_arrays(around[None], run[:, None] / up), -1)
        i, j = np.meshgrid(np.arange(len(path) - 1), np.arange(sides), indexing="ij")
        a = (i * (sides + 1) + j).ravel()
        faces = np.concatenate([np.stack([a, a + 1, a + sides + 2], 1), np.stack([a, a + sides + 2, a + sides + 1], 1)])
        self.add(skin, np.array(rings).reshape(-1, 3), normals.reshape(-1, 3), uv.reshape(-1, 2), faces, **look)
        if caps:
            for end, face in ((0, -1), (-1, 1)):
                if radius[end] < 1e-3:
                    continue
                ring = np.array(rings[end])[:-1]
                fan = np.array([[0, k, k + 1] for k in range(1, sides - 1)])[:, :: face]
                self.add(skin, ring, np.repeat(way[end][None] * face, sides, 0), np.zeros((sides, 2)), fan, **look)

    def join(self, other, shift=(0, 0, 0)):
        for skin, blocks in other.blocks.items():
            self.blocks.setdefault(skin, []).extend((p + np.asarray(shift, np.float32), *rest) for p, *rest in blocks)

    def count(self):
        return sum(len(b[3]) for blocks in self.blocks.values() for b in blocks)

    def shade(self, ground, fine=False):
        """Bake how much sky each vertex sees. `ground` is the level that hides the sky from below."""
        blocks = [(skin, b) for skin, parts in self.blocks.items() for b in parts]
        solid = [(b[0], b[3]) for skin, b in blocks if skin != "Built_Leaf"]
        points, normals = (np.concatenate([b[k] for _, b in blocks]) for k in (0, 1))
        bake = occlusion.joinery if fine else occlusion.bake
        # Millimetre relief shares sky visibility within a 6 cm cell. Trace the original wall behind it.
        extra = [b for _, tile in self.details for parts in tile.blocks.values() for b in parts]
        if extra:
            xyz = np.concatenate([b[0] for b in extra])
            cells = np.floor(xyz / 0.06).astype(np.int32).view("V12").ravel()
            _, sample, inverse = np.unique(cells, return_index=True, return_inverse=True)
            samples = np.concatenate([b[1] for b in extra])[sample]
            points = np.vstack([points, xyz[sample]])
            normals = np.vstack([normals, samples])
        # A wall has corners only at its openings and under its eaves. Let it take its light from its open face.
        broad = occlusion.Faces([b[0] for _, b in blocks], [b[1] for _, b in blocks], [b[3] for _, b in blocks])
        own = len(points)
        seen = bake(solid, np.vstack([points, broad.points]), np.vstack([normals, broad.normals]), ground)
        seen, open_face = seen[:own], seen[own:]
        broad.lift(seen[: len(broad.corner)], open_face)
        if extra:
            seen, shade = seen[:-len(sample)], seen[-len(sample):][inverse]
            for b, part in zip(extra, np.split(shade, np.cumsum([len(b[0]) for b in extra])[:-1])):
                b[4][:, 6] = part
        for (_, b), part in zip(blocks, np.split(seen, np.cumsum([len(b[0]) for _, b in blocks])[:-1])):
            b[4][:, 6] = part

    def write(self, target, detail=False):
        panels = []
        for index, (normal, tile) in enumerate(self.details):
            name = f"{target.stem}Detail{index}"
            tile.write(target.with_name(name + ".model"), detail=True)
            xyz = np.concatenate([b[0] for parts in tile.blocks.values() for b in parts])
            panels.append(dict(name=name, normal=normal.tolist(), low=xyz.min(0).tolist(), high=xyz.max(0).tolist()))
        skins = sorted(self.blocks)
        merged = []
        for skin in skins:
            parts = self.blocks[skin]
            base = np.cumsum([0] + [len(b[0]) for b in parts[:-1]])
            merged.append([np.concatenate([b[k] for b in parts]) for k in (0, 1, 2)]
                          + [np.concatenate([b[3] + s for b, s in zip(parts, base)]), np.concatenate([b[4] for b in parts])])
        vertices, dressing, indices, parts, base, start = [], [], [], [], 0, 0
        for skin, (p, n, uv, faces, look) in zip(skins, merged):
            table = np.zeros(len(p), [("p", "<f4", 3), ("n", "<i2", 2), ("t", "<f4", 2), ("d", "u1", 8)])
            table["p"], table["n"], table["t"] = p, octahedral(n), np.stack([uv[:, 0], -uv[:, 1]], 1)
            table["d"][:, :3] = np.clip(np.sqrt(look[:, :3] / 2) * 255, 0, 255)
            table["d"][:, 3] = np.clip(look[:, 6] * 255, 0, 255)
            table["d"][:, 4:7] = np.clip(look[:, 3:6] * 255, 0, 255)
            if detail:
                # Grids already have shared vertices.
                unique, inverse = table, np.arange(len(table))
            else:
                unique, inverse = np.unique(table.view("V32"), return_inverse=True)
                unique = unique.view(table.dtype)
            packed = np.zeros(len(unique), [("p", "<f4", 3), ("n", "<i2", 2), ("t", "<f4", 2)])
            for key in "pnt":
                packed[key] = unique[key]
            vertices.append(packed.tobytes())
            dressing.append(unique["d"].tobytes())
            indices.append((inverse.reshape(-1)[faces.reshape(-1)] + base).astype("<u4").tobytes())
            parts.append(dict(name="", skin=skin, tint=[1, 1, 1], origin=[0, 0, 0], start=start, count=faces.size))
            base += len(unique)
            start += faces.size
        head = dict(vertices=base, indices=start, parts=parts, dressed=True)
        if panels:
            head["panels"] = panels
        head = json.dumps(head).encode()
        head += b" " * (-(8 + len(head)) % 16)
        target.write_bytes(b"".join([b"AMDL", struct.pack("<I", len(head)), head, *vertices, *indices, *dressing]))
        return start // 3, base


def octahedral(n):
    n = n / np.maximum(np.abs(n).sum(1, keepdims=True), 1e-9)
    flat = np.where(n[:, 2:3] >= 0, n[:, :2], (1 - np.abs(n[:, 1::-1])) * np.where(n[:, :2] >= 0, 1, -1))
    return np.round(flat * 32767).astype("<i2")
