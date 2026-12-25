"""Plant the gardens of Iseltwald where the lidar found trees, hedges and shrubs. Run after Art/Forest/bank.py and mixture.py.

Reads what lidar.py found. Around the houses it takes out the forest's guesses and puts in what stands there. It can run
again on its own result. Writes Assets/Forest/Plants.bin, shifts the plants that Drips.bin names and turns the
forest floor between the houses into lawn in Assets/Lake/Cover.png.
"""

import json
import struct
import sys
from pathlib import Path

import numpy as np
import shapely
import shapely.ops
from PIL import Image
from scipy import ndimage
from scipy.spatial import cKDTree

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "Art" / folder) for folder in ("Structures", "Shore", "Lake", "Forest")]
import clearings  # noqa: E402
import surveyed  # noqa: E402
import village_places as places  # noqa: E402
from plant import KIND, OUT, RECORD, WIDE, Bank  # noqa: E402
from village import Village  # noqa: E402

import kitchen  # noqa: E402
import plants as models  # noqa: E402
import lidar  # noqa: E402
from choice import bush, fits, hedging, single  # noqa: E402

# In Forest.kinds order: the forest, 16 bank trees, 8 overhangs, then the gardens.
FIRST = len(KIND) + 24
KINDS = {name: FIRST + i for i, name in enumerate(models.KINDS)} | KIND
# How far a garden reaches from a house, and the share of closed canopy from which it is a wood.
REACH, WOOD = 26.0, 0.60
# Built things that stand in the way. Dressing is left out: it is what the gardens are full of.
BUILT = ("Boathouse", "Jetty", "Landing", "Quay", "Row", "Bench", "Picnic")
# How dark a lawn is under a tree. From 0.24 on the renderer takes the ground for forest floor.
LAWN_SHADE = 0.22
# How far from a house the grass is kept short.
LAWN = 15.0
# The steepest ground that is mown, in metres up for each metre along.
MOWABLE = 0.38


def size(name):
    """Height and radius of a kind as modelled."""
    raw = (OUT / f"{name}0.tree").read_bytes()
    head = json.loads(raw[8:8 + struct.unpack_from("<I", raw, 4)[0]])
    return head["height"], head["radius"]


class Plot:
    """Where the gardens are and what in them must stay free."""

    def __init__(self):
        self.ground = Bank()
        self.village = Village(surveyed.load(), surveyed.Ground())
        self.houses, self.streets = self.village.solid, self.village.streets
        cars = [shapely.Point(p) for a, b, n, _ in places.CARS for p in np.linspace(a, b, n)]
        cars += [shapely.Point(x, z) for x, z, _ in places.CARAVANS + places.TRAILERS]
        self.beds = shapely.union_all([shapely.LineString(b).buffer(kitchen.BROAD / 2, cap_style="flat") for b in kitchen.BEDS])
        self.solid = shapely.union_all([self.houses, *[c.buffer(1.3) for c in cars]])
        points = np.concatenate([clearings.built(1400, name) for name in BUILT])
        self.built = cKDTree(points[:, [0, 2]])
        _, self.plants, _ = lidar.heights()
        closed = ndimage.uniform_filter((self.plants > 5).astype(np.float32), 41) > WOOD
        closed = ndimage.binary_dilation(ndimage.binary_opening(closed, iterations=6), iterations=10)
        x = lidar.WEST + (np.arange(lidar.COLUMNS) + 0.5) * lidar.CELL
        z = lidar.NORTH + (np.arange(lidar.ROWS) + 0.5) * lidar.CELL
        near = shapely.contains_xy(self.houses.buffer(REACH), *np.meshgrid(x, z))
        self.mask = near & ~closed

    def inside(self, x, z):
        x, z = np.asarray(x, float), np.asarray(z, float)
        there = (x > lidar.WEST) & (x < lidar.EAST) & (z > lidar.NORTH) & (z < lidar.SOUTH)
        j, i = lidar.cell(np.where(there, x, lidar.WEST), np.where(there, z, lidar.NORTH))
        return there & self.mask[j, i]

    def green(self, x, z, reach=3):
        """Height of the tallest plant within a few half-metres."""
        j, i = lidar.cell(np.asarray(x), np.asarray(z))
        return ndimage.maximum_filter(self.plants, 2 * reach + 1)[j, i]

    def free(self, place, room, street=0.1):
        """The place, moved off the road or the wall if it stands less than an arm's length inside, or None."""
        spot = shapely.Point(place)
        for shape, gap in ((self.streets, street), (self.houses, room)):
            if shape.distance(spot) < gap:
                edge = shapely.boundary(shape.buffer(gap + 0.02))
                moved = shapely.ops.nearest_points(edge, spot)[0]
                if moved.distance(spot) > 1.7:
                    return None
                spot = moved
        if self.solid.distance(spot) < min(room, 0.3) or self.streets.contains(spot) or self.built.query([spot.x, spot.y])[0] < room:
            return None
        if self.beds.distance(spot) < 0.25 or self.ground.at(np.array([spot.x]), np.array([spot.y]))[0] < 0.35:
            return None
        return np.array([spot.x, spot.y])


