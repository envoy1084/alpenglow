"""Decide what grows where: the lidar's trees, those it could not tell apart, the understorey and the bank.

Run Art/Lake/bake.py, falls.py and place everything that is built first. Writes Assets/Forest/Plants.bin, 24 bytes a plant: x, y, z, height as floats, then kind,
heading, hue, brightness, how far up neighbours close it in, width and two spare bytes. Also Assets/Forest/Canopy.png:
canopy height over the whole basin, 6 m a texel, 40 m at white.
"""

import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.spatial import cKDTree

sys.path[:0] = [str(Path(__file__).resolve().parents[1] / folder) for folder in ("Lake", "Shore")]
import bake  # noqa: E402
import survey  # noqa: E402
from scatter import Bank  # noqa: E402

import clearings  # noqa: E402
import grow  # noqa: E402
import shelves  # noqa: E402

OUT = grow.OUT
KIND = {name: i for i, name in enumerate(grow.KINDS)}
# Crown radius over height, as grown.
WIDE = {"Spruce": 0.16, "Beech": 0.24, "Maple": 0.27, "Ash": 0.23, "Fir": 0.16, "Larch": 0.17,
        "Willow": 0.43, "Alder": 0.31, "Snag": 0.12, "Lime": 0.22, "Whitebeam": 0.25, "Yew": 0.36}
# Past the grove the canopy is part of the ground. Separate trees stand in it out to here.
REACH = 4600.0
# The Giessbach is visited up close, so the wood around it is as thick as at home, and the ground as finely drawn.
FALLS, FALLS_WOOD, FALLS_FINE = (3650.0, -2050.0), 900.0, 480.0
# So are the woods above Bönigen, where one of the outings starts.
TOWN, TOWN_WOOD = (-5650.0, 3300.0), 1300.0
# The south shore from Bönigen to the Giessbach, and the line down the middle of the lake: x, z.
WEST, EAST = -6300.0, 4160.0
MIDDLE = np.array([(-6300, 2300), (-3000, 900), (0, -900), (2000, -2300), (4200, -3900)], float)
SPACING = 0.5
SIZE = int(2 * bake.GROVE / SPACING) + 200
RECORD = np.dtype([("place", "<f4", 3), ("height", "<f4"), ("kind", "u1"), ("heading", "u1"), ("hue", "u1"),
                   ("light", "u1"), ("closed", "u1"), ("wide", "u1"), ("spare", "u1", 2)])


def cell(x, spacing, size):
    return np.clip((x / spacing + size / 2).astype(int), 0, size - 1)


def south_of(x):
    return np.interp(x, *MIDDLE.T)


def noise(shape, sigma, rng):
    field = ndimage.gaussian_filter(rng.normal(size=shape).astype(np.float32), sigma)
    return field / field.std()


def pick(rng, count, choices):
    names, weights = zip(*choices.items())
    odds = np.array(weights) / sum(weights)
    return np.array([KIND[n] for n in names])[rng.choice(len(names), count, p=odds)]


