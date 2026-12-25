"""A tree as a game mesh, and how much sun and sky reaches each leaf of it.

Vertex, 28 bytes: position, octahedral normal, UV as half floats, then openness, layer, sway and hue as bytes, then
how the view out of the crown changes with direction (x, y, z) and its mean, as bytes.
"""

import json
import struct
from pathlib import Path

import numpy as np
from scipy import ndimage

from bark import trunk_height

OUT = Path(__file__).resolve().parents[2] / "Assets/Forest"
SPRUCE, BEECH, MAPLE, HAZEL, ASH, WILLOW, ALDER, FIR, LARCH, LIME, WHITEBEAM, YEW = range(12)
# Each spray has a single twig of it, painted for close by, this many layers on.
CLOSE = 12
SPRUCE_BARK, BEECH_BARK, MAPLE_BARK, FIR_BARK, ASH_BARK, WILLOW_BARK, HAZEL_BARK, ALDER_BARK, SNAG = range(36, 45)
BLADE = 45
BLADE_ROWS = (ALDER, BEECH, HAZEL, ASH)
# Art/Gardens/leaf_maps.py paints these. Apple has two twigs. The last three hold four pictures each.
GARDEN = 46
APPLE, LAUREL, THUJA, HYDRANGEA, BLOOM, KITCHEN, FLOWER = GARDEN, *range(GARDEN + 2, GARDEN + 8)
# Width in metres, U limits enclosing both twig maps, and the covered fractions
# reported for each by leaves.py. Trim empty margins without stretching the leaves.
TWIG = {
    SPRUCE: (0.42, 0.06, 0.89, (0.17, 0.15)), BEECH: (0.30, 0.29, 0.75, (0.12, 0.12)),
    MAPLE: (0.40, 0.21, 0.75, (0.14, 0.20)), HAZEL: (0.33, 0.28, 0.74, (0.20, 0.17)),
    ASH: (0.46, 0.16, 1.00, (0.18, 0.18)), WILLOW: (0.38, 0.28, 0.75, (0.07, 0.07)),
    ALDER: (0.33, 0.28, 0.73, (0.11, 0.10)), FIR: (0.37, 0.01, 0.90, (0.20, 0.29)),
    LARCH: (0.34, 0.07, 0.88, (0.22, 0.20)), LIME: (0.36, 0.25, 0.73, (0.15, 0.13)),
    WHITEBEAM: (0.33, 0.32, 0.76, (0.10, 0.10)), YEW: (0.30, 0.13, 0.98, (0.26, 0.31)),
    APPLE: (0.36, 0.20, 0.80, (0.20, 0.20)), LAUREL: (0.34, 0.15, 0.85, (0.25, 0.25)), THUJA: (0.30, 0.21, 0.71, (0.17, 0.17)),
    HYDRANGEA: (0.36, 0.10, 0.90, (0.30, 0.30)),
}
UP = np.array([0.0, 1.0, 0.0])
RECORD = [("p", "<f4", 3), ("n", "<i2", 2), ("t", "<f2", 2), ("g", "u1", 4), ("s", "u1", 4)]


def twig_layer(layer, variant):
    """Where the close twigs of a spray are. The garden has two of apple and one of each other plant."""
    if layer < GARDEN:
        return layer + variant * CLOSE
    return layer + (variant - 1 if layer == APPLE else 0)


def unit(v):
    return v / max(1e-9, np.linalg.norm(v))


def ways_out(count=40):
    """Directions spread evenly over the sphere."""
    k = np.arange(count) + 0.5
    y, a = 1 - 2 * k / count, k * np.pi * (1 + 5**0.5)
    r = np.sqrt(1 - y * y)
    return np.stack([r * np.cos(a), y, r * np.sin(a)], 1)


class Crown:
    """Leaf area per cubic metre, for visibility along rays through individual sprays."""

    def __init__(self, middles, areas, cell):
        self.cell = cell
        self.low = middles.min(0) - 4 * cell
        shape = np.ceil((middles.max(0) - self.low) / cell).astype(int) + 5
        self.leaf = np.zeros(shape, np.float32)
        np.add.at(self.leaf, tuple(((middles - self.low) / cell).astype(int).T), areas)
        self.leaf = ndimage.gaussian_filter(self.leaf / cell**3, 0.6)

    def sample(self, grid, spots):
        return ndimage.map_coordinates(grid, ((spots - self.low) / self.cell - 0.5).T, order=1, mode="constant")

    def view(self, spots):
        """Share of light that gets in, fitted as mean + slope . direction."""
        # Several vertices share a patch of the same twig.
        cell = self.cell * 0.65
        indices = np.rint((spots - self.low) / cell).astype(int)
        shape = tuple(indices.max(0) - indices.min(0) + 1)
        key = np.ravel_multi_index((indices - indices.min(0)).T, shape)
        _, first, lookup = np.unique(key, return_index=True, return_inverse=True)
        spots = self.low + indices[first] * cell
        ways = ways_out()
        seen = np.zeros((len(spots), len(ways)), np.float32)
        reach = np.linalg.norm(np.array(self.leaf.shape) * self.cell)
        for i, way in enumerate(ways):
            deep, at, step = np.zeros(len(spots), np.float32), 0.9 * self.cell, self.cell
            while at < reach:
                deep += self.sample(self.leaf, spots + way * at) * step
                at += step
                step *= 1.12
            seen[:, i] = np.exp(-0.78 * deep)
        return seen.mean(1)[lookup], (seen @ ways * 3 / len(ways))[lookup]