class Planting:
    def __init__(self, plot):
        self.plot, self.rows, self.rng = plot, [], np.random.default_rng(1306)
        self.sizes = {name: size(name) for name in {**models.KINDS, **KIND}}
        self.tally, self.joined = {}, 0

    def put(self, name, x, z, height, wide, heading=None, light=0.5, hue=None, climb=0.0, foot=None):
        """`wide` stretches the plant sideways, against its own height."""
        ground = self.plot.ground
        if foot is None:
            steep = float(np.linalg.norm(ground.slope(np.array([x]), np.array([z]))))
            foot = float(ground.at(np.array([x]), np.array([z]))[0]) - 0.03 - min(steep, 1.5) * height * 0.02
        row = np.zeros(1, RECORD)[0]
        byte = lambda v: int(np.round(np.clip(v, 0, 1) * 255))  # noqa: E731
        needles = name.startswith(("Spruce", "Yew", "HedgeThuja", "Topiary"))
        low = 0.86 if needles else 0.80
        row["place"], row["height"], row["kind"] = (x, foot, z), height, KINDS[name]
        turn = self.rng.random() if heading is None else heading / (2 * np.pi) % 1
        row["heading"], row["hue"], row["light"] = byte(turn), byte(self.rng.beta(2, 2) if hue is None else hue), byte(light)
        row["wide"], row["closed"] = byte((wide - low) / (1.26 - low)), 34
        if name in models.PLANTS:
            row["spare"] = (3, int(np.clip(round(128 + 256 * climb), 1, 255)))
        self.rows.append(row)
        kin = "".join(c for c in name if not c.isdigit())
        self.tally[kin] = self.tally.get(kin, 0) + 1

    def hedge(self, found):
        """Lengths of one kind along the line, each on the slope between its ends."""
        plot = self.plot
        line = shapely.LineString(found["line"])
        kind = hedging(found)
        height = float(np.clip(found["height"], 0.8, 3.2))
        base = "Low" if height < 1.65 else "Tall"
        steps = max(2, round(line.length / 0.5) + 1)
        spots = [plot.free(line.interpolate(k / (steps - 1), normalized=True).coords[0], 0.42, 0.42) for k in range(steps)]
        planted, run = 0.0, []
        for spot in [*spots, None]:
            if spot is not None and (not run or np.linalg.norm(spot - run[-1]) < 1.2):
                run.append(spot)
                continue
            if len(run) * 0.5 > 2.6 * height:
                planted += self.length(np.array(run), kind + base, height)
            elif len(run) > 2:
                planted += self.clump(run, height)
            run = [spot] if spot is not None else []
        return planted

    def clump(self, run, height):
        """A clipped hedge hardly longer than high would look like a crate. Laurels grow there side by side."""
        line = shapely.LineString(run)
        count = max(1, round(line.length / (0.72 * height)))
        for k in range(count):
            spot = line.interpolate((k + 0.5) / count, normalized=True).coords[0]
            self.put(("LaurelA", "LaurelB")[k % 2], *spot, height * self.rng.uniform(0.82, 1.08), self.rng.uniform(0.85, 1.15))
        return line.length

    def length(self, run, name, height):
        line = shapely.LineString(run).simplify(0.18)
        tall = height / self.sizes[name + "A"][0]
        count = max(1, round(line.length / (models.LENGTH * tall)))
        marks = np.array([line.interpolate(k / count, normalized=True).coords[0] for k in range(count + 1)])
        feet = self.plot.ground.at(*marks.T)
        shade, hue = self.rng.normal(0.5, 0.06), self.rng.uniform(0.3, 0.7)
        for k in range(count):
            a, b = marks[k], marks[k + 1]
            span = np.linalg.norm(b - a)
            if span < 0.4:
                continue
            climb, heading = (feet[k + 1] - feet[k]) / span, np.arctan2(-(b - a)[1], (b - a)[0])
            if self.rng.random() < 0.5:
                climb, heading = -climb, heading + np.pi
            # A plant is a little longer than its share of the line, so that no light falls through the joint.
            wide = np.clip((span + 0.12) / (models.LENGTH * tall), 0.80, 1.26)
            self.put(name + "AB"[(k * 7 + int(a[0])) % 2], *(a + b) / 2, height * self.rng.uniform(0.985, 1.015), wide, heading,
                     shade + self.rng.normal(0, 0.02), hue + self.rng.normal(0, 0.04), climb, float((feet[k] + feet[k + 1]) / 2 - 0.04))
        return line.length

    def beds(self):
        for n, line in enumerate(kitchen.BEDS):
            for k, (middle, way, span) in enumerate(kitchen.lengths(line)):
                name = ("BedSalad", "BedBeans", "BedMixed", "BedCabbage")[(n * 3 + k) % 4]
                height, _ = self.sizes[name]
                heading = np.arctan2(-way[1], way[0]) + (np.pi if self.rng.random() < 0.5 else 0)
                ends = [middle - way * span / 2, middle + way * span / 2]
                feet = self.plot.ground.at(*np.array(ends).T)
                climb = (feet[1] - feet[0]) / span * (1 if abs(np.cos(heading) - way[0]) < 0.1 else -1)
                self.put(name, *middle, height * self.rng.uniform(0.92, 1.05), np.clip(span / 2.4, 0.8, 1.2), heading, climb=climb, foot=float(feet.mean()) + 0.06)

    def tree(self, found, planted):
        spot = self.plot.free(found["place"], 0.45, 0.3)
        if spot is None:
            return False
        beside = [name for x, z, name in planted if np.hypot(x - spot[0], z - spot[1]) < 14]
        name, wide = single(found, self.sizes, beside, self.rng)
        luma = float(np.mean(found["colour"]))
        light = 0.5 + 0.9 * (luma - 0.33)
        self.put(name, *spot, found["height"], wide, light=light + self.rng.normal(0, 0.05))
        planted.append((*spot, name))
        # A crown far broader than any tree of its height is a group that has grown together.
        if found["height"] > 9 and fits(name, found, self.sizes) > 1.32:
            turn = self.rng.uniform(0, 2 * np.pi)
            for k in range(2):
                a = turn + k * self.rng.uniform(1.7, 2.6)
                near = self.plot.free(spot + np.array([np.cos(a), np.sin(a)]) * found["radius"] * 0.62, 0.8, 0.5)
                if near is not None:
                    part = found | dict(height=found["height"] * self.rng.uniform(0.66, 0.90), radius=found["radius"] * 0.62)
                    name, wide = single(part, self.sizes, [name], self.rng)
                    self.put(name, *near, part["height"], wide, light=light + self.rng.normal(0, 0.05))
                    self.joined += 1
        return True

    def shrub(self, found):
        spot = self.plot.free(found["place"], 0.40, 0.3)
        if spot is None:
            return False
        house = self.plot.houses.distance(shapely.Point(spot))
        name, wide = bush(found, self.sizes, house, self.rng)
        self.put(name, *spot, found["height"], wide, light=0.5 + self.rng.normal(0, 0.07))
        return True