def species(rng, conifer, height, wet, stand, altitude, edge=0.0):
    """`wet` is 1 at the lake. `stand` drifts slowly, so kinds gather in groups. At the `edge` of a wood trees keep their
    lower limbs."""
    n = len(height)
    beech = pick(rng, n, {"BeechA": 3, "BeechB": 3, "BeechC": 2})
    # The lower slopes have lime woods interspersed with beech and sycamore.
    # Ash is uncommon. A light-coloured crown in the survey need not be ash.
    high = np.clip((altitude - 380) / 450, 0, 1)
    maple = pick(rng, n, {"MapleA": 3, "MapleB": 2, "MapleC": 1, "MapleD": 1})
    lime = pick(rng, n, {"LimeA": 3, "LimeB": 3, "LimeC": 2, "LimeD": 1})
    mixed = np.where(rng.random(n) < (0.54 - 0.43 * high), lime, maple)
    broad = np.where(rng.random(n) < np.clip(0.39 + 0.22 * stand + 0.23 * wet, 0.14, 0.85), mixed, beech)
    skirted = pick(rng, n, {"BeechC": 12, "MapleB": 4, "LimeB": 4, "LimeC": 2})
    broad = np.where(rng.random(n) < edge, skirted, broad)
    ash = pick(rng, n, {"AshA": 3, "AshB": 2, "AshC": 2, "AshD": 1})
    broad = np.where(rng.random(n) < 0.015 * (1 - high), ash, broad)
    broad = np.where(height < 9, pick(rng, n, {"BeechYoung": 4, "HazelA": 2, "LimeD": 1}), broad)
    white = pick(rng, n, {"WhitebeamA": 2, "WhitebeamB": 2, "WhitebeamC": 2, "WhitebeamD": 1})
    broad = np.where((height < 15) & (rng.random(n) < 0.13 + edge * 0.15), white, broad)
    spruce = pick(rng, n, {"SpruceA": 3, "SpruceB": 3, "SpruceC": 2})
    spruce = np.where(rng.random(n) < edge, KIND["SpruceB"], spruce)
    spruce = np.where(height < 11, KIND["SpruceYoung"], spruce)
    fir = pick(rng, n, {"FirA": 3, "FirB": 3, "FirC": 2, "FirD": 2})
    larch = pick(rng, n, {"LarchA": 3, "LarchB": 3, "LarchC": 2, "LarchD": 2})
    spruce = np.where((height > 12) & (rng.random(n) < 0.16 + 0.26 * high), fir, spruce)
    spruce = np.where(rng.random(n) < 0.23 * high, larch, spruce)
    kind = np.where(conifer | (rng.random(n) < high * 0.75), spruce, broad)
    yew = pick(rng, n, {"YewA": 2, "YewB": 2, "YewC": 2, "YewD": 1})
    kind = np.where((height < 13) & (altitude < 550) & (rng.random(n) < 0.06), yew, kind)
    water = pick(rng, n, {"AlderA": 3, "AlderB": 2, "AlderC": 3, "AlderD": 2,
                           "WillowA": 2, "WillowB": 2, "WillowC": 2, "WillowD": 1})
    kind = np.where((height < 17) & (rng.random(n) < wet**2 * 0.72), water, kind)
    dead = (height > 13) & (rng.random(n) < 0.016)
    return np.where(dead, pick(rng, n, {"SnagA": 1, "SnagB": 1}), kind)


def record(rng, x, y, z, height, kind, closed, heading=None, light=None):
    out = np.zeros(len(x), RECORD)
    out["place"], out["height"], out["kind"] = np.stack([x, y, z], 1), height, kind
    byte = lambda v: np.round(np.clip(v, 0, 1) * 255).astype(np.uint8)
    out["heading"] = byte(rng.random(len(x)) if heading is None else (heading / (2 * np.pi)) % 1)
    out["hue"], out["closed"] = byte(rng.beta(2, 2, len(x))), byte(closed)
    out["light"] = byte(0.5 + rng.normal(0, 0.16, len(x)) if light is None else light)
    out["wide"] = byte(rng.beta(2.5, 2.5, len(x)))
    return out


class Grove:
    """Half-metre surveys around the origin."""

    def __init__(self):
        self.ground = bake.holes(survey.tiles("ground-fine", SIZE, SPACING)[0] - survey.LEVEL)
        surface = bake.holes(survey.tiles("surface", SIZE, SPACING)[0] - survey.LEVEL)
        self.canopy = ndimage.gaussian_filter(np.clip(surface - self.ground, 0, 50), 1.1)
        photo = np.stack([bake.holes(b) for b in survey.tiles("photo", SIZE, SPACING)], -1).astype(np.float32) / 255
        soft = np.stack([ndimage.uniform_filter(photo[..., k], 7) for k in range(3)], -1)
        self.green = soft[..., 1] - 0.5 * (soft[..., 0] + soft[..., 2]) > 0.004
        bed = survey.bed(SIZE, SPACING)
        plate = ndimage.binary_opening(np.abs(self.ground) < 0.30, iterations=6)
        self.lake = (~np.isnan(bed) & (bed < 0.1)) | plate
        self.shore = ndimage.distance_transform_edt(~self.lake) * SPACING
        self.mean = ndimage.uniform_filter(self.canopy, 41)
        x, z = bake.axes(SIZE, SPACING)
        self.inside = np.hypot(x, z) < bake.GROVE

    def at(self, grid, x, z):
        return grid[cell(z, SPACING, SIZE), cell(x, SPACING, SIZE)]

    def scatter(self, rng, mask, area):
        """One random spot per `area` square metres of the mask."""
        j, i = np.nonzero(mask & self.inside)
        take = rng.permutation(len(j))[: int(len(j) * SPACING**2 / area)]
        jitter = lambda v: ((v[take] + rng.random(len(take))) - SIZE / 2) * SPACING
        return jitter(i), jitter(j)


