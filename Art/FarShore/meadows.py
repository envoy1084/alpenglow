"""Bake what stands and lies on the farmland across the lake: hedges, orchards, hay, cattle, tracks, road and railway.

Run bake.py first. Writes to Assets/FarShore. Everything is little-endian Float32 in the game's frame.

Meadows.bin, 4 floats: X, Y, Z, kind + seed. Kinds: 0 cow, 1 round bale, 2 haystack, 3 bush of a hedge, 4 fruit tree.
Ways.bin, 8 floats: from X, Y, Z, width | to X, Y, Z, kind. Kinds: 0 farm track, 1 road, 2 railway, 3 tunnel mouth.
"""

import json

import numpy as np
from scipy import ndimage, spatial

import bake
import survey

COW, BALE, STACK, BUSH, FRUIT = range(5)
TRACK, ROAD, RAIL, MOUTH = range(4)
TRACK_SORTS = (11, 15)
# Across the lake from the kayak, and near enough for a cow to fill a pixel.
REACH = 6500.0


class Farmland:
    def __init__(self, land):
        self.land = land
        # One gap in the photograph would spread along the whole row.
        red, green, blue = (ndimage.uniform_filter(np.nan_to_num(band) ** 2.2, 3) for band in land.photo)
        lush = (2 * green - red - blue) / (red + green + blue + 1e-4)
        rise_z, rise_x = np.gradient(ndimage.gaussian_filter(land.ground, 2), bake.SPACING)
        self.steep = np.hypot(rise_x, rise_z)
        surface = np.nan_to_num(survey.tiles("surface-4m", bake.SIZE, bake.SPACING)[0] - survey.LEVEL, nan=0.0)
        tall = surface - land.ground > 2.0
        open_ground = (lush > 0.14) & (green > 0.045) & (land.ground > 2.0) & (land.ground < 900) & ~tall
        self.meadow = ndimage.binary_opening(open_ground, iterations=1)
        # Metres to the nearest thing that is not meadow.
        self.room = ndimage.distance_transform_edt(self.meadow) * bake.SPACING

    def at(self, grid, points):
        j, i = (np.clip(np.round(v).astype(int), 0, bake.SIZE - 1) for v in self.land.spot(points))
        return grid[j, i]

    def spots(self, rng, count, room, low=0.0, high=900.0, steepest=0.6):
        """Random places on meadows at least `room` metres wide on every side."""
        fits = (self.room > room) & (self.land.ground > low) & (self.land.ground < high) & (self.steep < steepest)
        j, i = np.nonzero(fits)
        p = np.stack([i + 0.5 - bake.SIZE / 2, j + 0.5 - bake.SIZE / 2], 1) * bake.SPACING
        near = np.hypot(*p.T) < REACH
        # The south shore close to the start has its own meadows, made to be seen from a few metres.
        near &= np.hypot(*p.T) > 1700
        p = p[near]
        return p[rng.permutation(len(p))[: count * 6]]


def apart(points, distance, count):
    kept = []
    for p in points:
        if all(np.hypot(*(p - q)) > distance for q in kept):
            kept.append(p)
        if len(kept) == count:
            break
    return np.array(kept)


def scattered(rng, farm):
    things = []

    def put(kind, points, room=1.5):
        points = np.asarray(points, float)
        points = points[farm.at(farm.room, points) > room]
        things.append(np.column_stack([points, np.full(len(points), kind)]))

    for herd in apart(farm.spots(rng, 110, 18, low=60), 160, 110):
        put(COW, herd + rng.normal(0, 17, (rng.integers(6, 17), 2)))
    # Bales lie where the baler dropped them, in rows along the field.
    for field in apart(farm.spots(rng, 80, 20, high=420, steepest=0.35), 190, 80):
        turn = rng.uniform(0, np.pi)
        along, across = np.array([np.cos(turn), np.sin(turn)]), np.array([-np.sin(turn), np.cos(turn)])
        rows = [field + along * (a * 19 + rng.normal(0, 3)) + across * (b * 13 + rng.normal(0, 0.8))
                for a in range(-2, 3) for b in range(-1, 2) if rng.random() < 0.6]  # fmt: skip
        put(BALE, rows)
    for slope in apart(farm.spots(rng, 45, 11, low=40, steepest=0.8), 150, 45):
        put(STACK, slope + rng.normal(0, 9, (rng.integers(4, 11), 2)))
    return things, put