def lawns(plot):
    """Crowns shade a lawn, but no litter and no ferns gather under them. The alpha of the map marks what is
    tended, and lower still what is mown."""
    file, spacing = ROOT / "Assets/Lake/Cover.png", 2.0
    cover = np.array(Image.open(file).convert("RGBA"))
    size = len(cover)
    middle = (np.arange(size) - size / 2 + 0.5) * spacing
    garden = plot.inside(*np.meshgrid(middle, middle))
    j, i = np.nonzero(garden)
    # Nobody mows a steep bank. It stays as wild as the shore.
    steep = np.linalg.norm(plot.ground.slope(middle[i], middle[j], 2.0), axis=1)
    garden[j, i] = (steep < MOWABLE) & (plot.ground.at(middle[i], middle[j]) > 0.9)
    garden = ndimage.binary_opening(garden)
    j, i = np.nonzero(garden)
    shade = np.zeros((size, size), np.float32)
    shade[j, i] = plot.green(middle[i], middle[j], 1) > 2.5
    shade = ndimage.gaussian_filter(shade, 0.6)
    cover[garden, 0] = np.round(shade[garden] * LAWN_SHADE * 255)
    cover[garden, 2] = 0
    lawn = garden & shapely.contains_xy(plot.houses.buffer(LAWN), *np.meshgrid(middle, middle))
    cover[..., 3] = np.where(lawn, 224, np.where(garden, 240, 255))
    Image.fromarray(cover).save(file)


