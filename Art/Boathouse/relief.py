"""The 10 m contour survey, reduced without flattening the 60 m terraces."""

import math

import numpy as np
from sources import BUILD, HERE

LENGTH, WIDTH = 1.95, 1.95 * 8600 / 16600
SCALE = LENGTH / 16600
CENTRE = (-2.62, -1.75, 1.22)
PINS = [(-5740, 3085), (-960, 455), (-60, 30), (3300, -2090)]


def pin(x, z):
    dx, dz = x - 350, z + 1150
    a = math.radians(33)
    return (dx * math.cos(a) - dz * math.sin(a)) * SCALE, -(dx * math.sin(a) + dz * math.cos(a)) * SCALE


def carve():
    import fast_simplification
    from PIL import Image

    # A code of 128 marks water. Each additional step is 25 m deeper.
    levels = np.array(Image.open(HERE / "Contour.png"))
    rows, columns = levels.shape
    x, y = np.meshgrid(np.linspace(-LENGTH / 2, LENGTH / 2, columns), np.linspace(WIDTH / 2, -WIDTH / 2, rows))
    z = np.where(levels >= 128, -0.004, levels.astype(float) * (60 * SCALE * 1.25) + 0.006)
    vertices = np.stack([x, y, z], -1).reshape(-1, 3)
    grid = np.arange(rows * columns, dtype=np.int32).reshape(rows, columns)
    surface = np.stack([grid[1:, :-1], grid[1:, 1:], grid[:-1, 1:], grid[:-1, :-1]], -1).reshape(-1, 4)
    rim = np.concatenate([grid[0], grid[1:, -1], grid[-1, -2::-1], grid[-2:0:-1, 0]])
    ends = np.roll(rim, -1)
    low = np.arange(len(rim), dtype=np.int32) + len(vertices)
    sides = np.stack([rim, ends, np.roll(low, -1), low], -1)
    vertices = np.vstack([vertices, vertices[rim]])
    vertices[low, 2] = -0.026
    faces = np.vstack([surface, sides])[:, [0, 1, 2, 0, 2, 3]].reshape(-1, 3)
    vertices, faces = fast_simplification.simplify(vertices, faces, target_count=242000, agg=5)
    print(len(vertices), "points", len(faces), "triangles")
    # A separate bed map keeps all the depth steps even where the resin is a single flat triangle.
    depth = np.where(levels >= 128, levels.astype(float) - 128, 0)
    bed = np.clip(depth * 25 / 260, 0, 1)[..., None] ** 0.6
    colour = np.array([143, 224, 208]) * (1 - bed) + np.array([20, 105, 124]) * bed
    Image.fromarray(colour.astype("u1")).save(BUILD / "Bed.png")
    np.savez(BUILD / "carving.npz", vertices=vertices.astype("f4"), faces=faces.astype("i4"))


if __name__ == "__main__":
    carve()
