"""Keep trees on soil and on ledges wide enough to carry a root plate."""

import numpy as np
from scipy.spatial import cKDTree

from grow import KINDS

WALL, JOINT, SHELF = np.tan(np.radians([55, 65, 35]))
# Enable each opening only when its wall mesh is in place. Centre XZ, width across the bank,
# heading out to the lake in degrees from east towards north, depth inland, upper limit.
WINDOWS = {
    "stream": (340, -2, 24, 119, 8, 18),
    "gool": (809, -362, 32, 133, 13, 21),
    "gool-west": (738, -316, 18, 120, 12, 14),
    "gool-east": (969, -518, 21, 135, 10, 15),
    "ravine": (260, 63, 19, 150, 10, 14),
    "culvert": (86, 228, 26, 124, 11, 12),
}
OPEN = ()


def windows(plants):
    keep = np.ones(len(plants), bool)
    x, y, z = plants["place"].T
    for name in OPEN:
        a, b, width, heading, deep, high = WINDOWS[name]
        c, s = np.cos(np.radians(heading)), np.sin(np.radians(heading))
        along = (x - a) * s + (z - b) * c
        behind = (z - b) * s - (x - a) * c
        keep &= ~((abs(along) < width / 2) & (behind > -3) & (behind < deep) & (y < high) & (plants["height"] > 2))
    return plants[keep]


def ledges(bank, x, z):
    """Try nearer ledges first. The whole 1.2 m root plate must sit on the same shelf."""
    found = np.zeros(len(x), bool)
    grid = np.mgrid[-3:4, -3:4].reshape(2, -1).T * .5
    radius = np.linalg.norm(grid, axis=1)
    for dx, dz in grid[np.argsort(radius)[1:]]:
        if np.hypot(dx, dz) > 1.5:
            break
        left = np.flatnonzero(~found)
        a, b = x[left] + dx, z[left] + dz
        middle = bank.at(a, b)
        good = (middle > .1) & (np.linalg.norm(bank.slope(a, b), axis=1) < SHELF)
        # A flat average across a sharp ridge is not a ledge.
        for u, v in [(0, .6), (0, -.6), (.6, 0), (-.6, 0)]:
            i = np.flatnonzero(good)
            edge = bank.at(a[i] + u, b[i] + v)
            good[i] &= (edge > .02) & (abs(edge - middle[i]) < .6 * SHELF)
        at = left[good]
        found[at], x[at], z[at] = True, a[good], b[good]
    return found


def on_soil(plants, bank):
    x, _, z = plants["place"].T
    grade = np.linalg.norm(bank.slope(x, z), axis=1)
    keep = grade <= WALL
    # A six-metre sample cannot establish a ledge. In joints keep only low, hardy growth.
    hardy = [i for i, name in enumerate(KINDS) if name.startswith(("Yew", "SpruceYoung", "Hazel", "Thicket"))]
    small = (plants["height"] <= 5) & np.isin(plants["kind"], hardy)
    seek = ~keep & ((grade <= JOINT) | small) & (bank.falls.covers(x, z) | bank.shore.covers(x, z))
    a, b = x[seek], z[seek]
    moved = ledges(bank, a, b)
    distance = cKDTree(plants["place"][keep, ::2]).query(np.stack([a, b], 1), distance_upper_bound=1.)[0]
    moved &= distance > .8
    x[seek], z[seek], keep[seek] = a, b, moved
    print("walls", np.sum(grade > WALL), "moved onto ledges", moved.sum(), flush=True)
    return windows(plants[keep])


def snags(plants):
    """Keep the scattered casualties as centres of small groups of dead trees."""
    kinds = list(KINDS)
    a, b = kinds.index("SnagA"), kinds.index("SnagB")
    living = (plants["height"] > 13) & ~np.isin(plants["kind"], [a, b])
    dead = np.isin(plants["kind"], [a, b])
    count = round(.04 * (living | dead).sum()) - dead.sum()
    if count <= 0 or not dead.any():
        return
    gap = cKDTree(plants["place"][dead, ::2]).query(plants["place"][living, ::2])[0]
    neighbours = np.flatnonzero(living)[np.argpartition(gap, count - 1)[:count]]
    plants["kind"][neighbours] = np.where(plants["hue"][neighbours] < 128, a, b)
    print("snags", dead.sum() + count, "of", (living | dead).sum(), flush=True)