def main():
    plot = Plot()
    found = json.loads(lidar.FOUND.read_text())
    old = np.fromfile(OUT / "Plants.bin", RECORD)
    x, _, z = old["place"].T
    inside = plot.inside(x, z)
    bank = np.isin(old["spare"][:, 0], (1, 2)) & (old["kind"] < FIRST)
    # Bank trees stay where the lidar saw something grow.
    bare = np.zeros(len(old), bool)
    bare[inside] = plot.green(x[inside], z[inside], 5) < 1.0
    # Under tall trees the lidar sees nothing. What the forest guessed there stays, away from the walls.
    under = np.zeros(len(old), bool)
    under[inside] = (plot.green(x[inside], z[inside], 1) > np.maximum(6, old["height"][inside] + 2)) & (old["height"][inside] < 5) & (
        shapely.distance(plot.houses, shapely.points(x[inside], z[inside])) > 6)
    keep = (old["kind"] < FIRST) & (~inside | (bank & ~bare) | under)
    stays = old[keep]
    share = np.array([next((v for name, v in WIDE.items() if kind.startswith(name)), 0.4) for kind in KIND] + [0.6] * 24)
    around = cKDTree(stays["place"][:, [0, 2]])

    planting = Planting(plot)
    metres = dict(found=0.0, planted=0.0)
    for row in found["hedges"]:
        line = shapely.LineString(row["line"])
        if plot.inside(*line.interpolate(0.5, normalized=True).coords[0]):
            metres["found"] += line.length
            metres["planted"] += planting.hedge(row)
    planting.beds()
    count, planted = dict(trees=[0, 0], shrubs=[0, 0]), []
    for kind, draw in (("trees", lambda r: planting.tree(r, planted)), ("shrubs", planting.shrub)):
        for row in sorted(found[kind], key=lambda r: -r["height"]):
            if not plot.inside(*row["place"]):
                continue
            count[kind][0] += 1
            # A tree of the bank may already stand for this crown.
            near = around.query_ball_point(row["place"], 4.0)
            taken = any(np.hypot(*(stays["place"][i][[0, 2]] - row["place"])) < 0.5 * stays["height"][i] * share[stays["kind"][i]] + 0.3 for i in near)
            count[kind][1] += taken or draw(row)
    new = np.array(planting.rows, RECORD)
    tile = np.floor(new["place"][:, [0, 2]] / 24).astype(int)
    new = new[np.lexsort((new["kind"], tile[:, 1], tile[:, 0]))]
    np.concatenate([stays, new]).tofile(OUT / "Plants.bin")
    drops = np.fromfile(OUT / "Drips.bin", "<f4").reshape(-1, 4)
    drops[:, 3] = (np.cumsum(keep) - 1)[drops[:, 3].astype(int)]
    drops.tofile(OUT / "Drips.bin")
    lawns(plot)
    print("taken out", int((~keep).sum()), "planted", len(new), "joined crowns", planting.joined, "hedge metres", {k: round(v) for k, v in metres.items()}, "found and planted", count)
    print(dict(sorted(planting.tally.items())))


if __name__ == "__main__":
    main()
