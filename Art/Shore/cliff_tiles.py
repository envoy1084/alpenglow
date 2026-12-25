"""Shared grid vertices and the bounds and normal cones of each 8 by 8 tile."""

import json
import struct

import numpy as np


def unit(a):
    return a / np.maximum(1e-9, np.linalg.norm(a, axis=-1, keepdims=True))


def diagonals(rows, columns):
    # At each of the four corners the diagonal goes to the interior. Otherwise the front and rear
    # triangles at that corner would share all three edges. Keep the same split at every level.
    return (np.arange(rows)[:, None] < rows / 2) == (np.arange(columns)[None, :] < columns / 2)


def halves(p):
    a, b, c, d = p[:-1, :-1], p[:-1, 1:], p[1:, :-1], p[1:, 1:]
    same = diagonals(*a.shape[:2])[..., None]
    first = np.cross(c - a, np.where(same, d, b) - a)
    second = np.cross(d - np.where(same, a, c), b - np.where(same, a, c))
    return np.stack([first, second], 2)


def bounds(p, rear):
    rows, cols = np.subtract(p.shape[:2], 1)
    assert not (rows % 8 or cols % 8)
    normals = unit(halves(p))
    if rear:
        normals *= -1
    normals = normals.reshape(rows // 8, 8, cols // 8, 8, 2, 3).transpose(0, 2, 1, 3, 4, 5).reshape(-1, 128, 3)
    axis = unit(normals.mean(1))
    cosine = (normals * axis[:, None, :]).sum(-1).min(1)
    sine = np.sqrt(np.maximum(0., 1. - np.maximum(0., cosine) ** 2))
    windows = np.lib.stride_tricks.sliding_window_view(p, (9, 9), axis=(0, 1))[::8, ::8]
    pieces = windows.reshape(-1, 3, 81)
    centre = (pieces.min(2) + pieces.max(2)) * .5
    radius = np.linalg.norm(pieces - centre[:, :, None], axis=1).max(1)
    return np.column_stack([centre, radius + .005, axis, sine + .0001]).astype("<f4")


def write(file, wall, x, y, front, back, marks, coverage):
    # 1/512 m in local axes keeps both sides of the rock within a millimetre of the bake.
    offsets = np.rint((np.stack([x, y, front, back], -1) - np.array([0., wall.origin[1], 0., 0.])) * 512.)
    if np.max(abs(offsets)) > 32767 or not np.isfinite(offsets).all():
        raise ValueError("Cliff outside its local coordinates")
    grid = np.zeros(x.shape, [("place", "<i2", 4), ("normal", "i1", 3), ("cover", "u1"), ("marks", "u1", 4)])
    grid["place"] = offsets
    normal = np.cross(np.gradient(offsets[..., [0, 1, 2]], axis=0), np.gradient(offsets[..., [0, 1, 2]], axis=1))
    # Rows that fold onto the edge of the ground have no face. They look the way the edge does.
    for i in range(1, len(normal)):
        flat = np.linalg.norm(normal[i], axis=-1) < 1e-6
        normal[i, flat] = normal[i - 1, flat]
    grid["normal"] = np.rint(unit(normal) * 127)
    grid["cover"] = np.rint(coverage * 255)
    grid["marks"] = np.rint(np.clip(marks, 0, 1) * 255)

    tiles = []
    counts = []
    positions = offsets / 512.
    for stride in (1, 2, 4, 8):
        for side in (2, 3):
            p = positions[::stride, ::stride, :][..., [0, 1, side]]
            tiles.append(bounds(p, side == 3))
        counts.append(2 * len(tiles[-1]))
    head = dict(origin=wall.origin.tolist(), along=wall.axes[0].tolist(), rows=len(x), columns=x.shape[1], counts=counts,
                low=positions.min((0, 1))[:3].tolist(), high=positions.max((0, 1))[[0, 1, 3]].tolist())
    header = json.dumps(head).encode()
    header += b" " * (-(8 + len(header)) % 16)
    with file.open("wb") as output:
        output.write(b"ACLF" + struct.pack("<I", len(header)) + header)
        grid.tofile(output)
        for tile in tiles:
            tile.tofile(output)
    print("tiles", counts, "triangles", np.array(counts) * 128, "vertices", x.size, "bytes", file.stat().st_size)