def orchards(rng, farm, put):
    homes = np.fromfile(bake.OUT / "Houses.bin", "<f4").reshape(-1, 12)
    homes = homes[(homes[:, 1] < 420) & (np.hypot(homes[:, 0], homes[:, 2]) < REACH)][:, [0, 2]]
    tree = spatial.cKDTree(homes)
    candidates = farm.spots(rng, 400, 9, high=420, steepest=0.5)
    beside = np.array([15 < d < 70 for d in tree.query(candidates)[0]])
    for grove in apart(candidates[beside], 90, 90):
        turn, size = rng.uniform(0, np.pi), rng.integers(2, 5, 2)
        along, across = np.array([np.cos(turn), np.sin(turn)]), np.array([-np.sin(turn), np.cos(turn)])
        rows = [grove + along * a * 9.5 + across * b * 9.5 + rng.normal(0, 0.7, 2)
                for a in range(-size[0], size[0] + 1) for b in range(-size[1] // 2, size[1] // 2 + 1)
                if rng.random() < 0.88]  # fmt: skip
        put(FRUIT, rows, 3.0)


def tracks(rng, farm, roads, put):
    """Farm tracks over open ground, with stretches of hedge beside some of them."""
    ways = []
    # The track itself is not meadow.
    room = ndimage.maximum_filter(farm.room, 5)
    for feature in roads:
        if feature["properties"]["objektart"] not in TRACK_SORTS:
            continue
        for strand in feature["geometry"]["coordinates"]:
            line = bake.frame(strand)
            if np.hypot(*line[0]) > REACH or np.hypot(*np.diff(line, axis=0).T).sum() < 24:
                continue
            line = bake.even(line, 8.0)
            free = farm.at(room, line) > 4
            level = farm.land.height(line)
            for a, b, ya, yb, seen in zip(line[:-1], line[1:], level[:-1], level[1:], free[:-1] & free[1:]):
                if seen:
                    ways.append((a[0], ya, a[1], 2.6, b[0], yb, b[1], TRACK))
            for start in range(0, len(line) - 8, 14):
                if rng.random() > 0.30:
                    continue
                part = bake.even(line[start : start + rng.integers(4, 12)], 1.7)
                if len(part) < 3:
                    continue
                way = np.gradient(part, axis=0)
                aside = np.stack([-way[:, 1], way[:, 0]], 1) / np.hypot(*way.T)[:, None]
                put(BUSH, part + aside * 3.4 * rng.choice([-1, 1]) + rng.normal(0, 0.35, part.shape))
    return ways


def lines(land):
    """Road and railway on their walls. Where the hill stands far above the line, it runs through a tunnel."""
    ways = []
    for name, kind, width in (("road", ROAD, 7.0), ("valley", RAIL, 5.0)):
        points = np.array(json.loads((bake.OUT / "Lines.json").read_text())[name]["points"])
        buried = land.height(points[:, [0, 2]]) - points[:, 1] > 7.0
        buried = ndimage.binary_opening(buried, iterations=2)
        for k in range(len(points) - 1):
            if not buried[k] and not buried[k + 1]:
                ways.append((*points[k], width, *points[k + 1], kind))
            elif buried[k] != buried[k + 1]:
                # The mouth looks away from the hill.
                inner, outer = (k, k + 1) if buried[k] else (k + 1, k)
                ways.append((*points[outer], width, *points[inner], MOUTH))
        print(name, "tunnel mouths", int((buried[1:] != buried[:-1]).sum()))
    return ways


if __name__ == "__main__":
    land = bake.Land()
    farm = Farmland(land)
    rng = np.random.default_rng(1291)
    things, put = scattered(rng, farm)
    orchards(rng, farm, put)
    roads = json.loads((survey.CACHE / "roads.json").read_text())
    ways = tracks(rng, farm, roads, put) + lines(land)
    things = np.concatenate(things)
    things = things[land.seen(things[:, :2], 2.0)]
    ways = np.array(ways, "<f4")
    ways = ways[land.seen(ways[:, [0, 2]], 2.0)]
    kinds = things[:, 2] + rng.random(len(things)) * 0.98
    np.column_stack([things[:, 0], land.height(things[:, :2]), things[:, 1], kinds]).astype("<f4").tofile(
        bake.OUT / "Meadows.bin"
    )
    ways.tofile(bake.OUT / "Ways.bin")
    print("Meadows.bin", {n: int((things[:, 2] == k).sum()) for k, n in enumerate(("cows", "bales", "stacks", "bushes", "fruit"))})
    print("Ways.bin", {n: int((ways[:, 7] == k).sum()) for k, n in enumerate(("track", "road", "rail", "mouth"))})
