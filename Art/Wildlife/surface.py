"""Geometry of an animal: a smooth skin grown around bones, lofts, tubes, eyes and thin cards.

Axes are the game's: X right, Y up, -Z forward. Side views are given as (forward, up) pairs, so (f, u) is (0, u, -f).
"""

import numpy as np
from scipy.ndimage import map_coordinates
from skimage.measure import marching_cubes


def unit(v):
    v = np.asarray(v, float)
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def side(f, u, x=0.0):
    return np.array([x, u, -f], float)


class Blob:
    """A rounded cone from `a` to `b`, `wide` times as wide as it is tall."""

    def __init__(self, a, b, ra, rb, bone, wide=1.0, spine=False):
        self.a, self.b, self.ra, self.rb, self.bone = np.asarray(a, float), np.asarray(b, float), ra, rb, bone
        self.wide, self.spine = wide, spine

    def distance(self, p):
        q = p - self.a
        q = np.stack([q[..., 0] / self.wide, q[..., 1], q[..., 2]], -1)
        d = self.b - self.a
        t = np.clip((q @ d) / max(d @ d, 1e-12), 0, 1)
        return np.linalg.norm(q - t[..., None] * d, axis=-1) - (self.ra + (self.rb - self.ra) * t)


class Mesh:
    """Vertices with bones, weights and what the painter needs: region, two surface coordinates and thinness."""

    FIELDS = dict(place=3, normal=3, bones=4, weights=4, region=1, coord=2, thin=1, open=1, cell=2)

    def __init__(self):
        self.data = {k: [] for k in self.FIELDS}
        self.faces, self.count = [], 0

    def add(self, place, normal, faces, bone=0, region=0, coord=None, thin=0.0, cell=None, bones=None, weights=None):
        n = len(place)
        fill = dict(place=place, normal=unit(normal), region=np.full((n, 1), region), thin=np.full((n, 1), thin),
                    coord=np.zeros((n, 2)) if coord is None else coord, open=np.ones((n, 1)),
                    cell=np.full((n, 2), -1.0) if cell is None else cell)
        if bones is None:
            bones, weights = np.tile([bone, 0, 0, 0], (n, 1)), np.tile([1.0, 0, 0, 0], (n, 1))
        fill |= dict(bones=bones, weights=weights)
        for k, width in self.FIELDS.items():
            self.data[k].append(np.asarray(fill[k], np.float32).reshape(n, width))
        self.faces.append(np.asarray(faces, np.int64) + self.count)
        self.count += n

    def grid(self, points, bone=0, region=0, coord=None, thin=0.0, cell=None, closed=False, bones=None, weights=None,
             normal=None):
        """A sheet of rows by columns. `closed` joins the last column to the first by position."""
        r, c = points.shape[:2]
        i, j = np.meshgrid(np.arange(r - 1), np.arange(c - 1), indexing="ij")
        q = (i * c + j).ravel()
        faces = np.concatenate([np.stack([q, q + 1, q + c], 1), np.stack([q + 1, q + c + 1, q + c], 1)])
        if normal is None:
            down = np.gradient(points, axis=0)
            across = np.gradient(points, axis=1)
            if closed:
                across[:, 0] = across[:, -1] = points[:, 1] - points[:, -2]
            normal = np.cross(across, down)
            # Rings closed to a point have no width. Borrow the next ring's direction.
            flat = np.linalg.norm(normal, axis=-1) < 1e-14
            normal[0][flat[0]] = normal[1][flat[0]]
            normal[-1][flat[-1]] = normal[-2][flat[-1]]
        flat = lambda a: None if a is None else np.asarray(a).reshape(r * c, -1)
        self.add(points.reshape(-1, 3), np.asarray(normal).reshape(-1, 3), faces, bone, region, flat(coord), thin,
                 flat(cell), flat(bones), flat(weights))

    def tube(self, spots, radii, bone=0, region=0, sides=8, bones=None, flat=1.0):
        """`bones` gives one bone per spot. `flat` squeezes it sideways."""
        spots = np.asarray(spots, float)
        way = unit(np.gradient(spots, axis=0))
        right = unit(np.cross(way, [0.02, 0.1, 1.0]) if abs(way[0, 2]) < 0.9 else np.cross(way, [0.0, 1.0, 0.0]))
        up = np.cross(right, way)
        a = np.linspace(0, 2 * np.pi, sides + 1)
        ring = right[:, None] * np.cos(a)[None, :, None] * flat + up[:, None] * np.sin(a)[None, :, None]
        points = spots[:, None] + ring * np.asarray(radii, float)[:, None, None]
        run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(spots, axis=0), axis=1))])
        coord = np.stack(np.broadcast_arrays(run[:, None], a[None]), -1)
        given = weights = None
        if bones is not None:
            given = np.zeros((len(spots), sides + 1, 4))
            given[..., 0] = np.asarray(bones)[:, None]
            weights = np.zeros_like(given)
            weights[..., 0] = 1
        self.grid(points, bone, region, coord, closed=True, bones=given, weights=weights, normal=ring)

    def ball(self, centre, radius, bone, region, look, rings=8):
        """An eye. `look` is where the pupil points. The first coordinate is the angle from it."""
        look = unit(look)
        right = unit(np.cross(look, [0, 1, 0]))
        up = np.cross(right, look)
        a, b = np.linspace(0, np.pi * 0.62, rings), np.linspace(0, 2 * np.pi, 2 * rings + 1)
        n = (np.cos(a)[:, None, None] * look + np.sin(a)[:, None, None]
             * (np.cos(b)[None, :, None] * right + np.sin(b)[None, :, None] * up))
        coord = np.stack(np.broadcast_arrays(a[:, None], b[None]), -1)
        self.grid(centre + n * radius, bone, region, coord, normal=n)

    def merged(self):
        table = {k: np.concatenate(v) for k, v in self.data.items()}
        return table, np.concatenate(self.faces)


