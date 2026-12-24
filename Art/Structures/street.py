"""Streets: asphalt with its kerbs, the lakeside guard rail, lamps, benches, bins, signs and flagpoles."""

import numpy as np

from mesh import swatch, unit
from surveyed import UP

ZINC, IRON = (0.58, 0.6, 0.6), (0.035, 0.04, 0.042)


def ribbon(mesh, line, half, ground, skin, tint, lift=0.05):
    """A paved strip that follows the ground. `line` holds (x, z) at close steps, from the mesh's own middle."""
    way = unit(np.gradient(line, axis=0))
    side = np.stack([-way[:, 1], way[:, 0]], 1)
    wide = max(5, round(half * 2 / 1.2))
    across = np.linspace(-half, half, wide)
    at = line[:, None] + side[:, None] * across[None, :, None]
    y = ground(at[..., 0], at[..., 1])
    # Level across, as roads are built, and never under the ground.
    y = np.maximum(y, 0.6 * y.mean(1, keepdims=True) + 0.4 * y) + lift
    y[:, [0, -1]] -= 0.04
    points = np.stack([at[..., 0], y, at[..., 1]], 2)
    run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])
    uv = np.stack(np.broadcast_arrays(across[None] / 3.0, run[:, None] / 3.0), 2)
    normals = np.cross(np.gradient(points, axis=0), np.gradient(points, axis=1))
    normals = unit(np.where(normals[..., 1:2] < 0, -normals, normals))
    i, j = np.meshgrid(np.arange(len(line) - 1), np.arange(wide - 1), indexing="ij")
    a = (i * wide + j).ravel()
    faces = np.concatenate([np.stack([a, a + wide, a + wide + 1], 1), np.stack([a, a + wide + 1, a + 1], 1)])
    # A survey line runs to the boarding place. Its full road width would fold down the vertical quay face.
    faces = faces[y.ravel()[faces].min(axis=1) > 0.8]
    if not len(faces):
        return
    up = np.cross(points.reshape(-1, 3)[faces[0, 1]] - points.reshape(-1, 3)[faces[0, 0]], points.reshape(-1, 3)[faces[0, 2]] - points.reshape(-1, 3)[faces[0, 0]])[1]
    mesh.add(skin, points.reshape(-1, 3), normals.reshape(-1, 3), uv.reshape(-1, 2), faces if up > 0 else faces[:, ::-1], tint=tint, grime=0.3)


def rail(mesh, p, q, near):
    """One bay of galvanised tube rail between two foot points."""
    way = unit(q - p)
    axes = np.stack([way, unit(np.cross(np.cross(way, UP), way)), unit(np.cross(way, UP))])
    mesh.tube("Built_Metal", [p - UP * 0.2, p + UP * 1.02], 0.024, 8 if near else 4, tint=ZINC)
    for y in (0.35, 0.68, 1.0):
        mesh.box("Built_Metal", p + UP * y, axes, (0, -0.02, -0.02), (np.linalg.norm(q - p), 0.02, 0.02), tint=ZINC)


def lamp(spot):
    """A slim dark street lamp with a flat head over the road, 4.5 m high."""
    spot.tube("Built_Metal", [[0, -0.2, 0], [0, 1.0, 0], [0, 1.02, 0], [0, 4.4, 0]], [0.07, 0.065, 0.045, 0.035], 10, tint=IRON)
    spot.box("Built_Metal", (-0.05, 4.36, -0.75), (0.05, 4.42, 0.05), tint=IRON)
    spot.box("Built_Metal", (-0.14, 4.33, -0.95), (0.14, 4.43, -0.35), tint=IRON)
    spot.box("Built_Paint", (-0.11, 4.315, -0.92), (0.11, 4.33, -0.4), tint=(1.1, 1.05, 0.95))


def bench(spot):
    """A slatted park bench looking ahead."""
    slat = (1.05, 0.62, 0.36)
    for x in (-0.7, 0.62):
        spot.box("Built_Metal", (x, 0, -0.2), (x + 0.06, 0.42, 0.2), tint=IRON)
        spot.box("Built_Metal", (x, 0.4, 0.17), (x + 0.06, 0.86, 0.23), tint=IRON)
    for z in (-0.22, -0.1, 0.02, 0.14):
        spot.box("Built_NewBoard", (-0.9, 0.42, z), (0.9, 0.455, z + 0.095), tint=slat)
    for y in (0.56, 0.7, 0.84):
        spot.box("Built_NewBoard", (-0.9, y, 0.13), (0.9, y + 0.09, 0.165), tint=slat)


def bin(spot):
    """The green dog-waste box on its post, and the round litter bin."""
    spot.tube("Built_Metal", [[0, -0.1, 0], [0, 1.25, 0]], 0.025, 6, tint=ZINC)
    spot.box("Built_Paint", (-0.17, 0.55, -0.27), (0.17, 1.1, -0.03), tint=(0.03, 0.16, 0.07))
    spot.box("Built_Paint", (-0.19, 1.1, -0.29), (0.19, 1.14, -0.01), tint=(0.02, 0.1, 0.05))
    spot.tube("Built_Metal", [[0.7, 0, 0], [0.7, 0.82, 0]], 0.21, 16, tint=(0.4, 0.42, 0.42))
    spot.tube("Built_Metal", [[0.7, 0.82, 0], [0.7, 0.86, 0]], 0.225, 16, tint=IRON)


def signpost(spot):
    """Yellow hiking signs, as every path in the country has them."""
    spot.tube("Built_Metal", [[0, -0.2, 0], [0, 2.7, 0]], 0.03, 8, tint=ZINC)
    for y, s in ((2.45, 1), (2.27, 1), (2.05, -1)):
        tip = np.array([[0.02, y], [0.02, y + 0.14], [0.52, y + 0.14], [0.6, y + 0.07], [0.52, y]]) * [s, 1]
        for z, order in ((-0.034, 1), (0.034, -1)):
            face = [[*k, z] for k in tip]
            spot.quads("Built_Paint", [[face[0], face[1], face[2], face[4]][::order * s], [face[4], face[2], face[3], face[3]][::order * s]], tint=swatch("F2B600"))


def flagpole(spot, high=8.0):
    """A white pole with the national flag hanging in a light wind."""
    spot.tube("Built_Paint", [[0, -0.3, 0], [0, high, 0]], [0.05, 0.03], 10, tint=(1, 1, 1))
    side, cells = 1.5, 15 if spot.near else 5
    s = np.linspace(0, side, cells + 1)
    wave = lambda u, v: [0.03 + u * 0.93, high - 0.15 - side + v - 0.25 * u, 0.12 * np.sin(u * 5 + v) * u]  # noqa: E731
    for i in range(cells):
        for j in range(cells):
            u, v = (np.array([i + 0.5, j + 0.5]) / cells - 0.5) * 32
            white = (abs(u) < 3 and abs(v) < 10) or (abs(v) < 3 and abs(u) < 10)
            face = [wave(s[i], s[j]), wave(s[i + 1], s[j]), wave(s[i + 1], s[j + 1]), wave(s[i], s[j + 1])]
            spot.quads("Built_Paint", [face, face[::-1]], tint=(1, 1, 1) if white else swatch("D8232A"))
