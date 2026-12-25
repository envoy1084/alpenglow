"""Hydrangeas, rows of vegetables and flower borders."""

import numpy as np

from clipped import leafy, tip
from foliage import BLOOM, FLOWER, HAZEL_BARK, HYDRANGEA, KITCHEN, UP, Mesh, unit

LETTUCE, CABBAGE, BEANS, LEEKS = (0, 0), (1, 0), (0, 1), (1, 1)
# Metres of a bed along the row and across the rows.
LONG, DEEP = 2.4, 1.2


def picture(mesh, root, way, face, size, layer, cell, hue, fold=0.2, droop=0.05):
    """One of the four pictures of a map as two wings. It stays folded at every level, so a group holds one kind of card."""
    mesh.folded(np.asarray(root, float), np.asarray(way, float), np.asarray(face, float), size, 0.02, 0.98, droop, fold, layer, hue, 0.4)
    mesh.uv[-1] = (mesh.uv[-1] * 0.95 + 0.025 + cell) * 0.5


def hydrangea(seed, level, high, wide, colour):
    """A low dome of large leaves with a head of flowers at the end of most shoots. `colour` picks pink, white or blue."""
    mesh, rng, shape = Mesh(level == 0), np.random.default_rng(seed * 10 + level), np.random.default_rng(seed)
    shoots = []
    for i in range(34):
        a, t = i * 2.4 + shape.normal(0, 0.2), np.sqrt((i + 0.5) / 34)
        reach = wide * t * shape.uniform(0.86, 1.08)
        top = high * (1 - 0.62 * t**2.4) * shape.uniform(0.86, 1.0) - 0.10
        shoots.append(np.array([np.cos(a) * reach, max(0.22, top), np.sin(a) * reach]))
    for i, end in enumerate(shoots):
        if level < 3 or i % 3 == 0:
            foot = end * [0.12, 0, 0.12] - UP * 0.12
            mesh.tube([foot, foot * 0.4 + end * [0.55, 0.66, 0.55], end * 0.94], [0.011, 0.008, 0.005], [5, 4, 3, 3][level], HAZEL_BARK, 0.6)
    for k in range(6):
        mesh.group += 1
        for end in shoots[k::6]:
            hue = shape.uniform(0.2, 0.8)
            out = unit(end * [1, 0.25, 1] + UP * 0.35)
            for _ in range([11, 6, 4, 2][level]):
                spot = end * rng.uniform(0.66, 1.0) + rng.normal(0, 0.075, 3)
                leafy(mesh, rng, np.maximum(spot, [-9, 0.12, -9]), out, HYDRANGEA, [0.72, 0.62, 0.60, 0.66][level], level, hue, 0.6)
    cell = (colour % 2, colour // 2)
    for k in range(3):
        mesh.group += 1
        for i, end in enumerate(shoots[k::3]):
            if (i * 7 + k) % 5 == 0:
                continue
            size = shape.uniform(0.17, 0.25)
            out = unit(end * [1.0, 0.45, 1.0] + UP * 0.5)
            side = unit(np.cross(out, UP))
            up = np.cross(side, out)
            middle = end + out * 0.07
            # The fold bends the wings back, so that the card stands out like a dome.
            picture(mesh, middle - up * size / 2, up, out, size, BLOOM, cell, shape.uniform(0.3, 0.7), fold=0.55)
            if level < 2:
                over = unit(out + UP * 1.6)
                away = unit(np.cross(over, side))
                picture(mesh, middle - away * size / 2 + UP * size * 0.10, away, over, size * 0.92, BLOOM, cell, shape.uniform(0.3, 0.7), fold=0.5)
    return mesh, tip(mesh), 0.5


def bed(seed, level, crop):
    """Rows along X on 2.4 by 1.2 m of dug soil. The soil and its boards belong to the village's own model."""
    mesh, rng = Mesh(level == 0), np.random.default_rng(seed)
    rows = {"salad": [LETTUCE, LEEKS, LETTUCE], "beans": [LETTUCE, BEANS, BEANS], "cabbage": [CABBAGE, CABBAGE], "mixed": [LEEKS, CABBAGE, LETTUCE]}[crop]
    for z, kind in zip(np.linspace(-DEEP / 2, DEEP / 2, 2 * len(rows) + 1)[1::2], rows):
        mesh.group += 1
        if kind == BEANS:
            for x in np.arange(-LONG / 2 + 0.2, LONG / 2, 0.4):
                lean = -np.sign(z) * 0.16 if z else 0.1
                mesh.tube([[x, -0.2, z], [x, 1.0, z + lean * 0.5], [x + 0.02, 2.05, z + lean]], [0.013, 0.012, 0.010], 4 if level < 2 else 3, HAZEL_BARK)
                for i in range([15, 13, 10, 7][level]):
                    y, a = (i + rng.random()) / [15, 13, 10, 7][level] * 1.62, rng.uniform(0, 2 * np.pi)
                    face = np.array([np.cos(a), 0.25, np.sin(a)])
                    root = np.array([x, y, z + lean * y / 2]) + face * 0.05
                    picture(mesh, root, UP + rng.normal(0, 0.45, 3), face, rng.uniform(0.34, 0.48) * [1, 1.05, 1.15, 1.35][level], KITCHEN, kind, rng.random(), 0.25)
        elif kind == LETTUCE:
            for x in np.arange(-LONG / 2 + 0.16, LONG / 2, 0.29):
                size = rng.uniform(0.24, 0.33)
                a = rng.uniform(0, 2 * np.pi)
                way = np.array([np.cos(a), 0.08, np.sin(a)])
                spot = np.array([x, 0.09, z]) + rng.normal(0, 0.02, 3) * [1, 0, 1]
                picture(mesh, spot - way * size / 2, way, UP, size, KITCHEN, kind, rng.random(), -0.35)
                for k in range([5, 3, 2, 1][level]):
                    b = a + k * 2 * np.pi / [5, 3, 2, 1][level]
                    out = np.array([np.cos(b), 0, np.sin(b)])
                    picture(mesh, spot + out * 0.02 - UP * 0.05, out * 0.7 + UP * 0.8, UP - out * 0.6, size * 0.62, KITCHEN, CABBAGE, rng.random(), 0.4)
        elif kind == CABBAGE:
            for x in np.arange(-LONG / 2 + 0.24, LONG / 2, 0.46):
                spin = rng.uniform(0, 6.3)
                count = [11, 8, 6, 5][level]
                for k in range(count):
                    b, rise = spin + k * 2.4, 0.35 + 1.1 * k / count
                    out = np.array([np.cos(b), 0, np.sin(b)])
                    picture(mesh, np.array([x, 0.06, z]) + out * 0.03, out + UP * rise, UP - out * 0.7, rng.uniform(0.27, 0.38) * [1, 1.05, 1.15, 1.2][level], KITCHEN, kind,
                            rng.uniform(0, 0.7), 0.35, 0.35)
                picture(mesh, np.array([x - 0.12, 0.20, z]), (1, 0.1, 0), UP, 0.24, KITCHEN, LETTUCE, 0.3, -0.5)
        else:
            for x in np.arange(-LONG / 2 + 0.10, LONG / 2, 0.17):
                for k in range([3, 2, 2, 1][level]):
                    b = rng.uniform(0, 6.3)
                    picture(mesh, (x, -0.02, z), UP + rng.normal(0, 0.12, 3), (np.cos(b), 0, np.sin(b)), rng.uniform(0.34, 0.50) * [1, 1, 1.05, 1.2][level], KITCHEN, kind, rng.random(), 0.3)
    return mesh, tip(mesh), 0.5


def border(seed, level, cells):
    """1.8 m of perennials along a wall or a fence, the tall ones behind."""
    mesh, rng = Mesh(level == 0), np.random.default_rng(seed)
    for k in range(6):
        mesh.group += 1
        middle = (k + 0.5) / 6 * 1.8 - 0.9
        kind = cells[k % len(cells)]
        for _ in range([15, 12, 9, 6][level]):
            x, z = middle + rng.normal(0, 0.15), rng.uniform(-0.26, 0.26)
            b = rng.uniform(0, 6.3)
            size = rng.uniform(0.46, 0.66) + 0.16 * (z < 0)
            picture(mesh, (x, -0.05, z), UP + rng.normal(0, 0.16, 3) + [0, 0, z * 0.5], (np.cos(b), 0.2, np.sin(b)), size * [1, 1.02, 1.08, 1.2][level], FLOWER,
                    (kind % 2, kind // 2), rng.random(), 0.3)
    return mesh, tip(mesh), 0.5