class Mesh:
    def __init__(self, fine):
        self.fine = fine
        self.place, self.normal, self.uv, self.tag, self.faces = [], [], [], [], []
        self.middles, self.areas = [], []
        self.count = 0
        self.group = 0
        self.groups = []
        self.soil = False

    def add(self, place, normal, uv, tag, faces):
        self.place.append(np.asarray(place, np.float32))
        self.normal.append(np.asarray(normal, np.float32))
        self.uv.append(np.asarray(uv, np.float32))
        self.tag.append(np.asarray(tag, np.float32))
        self.faces.append(np.asarray(faces, np.uint32) + self.count)
        self.groups.append(0 if SPRUCE_BARK <= tag[0][1] <= SNAG else self.group)
        self.count += len(place)

    def tube(self, spots, radii, sides, layer, sway=0.0, turns=1):
        spots = np.asarray(spots, float)
        relief = self.fine and sides >= 14 and np.max(radii) > 0.09
        if relief:
            # More rings near the root flare and the first forks, where the paddler can approach the trunk.
            run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(spots, axis=0), axis=1))])
            at = np.unique(np.concatenate([run, np.arange(0, min(5., run[-1]), 0.045)]))
            radii = np.interp(at, run, radii)
            spots = np.stack([np.interp(at, run, v) for v in spots.T], 1)
            sides = max(sides, 48)
        n = len(spots)
        ways = np.gradient(spots, axis=0)
        ways /= np.linalg.norm(ways, axis=1, keepdims=True) + 1e-9
        side = np.cross(ways, [0.31, 0.1, 0.94])
        side /= np.linalg.norm(side, axis=1, keepdims=True) + 1e-9
        other = np.cross(ways, side)
        a = np.linspace(0, 2 * np.pi, sides + 1)
        ring = side[:, None] * np.cos(a)[None, :, None] + other[:, None] * np.sin(a)[None, :, None]
        # Flutes at the foot follow the grain up the trunk and die away at the first forks.
        r = np.asarray(radii)[:, None]
        bulge = 0.13 * np.cos(5 * a + spots[:, 1:2] * 0.28) + 0.06 * np.cos(9 * a)
        bulge *= np.exp(-np.maximum(spots[:, 1:2], 0) * 0.95) * np.clip((r - 0.04) * 10, 0, 1)
        place = spots[:, None] + ring * (r * (1 + bulge))[:, :, None]
        run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(spots, axis=0), axis=1))])
        # Keep the grain at about the same scale on a twig and the trunk. A whole turn closes the seam.
        span = np.clip(2 * np.pi * np.max(radii) / turns, 0.18, 1.65)
        uv = np.stack(np.broadcast_arrays(np.linspace(0, turns, sides + 1)[None], run[:, None] / span), -1)
        uv += np.mod(spots[0, [0, 2]] * [1.18, 2.61], 1)
        if relief and layer != BEECH_BARK:
            field = trunk_height(layer - SPRUCE_BARK)
            coords = np.moveaxis(uv[..., ::-1], -1, 0) * field.shape[0] - 0.5
            height = ndimage.map_coordinates(field, coords, order=1, mode="grid-wrap")
            place += ring * (height * np.minimum(0.0035, r * 0.02))[..., None]
        tag = np.zeros((n, sides + 1, 4))
        tag[..., 1] = layer
        tag[..., 2] = np.linspace(sway * 0.3, sway, n)[:, None]
        i, j = np.meshgrid(np.arange(n - 1), np.arange(sides), indexing="ij")
        q = (i * (sides + 1) + j).ravel()
        faces = np.stack([q, q + 1, q + sides + 1, q + 1, q + sides + 2, q + sides + 1], 1)
        # Keep the cut ends closed when seen against the sky. The starting ring is
        # embedded in another limb or in the soil.
        end = (n - 1) * (sides + 1)
        cap = [[end, end + i, end + i + 1] for i in range(1, sides - 1)]
        faces = np.concatenate([faces.reshape(-1, 3), cap])
        self.add(place.reshape(-1, 3), ring.reshape(-1, 3), uv.reshape(-1, 2), tag.reshape(-1, 4), faces)

    def roots(self, rng, foot, radius, bark, level):
        """Taper each buttress into a crooked root. The last rings follow the slope in placeLeaf."""
        if level < 2 and not self.soil:
            self.root_bed(bark)
            self.soil = True
        count = rng.integers(3, 7)
        for a in np.arange(count) * (2 * np.pi / count) + rng.uniform(-.31, .31, count):
            out = np.array([np.cos(a), 0, np.sin(a)])
            side = np.cross(out, UP)
            length = np.clip(radius * rng.uniform(4., 8.), .28, 1.35)
            bend = side * rng.uniform(-.22, .22) * length
            t = np.linspace(0, 1, [12, 8, 5, 3][level])[:, None]
            fall = radius * (2.4 * (1 - t)**4 + .32) - (.22 + radius) * t**3
            path = foot + t * length * out + (4 * t * (1 - t)) * bend + fall * UP
            widths = radius * np.interp(t[:, 0], [0, .18, .44, .8, 1], [.56, .64, .37, .16, .035])
            sides = [10, 7, 5, 3][level]
            self.tube(path, widths, sides, bark)
            # The unused wood hue stores how far this root has left the trunk.
            self.tag[-1][:, 3] = np.repeat(np.minimum(.49, t[:, 0] * 1.5), sides + 1)

    def root_bed(self, bark):
        """One patch per tree, even for a coppice. The renderer fits it to the ground in metres."""
        x, z = np.mgrid[-6:7, -6:7].reshape(2, -1) / 6
        points = np.stack([x, np.zeros_like(x), z], 1)
        # A wood hue above .5 marks litter. The outer ring sinks under the soil.
        tags = np.tile([0, bark, 0, 1], (len(x), 1))
        cells = np.arange(len(x)).reshape(13, 13)[:-1, :-1].ravel()
        cells = cells[np.hypot(x[cells] + 1 / 12, z[cells] + 1 / 12) < 1]
        faces = (cells[:, None] + [0, 1, 13, 13, 1, 14]).reshape(-1, 3)
        self.add(points, np.tile(UP, (len(x), 1)), points[:, ::2], tags, faces)

    def spray(self, root, way, flat, length, width, layer, droop, hue):
        """A bent card: root at the bottom middle, `flat` the direction its upper side looks."""
        way = unit(way)
        across = unit(np.cross(way, flat))
        flat = unit(np.cross(across, way))
        place, uv, normal = [], [], []
        # Every other spray shows the map mirrored, so that neighbours differ in outline.
        turned = 1 if self.count // 4 % 2 else -1
        for t in (0., 1.):
            middle = root + way * length * t - UP * droop * length * t * t
            face = unit(flat + way * droop * t * 1.4)
            for s in (-0.5, 0.5):
                place.append(middle + across * s * width)
                normal.append(face)
                uv.append([s * turned + 0.5, 1 - t])
        faces = [[0, 1, 2], [1, 3, 2]]
        self.middles.append(root + way * length * 0.5)
        self.areas.append(length * width * 0.5)
        self.add(place, normal, uv, np.tile([0, layer, 1.0, hue], (len(place), 1)), faces)

    def twig(self, root, way, flat, scale, layer, droop, fold, hue, variant=None):
        """A single twig as two wings that fold along the stem and sink towards the tip."""
        span, left, right, coverage = TWIG[layer]
        if variant is None:
            variant = 1 + (self.count // 6) % 2
        self.folded(root, way, flat, span * scale, left, right, droop, fold, twig_layer(layer, variant),
                    hue, coverage[variant - 1])

    def flat_twig(self, root, way, flat, scale, layer, droop, hue, variant):
        """The same twig as a single flat card, for a few steps away."""
        span, left, right, coverage = TWIG[layer]
        span *= scale
        way = unit(way)
        across = unit(np.cross(way, flat))
        flat = unit(np.cross(across, way))
        tip = root + (way - (flat * 0.35 + UP * 0.65) * droop) * span
        place, normal, uv = [], [], []
        for spot, v, turn in ((root, 1, 0.), (tip, 0, droop * 1.4)):
            for u in (left, right):
                place.append(spot + across * (u - 0.5) * span)
                normal.append(unit(flat + way * turn))
                uv.append([u, v])
        self.middles.append((root + tip) / 2)
        self.areas.append(span * span * coverage[variant - 1])
        self.add(place, normal, uv, np.tile([0, twig_layer(layer, variant), 1.0, hue], (4, 1)), [[0, 1, 2], [1, 3, 2]])

    def blade(self, root, way, face, span, layer, hue, column):
        self.folded(root, way, face, span, 0., 1., .24, .17, BLADE, hue, .27)
        self.uv[-1] = (self.uv[-1] * .98 + .01 + [column, BLADE_ROWS.index(layer)]) * .25

    def folded(self, root, way, flat, span, left, right, droop, fold, layer, hue, coverage):
        way = unit(way)
        across = unit(np.cross(way, flat))
        flat = unit(np.cross(across, way))
        t = np.array([0.0, 1.0])
        stem = root + np.outer(t, way) * span + np.outer(t * t, flat * -0.35 - UP * 0.65) * droop * span
        face = flat + np.outer(t * droop, way) * 1.4
        place, normal, uv = [], [], []
        for u in (left, 0.5, right):
            s = u - 0.5
            place.append(stem + (across * s - flat * abs(s) * fold) * span)
            normal.append(face + across * np.sign(s) * fold)
            uv.append(np.stack([np.full(2, u), 1 - t], 1))
        faces = [[c * 2 + a, c * 2 + b, c * 2 + d] for c in range(2) for a, b, d in ((0, 2, 1), (2, 3, 1))]
        normal = np.concatenate(normal)
        self.middles.append(stem.mean(0))
        self.areas.append(span * span * coverage)
        self.add(np.concatenate(place), normal / np.linalg.norm(normal, axis=1, keepdims=True), np.concatenate(uv),
                 np.tile([0, layer, 1.0, hue], (6, 1)), faces)

    def finish(self, name, height, clump, crown=None):
        """Only the finest model casts local shade. Every level looks up light in that same volume."""
        groups = np.asarray(self.groups)
        order = np.argsort(groups, kind="stable")
        sizes = np.array([len(p) for p in self.place])
        old = sizes.cumsum() - sizes
        starts = sizes[order].cumsum() - sizes[order]
        faces = np.concatenate([self.faces[i] - np.uint32(old[i]) + np.uint32(start)
                                for i, start in zip(order, starts)])
        wood = sum(len(self.faces[i]) for i in order if groups[i] == 0) * 3
        def sorted_values(values):
            return np.concatenate([values[i] for i in order])
        place, normal, uv, tag = map(sorted_values, [self.place, self.normal, self.uv, self.tag])
        # Lidar measures the highest tip, including the leaves beyond the last fork.
        scale = height / place[:, 1].max()
        place[:, 1] *= scale
        normal[:, 1] /= scale
        if crown is None:
            if self.middles:
                crown = Crown(np.array(self.middles) * [1, scale, 1], np.array(self.areas), np.clip(clump * 0.21, 0.12, 0.22))
            else:
                crown = Crown(np.array([[0, 0, 0]]), np.array([0]), clump)
        mean, slope = crown.view(place)
        normal /= np.linalg.norm(normal, axis=1, keepdims=True) + 1e-9
        n = normal / np.maximum(np.abs(normal).sum(1, keepdims=True), 1e-9)
        flat = np.where(n[:, 2:3] >= 0, n[:, :2], (1 - np.abs(n[:, 1::-1])) * np.where(n[:, :2] >= 0, 1, -1))
        byte = lambda v: np.round(np.clip(v, 0, 1) * 255)
        table = np.zeros(len(place), RECORD)
        table["p"], table["n"], table["t"] = place, np.round(flat * 32767), uv
        table["g"] = np.stack([byte(mean + slope[:, 1] * 0.6), tag[:, 1], byte(tag[:, 2]), byte(tag[:, 3])], 1)
        table["s"] = np.concatenate([byte(slope * 0.25 + 0.5), byte(mean)[:, None]], 1)
        counts = np.bincount(groups, weights=sizes, minlength=self.group + 1).astype(int)
        bounds = []
        for start, count in zip((np.cumsum(counts) - counts)[1:], counts[1:]):
            spots = place[start:start + count]
            middle = (spots.min(0) + spots.max(0)) / 2
            reach = np.linalg.norm(spots - middle, axis=1).max()
            bounds.append([*(np.round(middle, 3).tolist()), round(float(reach) + 0.002, 3)])
        head = json.dumps(dict(vertices=len(table), indices=faces.size, height=height, bottom=float(place[:, 1].min()),
                               wood=wood,
                               clusters=counts[1:].tolist(), bounds=bounds,
                               radius=float(np.hypot(place[:, 0], place[:, 2]).max()))).encode()
        head += b" " * (-(8 + len(head)) % 16)
        with (OUT / name).open("wb") as sink:
            sink.write(b"ATRE" + struct.pack("<I", len(head)) + head + table.tobytes() + faces.tobytes())
        print(name, len(faces), "triangles, open", round(float(mean.mean()), 2), flush=True)
        return crown
