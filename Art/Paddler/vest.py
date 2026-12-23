"""The buoyancy vest: foam panels laid round the trunk, pockets, webbing and buckles.

Panels are drawn flat, as (metres round the trunk from the breastbone, height), then wrapped and puffed up.
"""

import numpy as np
from hands import unit
from scipy.ndimage import gaussian_filter, maximum_filter1d
from shapes import Piece, block, distance, join, noise, resample, ribbon, smooth_outline, soften, tube

GIRTH = 0.150  # metres round per radian


class Trunk:
    """Distance from a line up the middle of the trunk to whatever is worn, by angle and height."""

    LOW, HIGH = 0.16, 0.64

    def __init__(self, place, ease):
        heights = np.linspace(self.LOW, self.HIGH, 97)
        near = place[(place[:, 1] > 0.24) & (place[:, 1] < 0.5)]
        ys = np.linspace(0.25, 0.49, 9)
        mids = [np.ptp(near[abs(near[:, 1] - y) < 0.012][:, 2]) / 2 + near[abs(near[:, 1] - y) < 0.012][:, 2].min()
                for y in ys]
        self.line = np.polyfit(ys, mids, 1)
        angle = np.arctan2(place[:, 0], -(place[:, 2] - np.polyval(self.line, place[:, 1])))
        away = np.hypot(place[:, 0], place[:, 2] - np.polyval(self.line, place[:, 1]))
        table = np.zeros((97, 180))
        row = np.clip(np.round((place[:, 1] - self.LOW) / (self.HIGH - self.LOW) * 96).astype(int), 0, 96)
        column = np.floor((angle + np.pi) / (2 * np.pi) * 180).astype(int) % 180
        np.maximum.at(table, (row, column), away)
        for _ in range(12):
            table = np.where(table > 0, table, np.maximum(np.roll(table, 1, 1), np.roll(table, -1, 1)))
            table[1:] = np.where(table[1:] > 0, table[1:], table[:-1])
        # Foam bridges the hollows of the chest and spine.
        table = maximum_filter1d(table, 11, axis=1, mode="wrap")
        self.table = gaussian_filter(table, (3, 5), mode=("nearest", "wrap")) + ease
        self.heights = heights

    def radius(self, angle, height):
        c = (angle + np.pi) / (2 * np.pi) * 180 - 0.5
        r = np.clip((height - self.LOW) / (self.HIGH - self.LOW) * 96, 0, 95.999)
        c0, r0 = np.floor(c).astype(int), np.floor(r).astype(int)
        s, t = c - c0, r - r0
        g = self.table
        top = g[r0 + 1, c0 % 180] * (1 - s) + g[r0 + 1, (c0 + 1) % 180] * s
        return (g[r0, c0 % 180] * (1 - s) + g[r0, (c0 + 1) % 180] * s) * (1 - t) + top * t

    def wrap(self, flat, lift):
        """From (round, height) and a lift off the surface to a place in the kayak."""
        angle, height = flat[:, 0] / GIRTH, flat[:, 1]
        r = self.radius(angle, height) + lift
        return np.stack([np.sin(angle) * r, height, np.polyval(self.line, height) - np.cos(angle) * r], 1)

    def out(self, flat):
        angle = flat[:, 0] / GIRTH
        return np.stack([np.sin(angle), np.zeros(len(flat)), -np.cos(angle)], 1)


class Pad:
    """A sewn cushion on top of whatever `under` says is below it."""

    def __init__(self, outline, thick, edge, under=None, seed=0, pucker=0.0014):
        self.outline = smooth_outline(outline)
        self.thick, self.edge, self.under, self.seed, self.pucker = thick, edge, under, seed, pucker

    def base(self, flat):
        return self.under.top(flat) if self.under else np.zeros(len(flat))

    def top(self, flat):
        d, s, _ = distance(flat, self.outline)
        x = np.clip(d / self.edge, 0, 1)
        lift = self.thick * np.sqrt(np.clip(1 - (1 - x) ** 2, 0, 1))
        # Thread gathers the cloth along the seam. Foam is never quite even.
        gather = np.sin(s / 0.0075 + 3 * noise(np.c_[s, s * 0], 0.03, self.seed)) * np.exp(-np.abs(d - 0.008) / 0.007)
        lift += self.pucker * gather * np.clip(d / 0.003, 0, 1)
        lift += 0.0008 * noise(flat, 0.045, self.seed + 1) * x + 0.0003 * noise(flat, 0.016, self.seed + 2) * x
        return self.base(flat) + np.where(d > 0, np.maximum(lift, 0), 0)

    def piece(self, trunk, look, step=0.0045):
        low, high = self.outline.min(0) - step, self.outline.max(0) + step
        n = np.ceil((high - low) / step).astype(int) + 1
        u, v = np.meshgrid(np.linspace(low[0], high[0], n[0]), np.linspace(low[1], high[1], n[1]))
        flat = np.stack([u.ravel(), v.ravel()], 1)
        d, _, nearest = distance(flat, self.outline)
        flat = np.where((d < step * 0.45)[:, None], nearest, flat)
        quads = np.arange(len(flat)).reshape(n[1], n[0])
        quads = np.stack([quads[:-1, :-1], quads[:-1, 1:], quads[1:, 1:], quads[1:, :-1]], -1).reshape(-1, 4)
        quads = quads[(d[quads] > step * 0.45).any(1)]
        used, index = np.unique(quads, return_inverse=True)
        quads = index.reshape(-1, 4)
        flat, d = flat[used], np.maximum(d[used], 0)
        lift = self.top(flat)
        sunk = d < step * 0.45
        lift[sunk] = self.base(flat[sunk]) - 0.002
        triangles = np.vstack([quads[:, [2, 1, 0]], quads[:, [3, 2, 0]]])
        return Piece(look, trunk.wrap(flat, lift), triangles, flat, d + 0.0)

    def piping(self, trunk, look, radius=0.0022, lift=0.0015):
        path = trunk.wrap(self.outline, self.base(self.outline) + lift)
        return tube(look, path, radius, closed=True, sides=6)


