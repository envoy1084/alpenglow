"""The line an elastic cord takes when it is pulled tight over whatever lies under it."""

import numpy as np
from mathutils import Vector

# Half a cord's thickness, and what a second cord adds where it crosses a first.
RADIUS = 0.004
CORD = 0.009
HIGH = 2.0


def height(solid, x, z):
    """Top of a solid at a place on the deck, or nothing."""
    hit = solid.ray_cast(Vector((x, HIGH, z)), Vector((0, -1, 0)))[0]
    return hit.y if hit else -np.inf


def upper(points):
    """Upper convex hull of points sorted from left to right."""
    hull = []
    for p in points:
        while len(hull) > 1 and np.cross(hull[-1] - hull[-2], p - hull[-2]) >= 0:
            hull.pop()
        hull.append(p)
    return np.array(hull)


def taut(rest, solids, below=None):
    """`rest` holds the joints of the cord at rest. Its ends stay hooked where they are. `below` is a cord it crosses."""
    first, last = rest[0], rest[-1]
    flat = np.hypot(*(last - first)[[0, 2]])
    share = np.linspace(0, 1, 301)
    ground = first + (last - first) * share[:, None]
    side = np.array([-(last - first)[2], 0, (last - first)[0]]) / flat * RADIUS
    tops = np.array([
        max(height(s, *(p + side * k)[[0, 2]]) for s in solids for k in (-1, 0, 1)) for p in ground]) + RADIUS
    if below is not None:
        # Both cords run between mirrored fittings and meet half way.
        tops[150] = max(tops[150], below[len(below) // 2][1] + CORD)
    profile = [np.array([s * flat, top]) for s, top in zip(share[8:-8], tops[8:-8]) if np.isfinite(top)]
    line = upper([np.array([0, first[1]]), *profile, np.array([flat, last[1]])])
    way = np.linspace(0, flat, 1201)
    high = np.interp(way, line[:, 0], line[:, 1])
    length = np.r_[0, np.cumsum(np.hypot(np.diff(way), np.diff(high)))]
    old = np.r_[0, np.cumsum(np.linalg.norm(np.diff(rest, axis=0), axis=1))]
    at = np.interp(old / old[-1] * length[-1], length, way)
    result = first + (last - first) * (at / flat)[:, None]
    result[:, 1] = np.interp(at, way, high)
    return result
