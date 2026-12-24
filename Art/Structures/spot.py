"""A place in the village with its own axes, where small things are put: X right, Y up, -Z ahead."""

import numpy as np

from surveyed import UP


class Spot:
    def __init__(self, mesh, at, heading, near):
        turn = np.radians(heading)
        self.mesh, self.at, self.near, self.random = mesh, np.asarray(at, float), near, mesh.random
        self.axes = np.array([[np.cos(turn), 0, np.sin(turn)], UP, [-np.sin(turn), 0, np.cos(turn)]])

    def world(self, points):
        return self.at + np.asarray(points, float) @ self.axes

    def box(self, skin, low, high, skip="", **look):
        self.mesh.box(skin, self.at, self.axes, low, high, skip, **look)

    def tube(self, skin, path, radius, sides=8, **look):
        self.mesh.tube(skin, self.world(path), radius, sides if self.near else 4, **look)

    def quads(self, skin, corners, uv=None, **look):
        corners = np.asarray(corners, float).reshape(-1, 4, 3)
        uv = np.tile([[0, 0], [1, 0], [1, 1], [0, 1]], (len(corners), 1, 1)) if uv is None else uv
        self.mesh.quads(skin, self.world(corners), uv, **look)

    def side(self, skin, shape, x, thick, **look):
        """A flat piece standing along the spot: the shape is given in (ahead, up), and it grows to the right from x."""
        self.mesh.prism(skin, shape, self.world([x, 0, 0]), -self.axes[2], UP, thick, **look)

    def loft(self, skin, rings, uv=None, **look):
        """A skin over rings of points, (n, m, 3), each ring running anticlockwise seen from its end."""
        rings = self.world(rings)
        n, m = rings.shape[:2]
        along, around = np.gradient(rings, axis=0), np.gradient(rings, axis=1)
        normals = np.cross(around, along)
        normals /= np.maximum(np.linalg.norm(normals, axis=2, keepdims=True), 1e-9)
        i, j = np.meshgrid(np.arange(n - 1), np.arange(m - 1), indexing="ij")
        a = (i * m + j).ravel()
        faces = np.concatenate([np.stack([a, a + 1, a + m + 1], 1), np.stack([a, a + m + 1, a + m], 1)])
        if uv is None:
            run = np.r_[0, np.cumsum(np.linalg.norm(np.diff(rings, axis=0), axis=2).mean(1))]
            arc = np.r_[0, np.cumsum(np.linalg.norm(np.diff(rings, axis=1), axis=2).mean(0))]
            uv = np.stack(np.meshgrid(run, arc, indexing="ij"), 2)
        self.mesh.add(skin, rings.reshape(-1, 3), normals.reshape(-1, 3), uv.reshape(-1, 2), faces, **look)

    def leaves(self, points, size, colour, tone=(0.5, 1.2)):
        """Small leaves turned every way, about points given in the spot's axes."""
        points = self.world(points)
        n = len(points)
        facing = self.random.normal(0, 0.7, (n, 3)) + UP * 0.5
        facing /= np.linalg.norm(facing, axis=1, keepdims=True)
        a = np.cross(facing, self.random.normal(0, 1, (n, 3)))
        a /= np.linalg.norm(a, axis=1, keepdims=True)
        b = np.cross(facing, a)
        r = self.random.uniform(0.6, 1.3, (n, 1)) * size
        corners = np.stack([points - a * r, points - b * r * 0.7, points + a * r, points + b * r * 0.7], 1)
        tint = self.random.uniform(*tone, (n, 1)) * np.asarray(colour)
        self.mesh.quads("Built_Leaf", corners, np.tile([[0, 0], [1, 0], [1, 1], [0, 1]], (n, 1, 1)), tint=tint)