def crowns(rng, g, stand):
    """Every top the lidar saw, then more trees wherever the canopy is closed but no top was found."""
    seen = np.fromfile(OUT.parent / "Lake/Trees.bin", "<f4").reshape(-1, 8)
    x, z, height, conifer = seen[:, 0], seen[:, 2], seen[:, 3], seen[:, 4] > 0.5
    cx, cz = g.scatter(rng, (g.canopy > 5) & g.green & ~g.lake, 7)
    covered = np.zeros((SIZE // 2, SIZE // 2), bool)

    def stamp(x, z, radius):
        r = max(1, int(radius))
        j, i = int(z + SIZE / 4), int(x + SIZE / 4)
        covered[max(0, j - r) : j + r + 1, max(0, i - r) : i + r + 1] = True

    for a, b, h, c in zip(x, z, height, conifer):
        stamp(a, b, h * (0.10 if c else 0.15))
    added = []
    tall = g.at(ndimage.maximum_filter(g.canopy, 7), cx, cz)
    for k in range(len(cx)):
        if not covered[int(cz[k] + SIZE / 4), int(cx[k] + SIZE / 4)]:
            added.append(k)
            stamp(cx[k], cz[k], tall[k] * 0.12)
    near = np.array(added)
    # A new tree takes after the nearest one that was seen.
    kin = cKDTree(np.stack([x, z], 1)).query(np.stack([cx[near], cz[near]], 1))[1]
    ax, az = np.concatenate([x, cx[near]]), np.concatenate([z, cz[near]])
    high = np.concatenate([height, tall[near] * rng.uniform(0.82, 1.0, len(near))])
    cone = np.concatenate([conifer, np.where(rng.random(len(near)) < 0.75, conifer[kin], rng.random(len(near)) < 0.3)])
    # The survey takes a slim spruce among broad crowns for one of them. In photographs they stand out singly.
    lone = ~cone & (high > 15) & (g.at(g.shore, ax, az) > 12) & (rng.random(len(cone)) < 0.16)
    # A change in inferred species must not move a measured tip.
    cone |= lone
    wet = np.clip(1 - g.at(g.shore, ax, az) / 40, 0, 1)
    # Light reaches the foot of trees by the lake and wherever the canopy around them is broken.
    edge = np.clip(1.25 - g.at(g.shore, ax, az) / 45, 0, 1) + np.clip(1.1 - g.at(g.mean, ax, az) / (0.55 * high), 0, 0.8)
    kind = species(rng, cone, high, wet, g.at(stand, ax, az), g.at(g.ground, ax, az), np.clip(edge, 0.12, 0.95))
    print("seen", len(x), "added", len(near), flush=True)
    return record(rng, ax, g.at(g.ground, ax, az), az, high, kind, g.at(g.mean, ax, az) / high)


def understorey(rng, g):
    """Saplings and shrubs under the trees and at the wood's edge."""
    steep = np.hypot(*np.gradient(ndimage.gaussian_filter(g.ground, 2), SPACING))
    x, z = bake.axes(SIZE, SPACING)
    near = np.hypot(x + 60, z - 30) < 1100
    wood = ndimage.uniform_filter((g.canopy > 4).astype(np.float32), 13) > 0.45
    parts = []
    for mask, area, low, high, mix in [
        (wood & near & (steep < 1.9), 26, 1.4, 6.5,
         {"BeechYoung": 4, "HazelA": 2, "HazelB": 2, "HazelC": 2, "Thicket": 4, "SpruceYoung": 1.6}),
        ((g.canopy > 1.0) & (g.canopy < 5) & g.green, 14, None, None, {"HazelA": 3, "HazelB": 3, "Thicket": 2, "BeechYoung": 1}),
        # Slopes near the lake show their floor between the trunks.
        (wood & (g.shore < 26), 9, 0.9, 4.5, {"HazelA": 3, "HazelB": 4, "Thicket": 6, "BeechYoung": 2}),
    ]:
        px, pz = g.scatter(rng, mask & ~g.lake & (g.shore > 0.8), area)
        height = g.at(g.canopy, px, pz) * 1.15 if low is None else rng.beta(1.6, 3, len(px)) * (high - low) + low
        kind = pick(rng, len(px), mix)
        height = np.where(kind == KIND["Thicket"], np.minimum(height, rng.uniform(0.9, 2.2, len(px))), height)
        parts.append(record(rng, px, g.at(g.ground, px, pz), pz, height, kind, g.at(g.mean, px, pz) / 14))
        print("understorey", len(px), flush=True)
    return np.concatenate(parts)


def bank(rng, g):
    """Shrubs and small trees crowd to the light at the water's edge and lean out over it."""
    wood = ndimage.uniform_filter((g.canopy > 3).astype(np.float32), 25) > 0.30
    slope = np.gradient(ndimage.gaussian_filter(np.minimum(g.shore, 12), 5))
    # They stand in drifts, tall in one place and nearly missing in the next.
    drift = noise((SIZE, SIZE), 9, rng) + 0.7 * noise((SIZE, SIZE), 26, rng)
    parts = []
    for near, far, area, low, high, mix in [
        (0.1, 1.5, 4.8, 2.2, 7.5, {"Overhang": 3, "WillowD": 3, "WillowB": 2, "HazelA": 1, "AlderD": 2}),
        (0.1, 1.2, 1.9, 0.5, 1.9, {"Thicket": 6, "HazelB": 2}),
        (1.2, 4.5, 9.0, 5.0, 12.0, {"AlderB": 3, "AlderA": 2, "WillowA": 2, "WillowC": 1, "BeechYoung": 2}),
    ]:
        x, z = g.scatter(rng, wood & (g.shore > near) & (g.shore < far), area)
        full = g.at(drift, x, z) + rng.normal(0, 0.45, len(x))
        keep = full > (-1.6 if high < 2 else -0.7)
        x, z, full = x[keep], z[keep], full[keep]
        kind = pick(rng, len(x), mix)
        tall = np.clip(0.42 + 0.22 * full, 0.0, 1.0) * rng.uniform(0.6, 1.0, len(x))
        height = low + (high - low) * tall
        height = np.where(np.isin(kind, [KIND["HazelA"], KIND["HazelB"]]), np.minimum(height, 5.5), height)
        out = np.arctan2(g.at(slope[0], x, z), -g.at(slope[1], x, z)) + rng.normal(0, 0.5, len(x))
        plants = record(rng, x, g.at(g.ground, x, z) - 0.08, z, height, kind, np.full(len(x), 0.4), heading=out,
                        light=0.42 + rng.normal(0, 0.17, len(x)))
        plants["wide"] = rng.integers(20, 256, len(x))
        parts.append(plants)
        print("bank", len(x), flush=True)
    return np.concatenate(parts)


def lakeside(rng, basin):
    """What grows under the trees along the rest of the south shore, where only the coarse survey reaches."""
    x, z = bake.axes(basin.size, basin.spacing)
    wood = ndimage.uniform_filter((basin.canopy > 5).astype(np.float32), 3) > 0.3
    mask = wood & (np.hypot(x, z) > bake.GROVE - 20) & (x > WEST) & (x < EAST) & (z > south_of(x)) & (basin.ground > 0.4)
    parts = []
    for near, far, area, low, high, mix in [
        (0, 34, 7, 0.9, 5.5, {"HazelA": 3, "HazelB": 4, "Thicket": 6, "BeechYoung": 3}),
        (34, 150, 19, 1.2, 6.5, {"BeechYoung": 4, "HazelA": 2, "HazelB": 2, "Thicket": 4, "SpruceYoung": 1.6}),
    ]:
        j, i = np.nonzero(mask & (basin.shore > near) & (basin.shore <= far))
        take = rng.integers(0, len(j), int(len(j) * basin.spacing**2 / area))
        px, pz = [(v[take] + rng.random(len(take)) - basin.size / 2) * basin.spacing for v in (i, j)]
        kind = pick(rng, len(px), mix)
        height = rng.beta(1.6, 3, len(px)) * (high - low) + low
        height = np.where(kind == KIND["Thicket"], np.minimum(height, rng.uniform(0.9, 2.2, len(px))), height)
        parts.append(record(rng, px, basin.ground[j[take], i[take]], pz, height, kind, np.full(len(px), 0.6)))
        print("lakeside", len(px), flush=True)
    return np.concatenate(parts)


def falls_bank(ground):
    """On the half-metre survey, follow woody cover down to the lip in broken patches."""
    rng = np.random.default_rng(3650)
    heights = ground.falls
    low = (heights.grid > .15) & (heights.grid < 4.5)
    edge = ndimage.binary_dilation(heights.grid < 0, iterations=10) & low
    j, i = np.nonzero(edge)
    x, z = [(v + rng.random(len(v)) - heights.size / 2) * heights.spacing + c for v, c in zip((i, j), FALLS)]
    trees = np.fromfile(OUT.parent / "Lake/Falls.trees", "<f4").reshape(-1, 8)
    gap = cKDTree(trees[:, [0, 2]]).query(np.stack([x, z], 1))[0]
    drift = noise((heights.size // 4,) * 2, 3, rng)[j // 4, i // 4]
    keep = heights.covers(x, z) & (gap < 23) & (drift > -.35) & (rng.random(len(x)) < .075)
    x, z = x[keep], z[keep]
    kinds = pick(rng, len(x), {"Thicket": 5, "HazelA": 1, "HazelB": 3, "AlderD": 2})
    height = rng.uniform(.7, 1.9, len(x)) * np.where(kinds == KIND["Thicket"], 1, 1.65)
    return record(rng, x, heights.at(x, z), z, height, kinds, np.full(len(x), .34))


class Basin:
    """Six metre surveys of the whole basin."""

    size, spacing = 4096, 6.0

    def __init__(self):
        size, spacing = self.size, self.spacing
        self.ground = bake.holes(survey.tiles("ground", size, spacing)[0] - survey.LEVEL)
        surface = survey.tiles("surface-4m", size, spacing)[0] - survey.LEVEL
        self.canopy = np.clip(np.where(np.isnan(surface), 0, surface - self.ground), 0, 45)
        photo = np.stack([bake.holes(b) for b in survey.tiles("photo", size, spacing)], -1).astype(np.float32) / 255
        self.luma = ndimage.uniform_filter(photo @ np.array([0.21, 0.72, 0.07], np.float32), 3)
        green = photo[..., 1] - 0.5 * (photo[..., 0] + photo[..., 2])
        # Roofs stand as high as trees but are not green.
        self.canopy *= (ndimage.uniform_filter(green, 3) > 0.0) | bake.in_shade(*np.moveaxis(photo * 255, -1, 0))
        self.shore = ndimage.distance_transform_edt(self.ground > 0.3) * spacing

    def infill(self, rng, stand, odds):
        """Trees at random spots of the closed canopy, with where each stands: x, z, height, kind and grid cell."""
        size, spacing = self.size, self.spacing
        j, i = np.nonzero((self.canopy > 6) & (rng.random(self.canopy.shape) < odds))
        px = (i + rng.random(len(i)) - size / 2) * spacing
        pz = (j + rng.random(len(j)) - size / 2) * spacing
        high = self.canopy[j, i] * rng.uniform(.94, 1.15, len(i)) + 4
        dark = self.luma[j, i] + 0.05 * rng.normal(size=len(i)) < np.quantile(self.luma[self.canopy > 6], 0.22)
        # Slim spruces stand singly among the broad crowns and rise over them.
        lone = ~dark & (rng.random(len(i)) < 0.15)
        dark |= lone
        high = np.where(lone, high * rng.uniform(1.03, 1.16, len(i)), high)
        # Keep the tallest estimates within the same 50 m envelope as the measured crowns.
        high = np.where(high > 36, 36 + 14 * np.tanh((high - 36) / 14), high)
        drift = stand[(j // 2) % len(stand), (i // 2) % len(stand)]
        kind = species(rng, dark, np.maximum(high, 12), np.zeros(len(i)), drift, self.ground[j, i])
        return px, pz, high, kind, j, i


def town(rng, stand, basin):
    """The woods and gardens round Bönigen, thinner up the slope."""
    x, z = bake.axes(basin.size, basin.spacing)
    away = np.hypot(x - TOWN[0], z - TOWN[1])
    # The rest of the basin has its trees from `beyond`.
    odds = np.interp(away, [0, TOWN_WOOD, 2600, 3300], [0.62, 0.5, 0.22, 0]) * (np.hypot(x, z) > REACH)
    parts = []
    for _ in range(3):
        px, pz, high, kind, j, i = basin.infill(rng, stand, odds)
        keep = basin.ground[j, i] > .4
        slope = np.where(high > 14, 3, 1)
        parts.append(record(rng, px, basin.ground[j, i] - slope * .4, pz, high, kind, np.full(len(i), 0.6))[keep])
    parts = np.concatenate(parts)
    print("town", len(parts), flush=True)
    return parts


def beyond(rng, stand, basin):
    """Trees that stand out of the canopy surface past the grove, thinner with distance."""
    size, spacing, ground, canopy = basin.size, basin.spacing, basin.ground, basin.canopy
    Image.fromarray(np.round(np.clip(canopy / 40, 0, 1) * 255).astype(np.uint8)).save(OUT / "Canopy.png")
    x, z = bake.axes(size, spacing)
    there = np.hypot(x - FALLS[0], z - FALLS[1])
    reach = np.minimum(np.hypot(x, z), bake.GROVE + np.maximum(0, there - FALLS_WOOD))
    reach[np.hypot(x, z) < bake.GROVE] = 0
    odds = np.interp(reach, [bake.GROVE - 60, bake.GROVE, 2400, REACH], [0, 0.95, 0.62, 0.22]) * (reach < REACH)
    # Keep measured trees by the falls. The six metre grid only fills the gaps there.
    seen = np.fromfile(OUT.parent / "Lake/Falls.trees", "<f4").reshape(-1, 8)
    seen = seen[seen[:, 1] > 0.12]
    fx, fy, fz, fh, fc = seen[:, :5].T
    wet = np.clip(1 - fy / 12, 0, 1)
    kind = species(rng, fc > 0.5, fh, wet, rng.normal(size=len(fh)), fy)
    parts = [record(rng, fx, fy, fz, fh, kind, np.full(len(fx), 0.62))]
    gap = np.ones_like(odds, bool)
    gap[cell(fz, spacing, size), cell(fx, spacing, size)] = False
    odds[~gap & (there < FALLS_FINE)] = 0
    # Crowns hang out over the lake, so the canopy survey finds trees where there is only water below.
    # Read the same carved ravine as the game for the roots of infill trees.
    raw = (OUT.parent / "Lake/Falls.height").read_bytes()
    n, step, low, span = struct.unpack_from("<Ifff", raw, 4)
    ravine = np.frombuffer(raw, "<u2", offset=20).reshape(n, n) / 65535 * span + low
    for _ in range(3):
        px, pz, high, kind, j, i = basin.infill(rng, stand, odds * 0.5)
        fine = there[j, i] < FALLS_FINE
        foot = ground[j, i] - 3
        coords = np.stack([pz[fine] - FALLS[1], px[fine] - FALLS[0]]) / step + n / 2 - .5
        foot[fine] = ndimage.map_coordinates(ravine, coords, order=1)
        keep = np.where(fine, foot > .06, ground[j, i] > .4)
        parts.append(record(rng, px, foot, pz, high, kind, np.full(len(i), 0.7))[keep])
    parts = np.concatenate(parts)
    print("beyond", len(parts), flush=True)
    return parts


def rooted(plants, ground):
    """Stands every tree on the ground the game draws, deep enough that no root shows on the lower side. Where that
    ground is under the lake nothing grows. Those by the water are seated in bank.py."""
    x, _, z = plants["place"].T.astype(float)
    foot, steep = ground.at(x, z), np.linalg.norm(ground.slope(x, z), axis=1)
    free = plants["spare"][:, 0] == 0
    sunk = 0.04 + np.minimum(steep, 2.5) * plants["height"] * 0.022
    out = plants.copy()
    out["place"][free, 1] = (foot - sunk)[free]
    keep = (foot > 0.08) | ~free
    print("in the lake", int((~keep).sum()), flush=True)
    return out[keep]


def in_tiles(plants):
    """Neighbouring threads in findPlants should see the same hillside and take the same path."""
    tile = np.floor(plants["place"][:, [0, 2]] / 32).astype(int)
    return plants[np.argsort(tile[:, 0] * 1024 + tile[:, 1], kind="stable")]


def main():
    rng = np.random.default_rng(1084)
    grove = Grove()
    stand = noise((SIZE, SIZE), 70, rng)
    basin = Basin()
    wood = [crowns(rng, grove, stand), understorey(rng, grove), bank(rng, grove), beyond(rng, stand, basin), town(rng, stand, basin)]
    wood.append(lakeside(np.random.default_rng(2330), basin))
    del grove, basin
    ground = Bank()
    wood.append(falls_bank(ground))
    plants = shelves.on_soil(np.concatenate(wood), ground)
    plants = clearings.clear(plants, WIDE, 9000)
    plants = in_tiles(rooted(plants, ground))
    shelves.snags(plants)
    plants.tofile(OUT / "Plants.bin")
    print("Plants.bin", len(plants), "plants", {n: int((plants["kind"] == k).sum()) for n, k in KIND.items()})


if __name__ == "__main__":
    sys.exit(main())
