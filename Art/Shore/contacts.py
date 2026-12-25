"""Hull contacts from the same posed mesh as the visible stone or log."""

import json
import struct
from functools import cache

import numpy as np
from scipy.spatial import ConvexHull
from scipy.spatial.transform import Rotation

from stock import OUT


@cache
def vertices(name, level=None):
    raw = (OUT / f"{name}.model").read_bytes()
    size = struct.unpack_from("<I", raw, 4)[0]
    head = json.loads(raw[8:8 + size])
    points = np.frombuffer(raw, "<f4", head["vertices"] * 6, 8 + size).reshape(-1, 6)
    if level is None:
        return points[:, :3].astype(float)
    part = head["parts"][level]
    offset = 8 + size + head["vertices"] * 24 + part["start"] * 4
    indices = np.frombuffer(raw, "<u4", part["count"], offset)
    return points[np.unique(indices), :3].astype(float)


def sections(points):
    """Split the outline along its long axis so the bow can slide past tapered ends."""
    lo, hi = points[:, 1].min(), points[:, 1].max()
    if hi < -.25 or lo > 1.0:
        return
    # The kayak spans -10 to +26 cm at rest. Use its nearest slice for partly submerged rocks.
    bottom = min(-.1, hi - .05)
    top = max(.26, lo + .05)
    band = points[(points[:, 1] >= bottom) & (points[:, 1] <= top)][:, ::2]
    if len(band) < 4:
        return
    horizontal = band - band.mean(0)
    axes = np.linalg.eigh(horizontal.T @ horizontal)[1][:, ::-1]
    axes[:, 1] = [-axes[1, 0], axes[0, 0]]
    u, v = (band @ axes).T
    wide = np.ptp(u)
    # Narrow, half-submerged stones can still catch the stem of the kayak.
    if wide < .075:
        return
    count = min(17, int(np.ceil(wide / .16)))
    # Sample each slice through the middle. The corners of a bounding box would
    # otherwise stop the kayak well before the sloping ends of the rock.
    hull = ConvexHull(band).vertices
    u, v = u[hull], v[hull]
    du, dv = np.roll(u, -1) - u, np.roll(v, -1) - v
    half = wide / count / 2
    heading = np.arctan2(axes[1, 0], axes[0, 0])
    for i in range(count):
        centre = u.min() + (2 * i + 1) * half
        crossing = ((u <= centre) != (u + du <= centre))
        across = v[crossing] + dv[crossing] * ((centre - u[crossing]) / du[crossing])
        if len(across) < 2 or np.ptp(across) < .035:
            continue
        left, right = across.min(), across.max()
        x, z = axes @ [centre, (left + right) / 2]
        yield [x, (hi + lo) / 2, z, half, (hi - lo) / 2, (right - left) / 2, heading]


def contacts(table, kinds):
    rows = []
    for index, kind in enumerate(kinds):
        name = kind["name"]
        if "grown" in kind or name in ("Branch", "Root", "Tangle", "Twig", "FaceA", "FaceB"):
            continue
        points = vertices(name, 0)
        instances = table[table["k"] == index]
        radius = np.linalg.norm(points, axis=1).max()
        instances = instances[abs(instances["p"][:, 1] - .4) < .7 + instances["s"] * radius]
        if not len(instances):
            continue
        poses = Rotation.from_quat(instances["q"]).as_matrix()
        for row, rotation in zip(instances, poses):
            placed = (points @ rotation.T) * row["s"] + row["p"]
            rows.extend(sections(placed))
    return np.round(rows, 4).tolist()