def mirrored(outline):
    return np.asarray(outline, float)[::-1] * [-1, 1]


def strap(trunk, flat, lift, width=0.025, thick=0.0022, look="Webbing", closed=False):
    flat = resample(flat, 0.006)
    heights = soften(lift(flat)[:, None], 6)[:, 0] + thick
    path = trunk.wrap(flat, heights)
    return ribbon(look, path, trunk.out(flat), width, thick, closed=closed, sides=6)


def buckle(trunk, flat, lift, size=(0.044, 0.034)):
    """A side release buckle: two shells, two prongs seen in the side windows, a bar at each end."""
    spot = np.array([flat], float)
    out = trunk.out(spot)[0]
    right = unit(np.cross([0, 1, 0], out)) * -1
    axes = np.stack([right, np.cross(out, right), out])
    centre = trunk.wrap(spot, np.array([lift]))[0] + out * 0.004
    w, h = size
    parts = [
        block("Plastic", centre + right * w * 0.16, axes, (w * 0.52, h * 0.86, 0.0095), 0.35),
        block("Plastic", centre - right * w * 0.22, axes, (w * 0.40, h * 0.70, 0.0085), 0.35),
        block("Plastic", centre + right * w * 0.46, axes, (0.006, h, 0.0080), 0.4),
        block("Plastic", centre - right * w * 0.46, axes, (0.006, h, 0.0080), 0.4)]
    for s in (-1, 1):
        parts.append(block("Plastic", centre + axes[1] * s * h * 0.42 + right * w * 0.05, axes,
                           (w * 0.42, 0.006, 0.0070), 0.5))
    return join(parts)


FRONT = [(0.007, 0.292), (0.150, 0.300), (0.172, 0.335), (0.158, 0.395), (0.132, 0.440), (0.118, 0.490), (0.116, 0.545),
         (0.062, 0.548), (0.050, 0.505), (0.030, 0.478), (0.007, 0.470)]
FLANK = [(0.176, 0.312), (0.286, 0.308), (0.286, 0.385), (0.255, 0.402), (0.215, 0.402), (0.180, 0.385)]
HALF_BACK = [(0.372, 0.562), (0.350, 0.505), (0.325, 0.430), (0.294, 0.392), (0.292, 0.303)]
POCKET = [(0.030, 0.318), (0.132, 0.322), (0.136, 0.395), (0.034, 0.400)]
FLAP = [(0.026, 0.378), (0.142, 0.374), (0.140, 0.414), (0.030, 0.416)]
RADIO = [(0.066, 0.428), (0.112, 0.428), (0.106, 0.512), (0.070, 0.512)]


