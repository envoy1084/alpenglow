"""A tree as a game mesh, and how much sun and sky reaches each leaf of it.

Vertex, 28 bytes: position, octahedral normal, UV as half floats, then openness, layer, sway and hue as bytes, then
how the view out of the crown changes with direction (x, y, z) and its mean, as bytes.
"""

import json
import struct
from pathlib import Path

import numpy as np
from scipy import ndimage

OUT = Path(__file__).resolve().parents[2] / "Assets/Forest"
SPRUCE, BEECH, MAPLE, HAZEL, ASH = range(5)
# Each spray has a single twig of it, painted for close by, this many layers on.
CLOSE = 5
SPRUCE_BARK, BEECH_BARK, MAPLE_BARK = range(10, 13)
# Metres one map of a single twig spans, and the part of its width that holds leaves.
TWIG = {SPRUCE: (0.42, 0.06, 0.94), BEECH: (0.30, 0.18, 0.86), MAPLE: (0.40, 0.18, 0.86), HAZEL: (0.33, 0.20, 0.84),
        ASH: (0.46, 0.02, 1.0)}
UP = np.array([0.0, 1.0, 0.0])
# Crowns are cut into this many slices and wedges, the same at every level, so that parts out of view can be left out.
SLICES, WEDGES = 4, 6
RECORD = [("p", "<f4", 3), ("n", "<i2", 2), ("t", "<f2", 2), ("g", "u1", 4), ("s", "u1", 4)]


def unit(v):
    return v / max(1e-9, np.linalg.norm(v))


def ways_out(count=40):
    """Directions spread evenly over the sphere."""
    k = np.arange(count) + 0.5
    y, a = 1 - 2 * k / count, k * np.pi * (1 + 5**0.5)
    r = np.sqrt(1 - y * y)
    return np.stack([r * np.cos(a), y, r * np.sin(a)], 1)


class Crown:
    """Leaf area on a grid, to look out through and to find which way each clump faces."""

    def __init__(self, middles, areas, cell):
        self.cell = cell
        self.low = middles.min(0) - 4 * cell
        shape = np.ceil((middles.max(0) - self.low) / cell).astype(int) + 5
        self.leaf = np.zeros(shape, np.float32)
        np.add.at(self.leaf, tuple(((middles - self.low) / cell).astype(int).T), areas)
        self.leaf = ndimage.gaussian_filter(self.leaf / cell**3, 0.6)

    def sample(self, grid, spots):
        return ndimage.map_coordinates(grid, ((spots - self.low) / self.cell - 0.5).T, order=1, mode="constant")

    def view(self, spots):
        """Share of light that gets in, fitted as mean + slope . direction."""
        ways = ways_out()
        seen = np.zeros((len(spots), len(ways)), np.float32)
        reach = np.linalg.norm(np.array(self.leaf.shape) * self.cell)
        for i, way in enumerate(ways):
            deep, at, step = np.zeros(len(spots), np.float32), 0.9 * self.cell, self.cell
            while at < reach:
                deep += self.sample(self.leaf, spots + way * at) * step
                at += step
                step *= 1.12
            seen[:, i] = np.exp(-0.62 * deep)
        return seen.mean(1), seen @ ways * 3 / len(ways)

    def facing(self, spots, width):
        """Away from the middle of the clump a leaf belongs to."""
        soft = ndimage.gaussian_filter(self.leaf, width / self.cell)
        slope = np.stack([self.sample(-np.gradient(soft, axis=k), spots) for k in range(3)], 1)
        return slope / (np.linalg.norm(slope, axis=1, keepdims=True) + 1e-6)


