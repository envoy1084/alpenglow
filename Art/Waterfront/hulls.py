"""Boat hulls lofted from a few curves. The bow points along -Z, the origin is amidships on the waterline."""

import numpy as np
from scipy.interpolate import PchipInterpolator



class Hull:
    """`beam`, `keel` and `sheer` give half width, bottom and top edge at a place from -1 (bow) to 1 (stern)."""

    def __init__(self, length, beam, keel, sheer, full=0.6, flare=0.0):
        self.length, self.beam, self.keel, self.sheer = length, beam, keel, sheer
        self.full, self.flare = full, flare

    def point(self, s, t):
        """t runs from the keel (0) to the sheer (1). Returns the starboard side."""
        s, t = np.broadcast_arrays(np.asarray(s, float), np.asarray(t, float))
        low, high, half = self.keel(s), self.sheer(s), self.beam(s)
        x = half * np.sin(t * np.pi / 2) ** self.full * (1 + self.flare * (t - 1))
        y = low + (high - low) * (1 - np.cos(t * np.pi / 2) ** (2 - self.full))
        # The stem rakes forward above the water.
        rake = np.clip((-s - 0.75) / 0.25, 0, 1) * 0.04 * self.length * (t - 1)
        return np.stack([x, y, s * self.length / 2 - rake], -1)

    def side(self, m, skin, tint, low=0.0, high=1.0, sign=1, out=0.0, rows=None, columns=None, inside=False, scale=None):
        rows, columns = rows or (4 if m.far else 14), columns or (12 if m.far else 56)
        s, t = np.meshgrid(np.linspace(-1, 1, columns), np.linspace(low, high, rows))
        points = self.point(s, t)
        points[..., 0] = np.maximum(points[..., 0] + out, 0.0 if low == 0 else 0.004)
        points[..., 0] *= sign
        m.grid(skin, points, tint, scale=scale, flip=(sign > 0) == inside)

    def shell(self, m, skin, tint, thick=0.02, within=None, **more):
        for sign in (-1, 1):
            self.side(m, skin, tint, sign=sign, **more)
            if within is not None:
                self.side(m, skin, within, sign=sign, out=-thick, inside=True, **more)

    def strakes(self, m, skin, tint, count=8, lap=0.007, within=None):
        """Clinker planking: every strake stands proud of the one below it."""
        edges = np.linspace(0.02, 1, count + 1)
        n = 10 if m.far else 40
        s = np.linspace(-1, 1, n)
        for sign in (-1, 1):
            for i, (a, b) in enumerate(zip(edges, edges[1:])):
                t = np.array([a - 0.015, a - 0.0149, b])[:, None]
                points = self.point(s[None], t)
                points[..., 0] += np.array([0.0, lap * 1.6, 0.002])[:, None]
                points[..., 0] *= sign
                row = m.rng.integers(0, 8)
                u = np.linspace(0, self.length / 2, n) + m.rng.uniform(0, 1)
                v = (row + np.array([0.06, 0.07, 0.94]))[:, None] / 8
                m.grid(skin, points[:2], np.array(tint) * 0.5, np.stack(np.broadcast_arrays(u, v[:2]), 2), flip=sign < 0)
                m.grid(skin, points[1:], np.array(tint) * m.rng.uniform(0.9, 1.1), np.stack(np.broadcast_arrays(u, v[1:]), 2), flip=sign < 0)
            if within is not None:
                self.side(m, skin, within, sign=sign, out=-0.012, inside=True)

    def stem(self, m, skin, tint):
        """Close the raked bow across its full width, including the inside face."""
        edge = self.point(-1, np.linspace(0, 1, 6 if m.far else 25))
        across = np.stack([edge * [d, 1, 1] for d in (-1, 1)])
        m.grid(skin, across, tint, flip=True)
        m.grid(skin, across + [0, 0, .019], tint)
        m.tube(skin, across[:, -1], .023, 9, tint)

    def transom(self, m, skin, tint, thick=0.03):
        t = np.linspace(0, 1, 9)
        half = self.point(1.0, t)
        ring = np.concatenate([half, (half * [-1, 1, 1])[::-1]])
        for z, sign in ((0, 1), (-thick, -1)):
            m.disc(skin, ring + [0, 0, z], [0, 0, sign], tint, ring[:, :2] / 1.2)

    def rim(self, m, skin, tint, wide=0.05, high=0.03, t=1.0, out=0.01, scale=None, span=(-1, 1)):
        """A rail that follows the hull at height t."""
        n = 12 if m.far else 48
        s = np.linspace(*span, n)
        for sign in (-1, 1):
            p = self.point(s, np.full(n, t))
            p[:, 0] += out
            p[:, 0] *= sign
            across = np.array([sign, 0, 0]) * wide / 2
            up = np.array([0, high / 2, 0])
            ring = np.stack([p - across - up, p + across - up, p + across + up, p - across + up, p - across - up])
            for a, b, normal in ((0, 1, [0, -1, 0]), (1, 2, [sign, 0, 0]), (2, 3, [0, 1, 0]), (3, 4, [-sign, 0, 0])):
                strip = ring[[a, b]]
                u = np.linspace(0, self.length, n) / (scale or 2.0)
                uv = np.stack(np.broadcast_arrays(u, np.array([[0.02], [0.10]])), 2)
                quads = np.arange(n - 1)[:, None] + [0, n, 1, 1, n, n + 1]
                m.add(skin, strip.reshape(-1, 3), np.tile(normal, (2 * n, 1)), uv.reshape(-1, 2), quads, tint)

    def deck(self, m, skin, tint, a, b, t=0.97, camber=0.04, scale=None):
        """A cambered deck between two places along the hull."""
        n = 5 if m.far else 14
        s = np.linspace(a, b, n)
        edge = self.point(s, np.full(n, t))
        across = np.linspace(-1, 1, 3 if m.far else 9)[:, None]
        points = np.stack(np.broadcast_arrays(edge[:, 0] * across, edge[:, 1] + camber * (1 - across**2), edge[:, 2]), 2)
        m.grid(skin, points, tint, scale=scale, flip=True, uv=np.stack([points[..., 2] / 2, points[..., 0] / 2 + 0.5], 2) if skin in ("Deck", "Siding", "Varnish") else None)


def curve(*pairs):
    """Smooth interpolation through (place, value) pairs."""


    x, y = np.array(pairs, float).T
    return PchipInterpolator(x, y)


