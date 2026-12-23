"""Paint plants on a map and gather cards of it into meshes. Shared by herbs.py and ferns.py."""

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

import stock

SIDE, FINE = 1024, 3
UP = np.array([0.0, 1.0, 0.0])


class Painting:
    def __init__(self, seed):
        side = SIDE * FINE
        self.image = Image.new("RGBA", (side, side))
        self.height = Image.new("L", (side, side), 128)
        self.rng = np.random.default_rng(seed)

    def shape(self, cell, outline, color, height=150):
        """Outline in the cell's own 0 to 1 coordinates, X right, Y down."""
        unit = SIDE * FINE / 16
        spots = [((cell[0] + x * (cell[2] - cell[0])) * unit, (cell[1] + y * (cell[3] - cell[1])) * unit)
                 for x, y in outline]
        ImageDraw.Draw(self.image).polygon(spots, fill=tuple(int(c) for c in color) + (255,))
        ImageDraw.Draw(self.height).polygon(spots, fill=int(height))

    def line(self, cell, points, color, width, height=190):
        unit = SIDE * FINE / 16
        spots = [((cell[0] + x * (cell[2] - cell[0])) * unit, (cell[1] + y * (cell[3] - cell[1])) * unit)
                 for x, y in points]
        ImageDraw.Draw(self.image).line(spots, fill=tuple(int(c) for c in color) + (255,), width=width, joint="curve")
        ImageDraw.Draw(self.height).line(spots, fill=height, width=width)

    def shade(self, color, spread=12):
        return np.clip(np.array(color) + self.rng.normal(0, spread, 1) + self.rng.normal(0, spread * 0.4, 3), 0, 255)

    def finish(self, name):
        """Shrink the painting, give it grain and relief, and write it as a skin."""
        small = np.asarray(self.image.resize((SIDE, SIDE), Image.LANCZOS), np.float32) / 255
        height = np.asarray(self.height.filter(ImageFilter.GaussianBlur(3)).resize((SIDE, SIDE), Image.LANCZOS), np.float32) / 255
        alpha = small[..., 3]
        color = stock.spread(small[..., :3] ** 2.2, alpha < 0.6)
        grain = ndimage.gaussian_filter(self.rng.normal(0, 1, (SIDE, SIDE)), 1.2) * 1.6
        color *= (1 + 0.22 * grain + 0.25 * ndimage.gaussian_filter(self.rng.normal(0, 1, (SIDE, SIDE)), 14) * 14)[..., None]
        dy, dx = np.gradient(height + grain * 0.01)
        normal = np.dstack([0.5 - dx * 2.2, 0.5 + dy * 2.2])
        stock.write_skin(name, color, normal, np.full((SIDE, SIDE), 0.62), np.full((SIDE, SIDE), 0.95), alpha)


class Bush:
    """Cards gathered into one mesh."""

    def __init__(self):
        self.points, self.faces, self.count = [], [], 0

    def strip(self, spots, widths, across, cell, faces_up=None, cut=1.0):
        """A ribbon along `spots`, root first. The cell's bottom edge is the root. `cut` trims ribbon and picture alike."""
        spots, widths = np.asarray(spots, float), np.asarray(widths, float)
        n = len(spots)
        across = across / np.linalg.norm(across)
        way = np.gradient(spots, axis=0)
        normal = np.cross(np.broadcast_to(across, way.shape), way)
        normal /= np.linalg.norm(normal, axis=1, keepdims=True) + 1e-9
        if faces_up is not None:
            normal[(normal @ faces_up) < 0] *= -1
        left, top, right, bottom = np.array(cell) / 16
        v = bottom + (top - bottom) * np.linspace(0, 1, n)
        rows = []
        for s in (-0.5, 0.5):
            u = (left + right) / 2 + (right - left) * s * cut * np.ones(n)
            rows.append(np.concatenate([spots + across * (widths * s * cut)[:, None], normal, np.stack([u, v], 1)], 1))
        self.points += rows
        i = np.arange(n - 1) + self.count
        self.faces += [np.stack([i, i + n, i + 1], 1), np.stack([i + 1, i + n, i + n + 1], 1)]
        self.count += 2 * n

    def mesh(self, points, faces):
        self.points.append(points)
        self.faces.append(faces + self.count)
        self.count += len(points)

    def done(self):
        return np.concatenate(self.points).astype(np.float32), np.concatenate(self.faces).astype(np.uint32)


def ring(a):
    return np.array([np.cos(a), 0.0, np.sin(a)])


def arch(root, a, long, lean, droop, n):
    """A stem that leaves the ground steeply and bows over under its own weight."""
    t = np.linspace(0, 1, n)[:, None]
    return root + ring(a) * long * (lean * t + droop * 0.6 * t**2) + UP * long * (t * (1 - lean * 0.3) - droop * 0.75 * t**2.4)


def leaf(bush, at, way, up, long, wide, cell, n=2, curl=0.15, cut=1.0):
    way, up = way / np.linalg.norm(way), up / np.linalg.norm(up)
    across = np.cross(way, up)
    t = np.linspace(0, 1, n)[:, None]
    bush.strip(at + way * long * t - up * curl * long * t**2, np.full(n, wide), across, cell, up, cut)