class Mesh:
    def __init__(self):
        self.place, self.normal, self.uv, self.tag, self.faces = [], [], [], [], []
        self.middles, self.areas = [], []
        self.count = 0

    def add(self, place, normal, uv, tag, faces):
        self.place.append(np.asarray(place, np.float32))
        self.normal.append(np.asarray(normal, np.float32))
        self.uv.append(np.asarray(uv, np.float32))
        self.tag.append(np.asarray(tag, np.float32))
        self.faces.append(np.asarray(faces, np.uint32) + self.count)
        self.count += len(place)

    def tube(self, spots, radii, sides, layer, sway=0.0, turns=1):
        spots = np.asarray(spots, float)
        n = len(spots)
        ways = np.gradient(spots, axis=0)
        ways /= np.linalg.norm(ways, axis=1, keepdims=True) + 1e-9
        side = np.cross(ways, [0.31, 0.1, 0.94])
        side /= np.linalg.norm(side, axis=1, keepdims=True) + 1e-9
        other = np.cross(ways, side)
        a = np.linspace(0, 2 * np.pi, sides + 1)
        ring = side[:, None] * np.cos(a)[None, :, None] + other[:, None] * np.sin(a)[None, :, None]
        place = spots[:, None] + ring * np.asarray(radii)[:, None, None]
        run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(spots, axis=0), axis=1))])
        uv = np.stack(np.broadcast_arrays(np.linspace(0, turns, sides + 1)[None], run[:, None] / 1.6), -1)
        tag = np.zeros((n, sides + 1, 4))
        tag[..., 1] = layer
        tag[..., 2] = np.linspace(sway * 0.3, sway, n)[:, None]
        i, j = np.meshgrid(np.arange(n - 1), np.arange(sides), indexing="ij")
        q = (i * (sides + 1) + j).ravel()
        faces = np.stack([q, q + 1, q + sides + 1, q + 1, q + sides + 2, q + sides + 1], 1)
        self.add(place.reshape(-1, 3), ring.reshape(-1, 3), uv.reshape(-1, 2), tag.reshape(-1, 4), faces.reshape(-1, 3))

    def spray(self, root, way, flat, length, width, layer, droop, hue, rows=1):
        """A bent card: root at the bottom middle, `flat` the direction its upper side looks."""
        way = unit(way)
        across = unit(np.cross(way, flat))
        flat = unit(np.cross(across, way))
        place, uv, normal = [], [], []
        for i in range(rows + 1):
            t = i / rows
            middle = root + way * length * t - UP * droop * length * t * t
            face = unit(flat + way * droop * t * 1.4)
            for s in (-0.5, 0.5):
                place.append(middle + across * s * width)
                normal.append(face)
                uv.append([s + 0.5, 1 - t])
        faces = []
        for i in range(rows):
            q = i * 2
            faces += [[q, q + 1, q + 2], [q + 1, q + 3, q + 2]]
        self.middles.append(root + way * length * 0.5)
        self.areas.append(length * width * 0.5)
        self.add(place, normal, uv, np.tile([0, layer, 1.0, hue], (len(place), 1)), faces)

    def twig(self, root, way, flat, scale, layer, droop, fold, hue):
        """A single twig as two wings that fold along the stem and sink towards the tip."""
        span, left, right = TWIG[layer]
        span *= scale
        way = unit(way)
        across = unit(np.cross(way, flat))
        flat = unit(np.cross(across, way))
        t = np.array([0.0, 0.5, 1.0])
        stem = root + np.outer(t, way) * span + np.outer(t * t, flat * -0.35 - UP * 0.65) * droop * span
        face = flat + np.outer(t * droop, way) * 1.4
        place, normal, uv = [], [], []
        for u in (left, 0.5, right):
            s = u - 0.5
            place.append(stem + (across * s - flat * abs(s) * fold) * span)
            normal.append(face + across * np.sign(s) * fold)
            uv.append(np.stack([np.full(3, u), 1 - t], 1))
        faces = [[c * 3 + r + a, c * 3 + r + b, c * 3 + r + d]
                 for c in range(2) for r in range(2) for a, b, d in ((0, 3, 1), (3, 4, 1))]
        normal = np.concatenate(normal)
        self.middles.append(stem[1])
        self.areas.append(span * span * (right - left) * 0.3)
        self.add(np.concatenate(place), normal / np.linalg.norm(normal, axis=1, keepdims=True), np.concatenate(uv),
                 np.tile([0, layer + CLOSE, 1.0, hue], (9, 1)), faces)

    def parts(self, height):
        """Which part each piece belongs to: 0 for long wood, then slice by slice, wedge by wedge."""
        found = []
        for place, faces in zip(self.place, self.faces):
            middle = place.mean(0)
            level = int(np.clip(middle[1] / height * SLICES, 0, SLICES - 1))
            wedge = int((np.arctan2(middle[2], middle[0]) / (2 * np.pi) % 1) * WEDGES) % WEDGES
            long = np.ptp(place, axis=0).max() > 3.0
            found.append(np.full(len(faces), 0 if long else 1 + level * WEDGES + wedge))
        return np.concatenate(found)

    def finish(self, name, height, clump, bright=None, own=0.55):
        """`clump` is the radius of the leaf clumps in metres. `bright` holds a level to how open
        another is, `own` is how much a leaf keeps of its own tilt."""
        place, normal = np.concatenate(self.place), np.concatenate(self.normal)
        uv, tag = np.concatenate(self.uv), np.concatenate(self.tag)
        leaves = tag[:, 1] < SPRUCE_BARK
        crown = Crown(np.array(self.middles), np.array(self.areas), max(0.12, clump * 0.30))
        mean, slope = crown.view(place)
        share = float(mean[leaves].mean())
        if bright:
            mean, slope, share = mean * bright / share, slope * bright / share, bright
        # A leaf answers the light by its own tilt and by that of the clump it lies on.
        normal[leaves] = normal[leaves] * own + crown.facing(place[leaves], clump * 0.6) * (1.3 - own)
        normal /= np.linalg.norm(normal, axis=1, keepdims=True) + 1e-9
        n = normal / np.maximum(np.abs(normal).sum(1, keepdims=True), 1e-9)
        flat = np.where(n[:, 2:3] >= 0, n[:, :2], (1 - np.abs(n[:, 1::-1])) * np.where(n[:, :2] >= 0, 1, -1))
        byte = lambda v: np.round(np.clip(v, 0, 1) * 255)
        table = np.zeros(len(place), RECORD)
        table["p"], table["n"], table["t"] = place, np.round(flat * 32767), uv
        table["g"] = np.stack([byte(mean + slope[:, 1] * 0.6), tag[:, 1], byte(tag[:, 2]), byte(tag[:, 3])], 1)
        table["s"] = np.concatenate([byte(slope * 0.25 + 0.5), byte(mean)[:, None]], 1)
        faces, part = np.concatenate(self.faces).astype("<u4"), self.parts(height)
        faces = faces[np.argsort(part, kind="stable")]
        counts = np.bincount(part, minlength=1 + SLICES * WEDGES)
        parts, start = [], 0
        for count in counts:
            spots = place[np.unique(faces[start : start + count])] if count else np.zeros((1, 3))
            middle = (spots.min(0) + spots.max(0)) / 2
            reach = np.linalg.norm(spots - middle, axis=1).max()
            parts.append(dict(first=int(start) * 3, count=int(count) * 3, middle=middle.round(3).tolist(), reach=round(float(reach), 3)))
            start += count
        head = json.dumps(dict(vertices=len(table), indices=faces.size, height=height, parts=parts,
                               radius=float(np.hypot(place[:, 0], place[:, 2]).max()))).encode()
        head += b" " * (-(8 + len(head)) % 16)
        with (OUT / name).open("wb") as sink:
            sink.write(b"ATRE" + struct.pack("<I", len(head)) + head + table.tobytes() + faces.tobytes())
        print(name, len(faces), "triangles, open", round(share, 2), flush=True)
        return share