class Skin:
    """The smooth union of blobs, sampled on a grid."""

    def __init__(self, blobs, cell, soft):
        self.blobs, self.cell, self.soft = blobs, cell, soft
        reach = lambda b, s: np.array([max(b.ra, b.rb) * max(1, b.wide)] * 3) * s
        low = np.min([np.minimum(b.a, b.b) + reach(b, -1) for b in blobs], 0) - 4 * cell - soft
        high = np.max([np.maximum(b.a, b.b) + reach(b, 1) for b in blobs], 0) + 4 * cell + soft
        self.low = low
        axes = [np.arange(l, h, cell, dtype=np.float32) for l, h in zip(low, high)]
        p = np.stack(np.meshgrid(*axes, indexing="ij"), -1)
        total = np.zeros(p.shape[:3], np.float32)
        for b in blobs:
            total += np.exp(np.clip(-b.distance(p) / soft, -60, 60)).astype(np.float32)
        self.field = -soft * np.log(np.maximum(total, 1e-30))

    def distance(self, p):
        at = (np.asarray(p, float) - self.low) / self.cell
        return map_coordinates(self.field, at.reshape(-1, 3).T, order=1, mode="nearest").reshape(at.shape[:-1])

    def normal(self, p):
        e = self.cell * 1.2
        p = np.asarray(p, float)
        return unit(np.stack([self.distance(p + e * a) - self.distance(p - e * a) for a in np.eye(3)], -1))

    def settle(self, p, lift=0.0):
        """Move points onto the skin, or `lift` above it."""
        for _ in range(4):
            p = p - self.normal(p) * (self.distance(p) - lift)[..., None]
        return p

    def openness(self, p, n, size):
        hidden = sum((h - np.clip(self.distance(p + n * h), 0, h)) / h for h in (size * 0.3, size, size * 2.2)) / 3
        return np.clip(1 - hidden * 0.9, 0.12, 1)

    def spine(self, p):
        """Metres along the spine blobs from the first one, and the angle round them: 0 on the back, pi below."""
        shares, runs, middles, ways, base = [], [], [], [], 0.0
        for b in [b for b in self.blobs if b.spine]:
            d = b.b - b.a
            size = np.linalg.norm(d)
            t = np.clip(((p - b.a) @ d) / (size * size), 0, 1)
            shares.append(np.clip(-b.distance(p) / (self.soft * 1.6), -50, 50))
            runs.append(base + t * size)
            middles.append(b.a + t[..., None] * d)
            ways.append(np.broadcast_to(d / size, p.shape))
            base += size
        shares = np.exp(np.array(shares) - np.max(shares, 0))
        shares /= shares.sum(0)
        middle, way = np.einsum("ij,ijk->jk", shares, middles), unit(np.einsum("ij,ijk->jk", shares, ways))
        up = np.stack([np.zeros(len(p)), -way[:, 2], way[:, 1]], 1)
        off = p - middle
        return np.stack([(shares * runs).sum(0), np.arctan2(off[:, 0], (off * up).sum(1))], 1)

    def into(self, mesh, region=0, blend=1.6):
        points, faces, _, _ = marching_cubes(self.field, 0.0, spacing=(self.cell,) * 3)
        points += self.low
        # Slide vertices along the skin so thin slivers from the grid even out.
        for _ in range(3):
            total, near = np.zeros_like(points), np.zeros(len(points))
            for a, b in ((0, 1), (1, 2), (2, 0)):
                np.add.at(total, faces[:, a], points[faces[:, b]])
                np.add.at(near, faces[:, a], 1)
            points = self.settle(points * 0.5 + 0.5 * total / near[:, None])
        faces = faces[:, ::-1]
        normal = self.normal(points)
        names = sorted({b.bone for b in self.blobs})
        share = np.zeros((len(points), len(names)))
        nearness = np.array([-b.distance(points) for b in self.blobs]) / (self.soft * blend)
        nearness = np.exp(np.clip(nearness - nearness.max(0), -50, 0))
        for b, row in zip(self.blobs, nearness):
            share[:, names.index(b.bone)] += row
        order = np.argsort(-share, axis=1)[:, :4]
        weights = np.take_along_axis(share, order, 1)
        weights /= weights.sum(1, keepdims=True)
        bones = np.array(names)[order]
        pad = 4 - bones.shape[1]
        if pad > 0:
            bones, weights = np.pad(bones, ((0, 0), (0, pad))), np.pad(weights, ((0, 0), (0, pad)))
        mesh.add(points, normal, faces, region=region, coord=self.spine(points), bones=bones, weights=weights)
        mesh.data["open"][-1] = self.openness(points, normal, self.soft * 3).astype(np.float32)[:, None]
