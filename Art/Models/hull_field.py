"""Distance to the kayak's shell on a small grid, for water that meets it.

python hull_field.py KAYAK.npz OUT     (the file `Art/Paddler/extract.py` writes)

Kayak axes in metres. The boat is the same on both sides, so only the right half is kept. Inside is negative, with the
cockpit closed at the rim. Layout: three int32 counts, three float32 for the low corner, three for the high one, then
float16 metres with x running fastest.
"""

import sys

import numpy as np
from scipy import ndimage
from scipy.spatial import cKDTree

COUNT = np.array([48, 72, 224])
LOW, HIGH = np.array([0.0, -0.42, -2.62]), np.array([0.70, 0.62, 2.50])
CELL = 0.01


def shell(source):
    points, faces = source["Hull"], source["Hull_faces"]
    corners = points[faces]
    across = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
    normals = np.zeros_like(points)
    for k in range(3):
        np.add.at(normals, faces[:, k], across)
    return points, normals / np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)


def filled(points, rim, at):
    """Whether places lie between the bottom and the top of the shell, straight up and down."""
    size = (np.array([1.5, 5.4]) / CELL).astype(int)
    top, bottom = np.full(size, -9.0), np.full(size, 9.0)
    for cloud in (points, rim):
        for side in (1, -1):
            i = ((cloud[:, 0] * side + 0.75) / CELL).astype(int)
            j = ((cloud[:, 2] + 2.7) / CELL).astype(int)
            np.maximum.at(top, (i, j), cloud[:, 1])
            np.minimum.at(bottom, (i, j), cloud[:, 1])
    hole = ndimage.binary_closing(top > -5, iterations=2)
    top = np.where(hole, ndimage.grey_closing(np.where(hole, top, -0.2), size=(55, 95)), -9.0)
    grid = [(at[:, 0] + 0.75) / CELL - 0.5, (at[:, 2] + 2.7) / CELL - 0.5]
    low = ndimage.map_coordinates(np.where(bottom > 5, 0.4, bottom), grid, order=1)
    high = ndimage.map_coordinates(np.where(top < -5, -0.4, top), grid, order=1)
    return (at[:, 1] > low) & (at[:, 1] < high)


def main(source, out):
    source = np.load(source)
    points, normals = shell(source)
    axes = [np.linspace(LOW[k], HIGH[k], COUNT[k]) for k in range(3)]
    z, y, x = np.meshgrid(axes[2], axes[1], axes[0], indexing="ij")
    at = np.stack([x, y, z], -1).reshape(-1, 3)
    far, nearest = cKDTree(points).query(at, workers=4)
    # Between vertices the nearest one is a little too far, so close by measure to its plane.
    flat = np.abs(np.einsum("ij,ij->i", at - points[nearest], normals[nearest]))
    far = np.where(far < 0.012, np.minimum(far, flat), far)
    far = np.where(filled(points, source["Coaming"], at), -far, far)
    with open(out, "wb") as f:
        f.write(COUNT.astype("<i4").tobytes() + LOW.astype("<f4").tobytes() + HIGH.astype("<f4").tobytes())
        f.write(far.astype("<f2").tobytes())
    grid = far.reshape(COUNT[::-1])
    j = int(np.argmin(np.abs(axes[1])))
    for k in range(0, COUNT[2], 28):
        row = grid[k, j]
        print(f"z {axes[2][k]:+.2f} half beam at the waterline {axes[0][np.argmax(row > 0)]:.3f}")


main(*sys.argv[1:])
