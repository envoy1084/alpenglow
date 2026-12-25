"""Talus at the water's edge. Settle each fall on its own patch of the survey."""

import json
import subprocess
from functools import cache

import numpy as np
from scipy import ndimage
from scipy.spatial import cKDTree
from scipy.spatial.transform import Rotation

from contacts import vertices
from stock import TAKEN

# Places where scree reaches the lake below a break in the bank. East, south in metres.
LEDGES = [(239, 97.5), (218, 117.5), (249, 73.7), (3458, -2065.2), (3440, -2054.9),
          (354, -16.8), (40, 251.1), (-184, 34.5), (190, 140.2)]
STEP = .02
DIRECTIONS = np.array([[0, 0], [1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [-1, 1], [1, -1], [-1, -1]])


def gravel():
    """Take the crests of the scanned gravel bed. Each crest gets closed flakes instead of an open sheet."""
    name = "coast_land_rocks_04"
    source = "https://dl.polyhaven.org/file/ph-assets/Models/gltf"
    TAKEN.mkdir(exist_ok=True, parents=True)
    for extension, size, suffix in [("gltf", "2k", "_2k"), ("bin", "8k", "")]:
        target = TAKEN / f"{name}.{extension}"
        if not target.exists():
            url = f"{source}/{size}/{name}/{name}{suffix}.{extension}"
            temp = target.with_suffix(".part")
            subprocess.run(["curl", "-fsSL", "--retry", "3", "-A", "asset-fetch", "-o", temp, url], check=True)
            temp.replace(target)
    description = json.loads((TAKEN / f"{name}.gltf").read_text())
    index = description["meshes"][0]["primitives"][0]["attributes"]["POSITION"]
    points = description["accessors"][index]
    offset = description["bufferViews"][points["bufferView"]]["byteOffset"]
    x, height, z = np.fromfile(TAKEN / f"{name}.bin", "<f4", points["count"] * 3, offset=offset).reshape(-1, 3).T
    bed = np.full((300, 300), -1., np.float32)
    np.maximum.at(bed, (np.rint(x * 24 + 150).astype(int), np.rint(z * 24 + 150).astype(int)), height)
    peaks = (bed == ndimage.maximum_filter(bed, 7)) & (bed > -.05)
    return (np.argwhere(peaks) - 150) / 24


def sites(shore, candidates):
    x, z = candidates
    wet = shore.lakeside(x, z) & (abs(shore.bank.at(x, z)) < .18)
    x, z = x[wet], z[wet]
    slope = np.linalg.norm(shore.bank.slope(x, z), axis=1)
    keep = (slope > .12) & (slope < .78)
    # Start well clear of the village wall and the windthrow by the culvert.
    keep &= ~((x > -965) & (x < -635) & (z > 450) & (z < 655))
    keep &= np.hypot(x - 25, z - 264) > 10
    places = list(LEDGES)
    for point in np.column_stack([x[keep], z[keep]]):
        if np.min(np.linalg.norm(np.asarray(places) - point, axis=1)) < 62:
            continue
        places.append(point)
    return np.array(places)


def tiles():
    """Twelve deposits. Sample the smaller stones from a truncated inverse power law."""
    rng = np.random.default_rng(842)
    peaks = gravel()
    for i in range(12):
        width = rng.uniform(4.4, 7.6)
        big = rng.uniform(1.05, 1.76, 2 + i % 3)
        many = 1 / rng.uniform(1 / .87, 1 / .105, int(width * 13))
        long = np.sort(np.r_[big, many])[::-1]
        centres = rng.normal(size=(len(long), 2)) * [width * .18, .59]
        centres = np.clip(centres, [-width * .43, -1.4], [width * .43, 1.4])
        centres[:2] = [[-.45, -.32], [.61, .04]]
        field = peaks - rng.uniform(-1.5, 1.5, 2)
        apron = field[np.linalg.norm(field / [width * .5, 1.48], axis=1) < 1]
        yield width, centres, long, apron


@cache
def longest(name):
    return np.ptp(vertices(name, 0), axis=0).max()


class Fall:
    """A two-centimetre height field of material already at rest. Gravity acts along world Y."""

    def __init__(self, bank, centre, rng):
        self.bank = bank
        self.rng = rng
        self.centre = centre
        x, z = centre
        slope = bank.slope(np.array([x]), np.array([z]), .8)[0]
        self.tip = np.arctan(np.linalg.norm(slope))
        self.turn = Rotation.from_euler("Y", np.arctan2(*-slope))
        # The survey spacing is at least 50 cm. Interpolate once over the whole fall.
        axis = np.arange(-6., 6.01, .1)
        u, v = np.meshgrid(axis, axis, indexing="ij")
        self.ground = ndimage.zoom(bank.at(x + u, z + v), 601 / len(axis), order=1)
        self.bed = self.ground.copy()
        self.resting = []

    def drop(self, name, at, length, pose, travel, reach, wood=False):
        points = vertices(name, 0 if length > .7 else 1)
        scale = length / longest(name)
        shape = pose.apply(points) * scale
        footprint = np.rint(shape[:, ::2] / STEP).astype(int)
        cell = np.rint(self.turn.apply([at[0], 0, at[1]])[::2] / STEP).astype(int) + 300
        # Drop to first contact. Roll downhill in diminishing steps until friction stops the slide.
        # Soft gravel gives a little at contact. The underlying survey can move by centimetres.
        sink = min(.17, .19 * np.ptp(shape[:, 1]))
        give = min(.045, sink)
        for step in travel:
            offsets = DIRECTIONS * step
            u, v = (cell + footprint + offsets[:, None]).transpose(2, 0, 1)
            floor = self.ground[u, v]
            on = self.bed[u, v]
            # Soil takes the whole foot. Stone stops the fall at its first point of support.
            stop = np.max(np.where(on > floor, on - give, floor - sink) - shape[:, 1], axis=1)
            best = np.argmin(stop + .43 * STEP * np.linalg.norm(offsets, axis=1))
            cell += offsets[best]
            y = stop[best]
        u, v = (cell + footprint).T
        above = y + shape[:, 1]
        if wood:
            if above.max() < .13 or above.min() > .28 or np.min(above - self.ground[u, v]) > .09:
                return False
        elif above.max() < -.95 or above.min() > 1.4 or np.min(above - self.ground[u, v]) > .09:
            return False
        # Snapping a foot to a two-centimetre cell can move it across a steep lip.
        # Keep contact with the gravel at the actual vertices as well as on the grid.
        x, z = self.centre + (cell - 300) * STEP
        soil = self.bank.at(x + shape[:, 0], z + shape[:, 2])
        settle = max(0., np.min(above - self.ground[u, v]) + min(sink, .035), np.min(above - soil) + .002)
        y -= settle
        above -= settle
        # Fill the gaps between samples of a large top face for the next, smaller stone.
        radius = 1 if length > .56 else 0
        low = np.min([u, v], axis=1) - radius
        high = np.max([u, v], axis=1) + radius + 1
        top = np.full(high - low, -np.inf)
        np.maximum.at(top, (u - low[0], v - low[1]), above)
        area = self.bed[low[0]:high[0], low[1]:high[1]]
        np.maximum(area, ndimage.maximum_filter(top, 2 * radius + 1), out=area)
        self.resting.append((name, [x, y, z], scale, pose.as_quat(), reach))
        return True

    def driftwood(self, width):
        rng = self.rng
        for j in range(rng.integers(1, 3)):
            for attempt in range(32):
                log = j == 0 and attempt < 8 and rng.random() < .81
                name, size = ("Trunk", 3.05) if log else ("Branch", 1.30)
                yaw = rng.normal(0, .34) + (0 if log else np.pi / 2)
                pose = self.turn * Rotation.from_euler("XY", [self.tip * .78, yaw])
                along = rng.choice([-1, 1]) * rng.uniform(.26, .43) * width
                if self.drop(name, [along, rng.uniform(-.58, .52)], size, pose, (3, 1), 62., wood=True):
                    break
            else:
                if j == 0:
                    return False
        return True

    def settle(self, tile, moss):
        width, centres, sizes, apron = tile
        rng = self.rng
        flip = rng.choice([-1, 1])
        for j, (at, length) in enumerate(zip(centres, sizes)):
            if j == 2:
                # Trap the limbs behind the first blocks before smaller debris fills the gaps.
                if not self.driftwood(width):
                    return None
            name = f"Karst{rng.integers(4 if length > .65 else 0, 12):02}"
            if moss and j < 2:
                name = ("MossBlock", "MossSlab")[j]
            turn = rng.uniform(-np.pi, np.pi)
            lean = rng.normal(.84 * self.tip, .15)
            pose = self.turn * Rotation.from_euler("XYZ", [lean, turn, rng.normal(0, .19)])
            self.drop(name, at * [flip, 1] + rng.uniform(-.14, .14, 2), length, pose,
                      (19, 9, 4, 2, 1) if length > .35 else (12, 6, 3, 1), min(68., 22 + length * 64))
        return apron * [flip, 1]


def record(shore, rows, dtype):
    names, places, sizes, turns, limits = zip(*rows)
    table = np.empty(len(rows), dtype)
    table["p"], table["s"], table["k"] = places, sizes, [shore.names.index(n) for n in names]
    table["q"] = np.rint(np.array(turns) * 32767)
    table["r"] = shore.rng.integers(0, 65536, len(rows))
    table["n"] = limits
    return table


def deposits(shore, table, count, candidates):
    rng = np.random.default_rng(1948)
    places = sites(shore, candidates)
    patterns = list(tiles())
    rows, gravel_at = [], []
    chosen = []
    for i, centre in enumerate(places):
        # Neighbours never share a layout, even across a bend.
        near = np.linalg.norm(places[:i] - centre, axis=1) < 200
        used = set(np.array(chosen)[near])
        variant = int(rng.choice(sorted(set(range(12)) - used)))
        chosen.append(variant)
        fall = Fall(shore.bank, centre, rng)
        apron = fall.settle(patterns[variant], np.linalg.norm(centre - [3460, -2066]) < 80)
        if apron is None:
            continue
        rows.extend(fall.resting)
        gravel_at.extend(centre + fall.turn.apply(np.column_stack([apron[:, 0], np.zeros(len(apron)),
                                                                   apron[:, 1]]))[:, ::2])
        print("Heap", i, variant, centre.round(2), round(patterns[variant][0], 2), len(fall.resting), len(apron))
    # A flake patch straddles the survey. Seat it on the local slope rather than the plane of the whole tile.
    x, z = np.array(gravel_at).T
    y = shore.bank.at(x, z)
    slope = shore.bank.slope(x, z, .27)
    for j in np.flatnonzero((y > -1.15) & (y < 1.1) & (np.linalg.norm(slope, axis=1) < .86)):
        dx, dz = slope[j]
        pose = Rotation.from_euler("YX", [np.arctan2(-dx, -dz), np.arctan(np.hypot(dx, dz))])
        pose *= Rotation.from_euler("Y", rng.uniform(0, 2 * np.pi))
        rows.append((f"Shingle{rng.integers(6)}", [x[j], y[j] - .012, z[j]], rng.uniform(.6, 1.12),
                     pose.as_quat(), 22.))
    # Clear the old loose boulders from the falls and leave most intervening beach open.
    distance = cKDTree(places).query(table["p"][:count, ::2])[0]
    keep = ~shore.lakeside(*table["p"][:count, ::2].T) | ((distance > 4.5) & (rng.random(count) < .09))
    return np.concatenate([table[:count][keep], table[count:], record(shore, rows, table.dtype)])