def build(body, jacket):
    trunk = Trunk(body, 0.013)
    cloth, trim, straps, hard = [], [], [], []
    back = Pad(np.vstack([HALF_BACK, np.asarray(HALF_BACK)[::-1] * [-1, 1] + [2 * np.pi * GIRTH, 0]]), 0.030, 0.026, seed=7)
    pads = {}
    for s in (1, -1):
        def side(outline):
            return outline if s > 0 else mirrored(outline)

        front = Pad(side(FRONT), 0.036, 0.024, seed=3 + s)
        flank = Pad(side(FLANK), 0.016, 0.016, seed=13 + s)
        pocket = Pad(side(POCKET), 0.017, 0.010, front, seed=23 + s)
        flap = Pad(side(FLAP), 0.0045, 0.004, pocket, seed=33 + s, pucker=0.0006)
        pads[s] = front, flank, pocket, flap
        cloth += [front.piece(trunk, "Vest"), pocket.piece(trunk, "Vest", 0.004)]
        trim += [flank.piece(trunk, "VestSide"), flap.piece(trunk, "VestSide", 0.004)]
        if s > 0:
            radio = Pad(RADIO, 0.012, 0.008, front, seed=41)
            trim.append(radio.piece(trunk, "VestSide", 0.004))
            trim.append(radio.piping(trunk, "Piping"))
        trim += [p.piping(trunk, "Piping") for p in (front, flank, pocket, flap)]
        for h in (0.335, 0.378):
            def over(flat, pads=(front, flank)):
                return np.maximum.reduce([p.top(flat) for p in pads] + [back.top(flat * [s, 1]) if s > 0 else back.top(
                    flat + [2 * np.pi * GIRTH, 0])])

            line = np.array([(s * 0.150, h), (s * 0.310, h - 0.003)])
            straps.append(strap(trunk, line, over, 0.020))
            spot = np.array([[s * 0.196, h - 0.001]])
            hard.append(buckle(trunk, spot[0], over(spot)[0] + 0.001, (0.026, 0.026)))
        flat = np.array([[s * 0.084, 0.390]])
        hard.append(buckle(trunk, flat[0], flap.top(flat)[0], (0.022, 0.018)))
        # Shoulder straps: a padded band sewn on top of the front panel and of the back.
        rows = np.linspace(0.486, 0.556, 8)
        flat = np.stack([np.full(8, s * 0.088), rows], 1)
        a = trunk.wrap(flat, np.maximum(front.top(flat), 0.012) + 0.003)
        rows = rows[::-1] + 0.012
        flat = np.stack([np.full(8, s * (np.pi * GIRTH - 0.090)), rows], 1)
        b = trunk.wrap(flat, np.maximum(back.top(flat * [s, 1] if s > 0 else flat + [2 * np.pi * GIRTH, 0]), 0.012) + 0.003)
        t = np.linspace(0, 1, 24)[1:-1, None]
        flat = a[-1] * (1 - t) + b[0] * t
        near = np.linalg.norm(jacket[None, :, [0, 2]] - flat[:, None, [0, 2]], axis=2) < 0.018
        near &= jacket[None, :, 1] > 0.5
        flat, near = flat[near.any(1)], near[near.any(1)]
        crown = np.array([jacket[n][:, 1].max() for n in near]) + 0.007
        path = np.vstack([a, np.c_[flat[:, 0], crown, flat[:, 2]], b])
        path = resample(soften(resample(path, 0.006), 14), 0.006)
        ahead = unit(np.gradient(path, axis=0))
        out = unit(np.cross(np.cross(ahead, [0.0, 1.0, 0.0]), ahead) + 0.0)
        out = np.where(np.abs(ahead[:, 1:2]) > 0.8, unit(path - [0, 0.40, path[:, 2].mean()]), out)
        # Shoulders slope, and the band lies flat on them.
        out = unit(soften(out + (1 - np.abs(ahead[:, 1:2])) * [s * 0.4, 0, 0], 20))
        band = ribbon("VestSide", path, out, 0.050, 0.010, 0.45, sides=10)
        band.tags["shoulder"] = True
        web = ribbon("Webbing", path[2:-2] + out[2:-2] * 0.0075, out[2:-2], 0.022, 0.0022, sides=6)
        web.tags["shoulder"] = True
        trim.append(band)
        straps.append(web)
        k = 13
        axes = np.stack([unit(np.cross(ahead[k], out[k])), ahead[k], out[k]])
        lock = block("Plastic", path[k] + out[k] * 0.0085, axes, (0.032, 0.026, 0.006), 0.35)
        lock.tags["shoulder"] = True
        hard.append(lock)
    cloth.append(back.piece(trunk, "Vest", 0.0055))
    trim.append(back.piping(trunk, "Piping"))

    def front_top(flat):
        return np.maximum(pads[1][0].top(flat), pads[-1][0].top(flat))

    # The zip runs between the front panels, with a belt across.
    zip_line = np.array([(0, 0.296), (0, 0.468)])
    straps.append(strap(trunk, zip_line, lambda f: np.full(len(f), 0.0235), 0.018, 0.003, "Zip"))
    pull = trunk.wrap(np.array([[0.0, 0.452]]), np.array([0.029]))[0]
    hard.append(block("Steel", pull, np.eye(3) * [-1, 1, -1], (0.007, 0.012, 0.005), 0.5))
    hard.append(tube("Webbing", pull + np.linspace(0, 1, 6)[:, None] * [0.001, -0.032, -0.003], 0.0016))
    belt = np.array([(-0.160, 0.308), (0.160, 0.308)])
    straps.append(strap(trunk, belt, lambda f: gaussian_filter(front_top(f), 5), 0.025))
    middle = np.array([[0.0, 0.308]])
    hard.append(buckle(trunk, middle[0], 0.0275, (0.056, 0.036)))
    return cloth + trim + straps + hard, trunk
