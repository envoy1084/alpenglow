"""The buoyancy vest: foam panels laid round the trunk, pockets, webbing and buckles.

Panels are drawn flat, as (metres round the trunk from the breastbone, height), then wrapped and puffed up.
"""

import numpy as np
from hands import unit
from scipy.ndimage import gaussian_filter, gaussian_filter1d
from scipy.spatial import cKDTree
from shapes import (
    Piece,
    block,
    distance,
    join,
    noise,
    resample,
    ribbon,
    smooth_outline,
    soften,
    tube,
)

GIRTH = 0.150  # metres round per radian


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
        # The first row inside the edge follows it too, or the stitches beside the edge would run in zigzag.
        row = (d >= step * 0.45) & (d < step * 1.45)
        flat = np.where((d < step * 0.45)[:, None], nearest, flat)
        flat[row] = nearest[row] + (flat[row] - nearest[row]) * (step / d[row])[:, None]
        d[row] = step
        quads = np.arange(len(flat)).reshape(n[1], n[0])
        quads = np.stack([quads[:-1, :-1], quads[:-1, 1:], quads[1:, 1:], quads[1:, :-1]], -1).reshape(-1, 4)
        quads = quads[(d[quads] > step * 0.45).any(1)]
        used, index = np.unique(quads, return_inverse=True)
        quads = index.reshape(-1, 4)
        flat, d = flat[used], np.maximum(d[used], 0)
        lift = self.top(flat)
        sunk = d < step * 0.45
        lift[sunk] = self.base(flat[sunk]) - 0.002
        # Cut each square along the seam, or a row of stitches would cross the cuts in zigzag.
        a, b, c, e = d[quads].T
        turned = np.abs(b - e) < np.abs(a - c)
        quads[turned] = np.roll(quads[turned], -1, 1)
        triangles = np.vstack([quads[:, [2, 1, 0]], quads[:, [3, 2, 0]]])
        return Piece(look, trunk.wrap(flat, lift), triangles, flat, d + 0.0)

    def piping(self, trunk, look, radius=0.0013, lift=0.0012):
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
        block("Plastic", centre - right * w * 0.46, axes, (0.006, h, 0.0080), 0.4),
    ]
    for s in (-1, 1):
        parts.append(
            block("Plastic", centre + axes[1] * s * h * 0.42 + right * w * 0.05, axes, (w * 0.42, 0.006, 0.0070), 0.5)
        )
    return join(parts)


FRONT = [
    (0.007, 0.296),
    (0.143, 0.300),
    (0.164, 0.335),
    (0.147, 0.395),
    (0.121, 0.450),
    (0.108, 0.505),
    (0.116, 0.562),
    (0.072, 0.566),
    (0.054, 0.528),
    (0.030, 0.507),
    (0.007, 0.502),
]
FLANK = [(0.176, 0.312), (0.286, 0.308), (0.286, 0.385), (0.255, 0.402), (0.215, 0.402), (0.180, 0.385)]
HALF_BACK = [(0.365, 0.577), (0.342, 0.505), (0.320, 0.430), (0.294, 0.392), (0.292, 0.303)]
POCKET = [(0.030, 0.318), (0.132, 0.322), (0.136, 0.395), (0.034, 0.400)]
FLAP = [(0.026, 0.378), (0.142, 0.374), (0.140, 0.414), (0.030, 0.416)]
RADIO = [(0.066, 0.428), (0.112, 0.428), (0.106, 0.512), (0.070, 0.512)]


def build(trunk, shirt):
    cloth, trim, straps, hard = [], [], [], []
    shell = cKDTree(shirt.place)
    back = Pad(
        np.vstack([HALF_BACK, np.asarray(HALF_BACK)[::-1] * [-1, 1] + [2 * np.pi * GIRTH, 0]]), 0.024, 0.028, seed=7
    )
    pads = {}
    for s in (1, -1):

        def side(outline, s=s):
            return outline if s > 0 else mirrored(outline)

        front = Pad(side(FRONT), 0.028, 0.020, seed=3 + s)
        flank = Pad(side(FLANK), 0.016, 0.016, seed=13 + s)
        pocket = Pad(side(POCKET), 0.012, 0.012, front, seed=23 + s)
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

            def over(flat, pads=(front, flank), s=s):
                return np.maximum.reduce(
                    [p.top(flat) for p in pads]
                    + [back.top(flat * [s, 1]) if s > 0 else back.top(flat + [2 * np.pi * GIRTH, 0])]
                )

            line = np.array([(s * 0.150, h), (s * 0.310, h - 0.003)])
            straps.append(strap(trunk, line, over, 0.020))
            spot = np.array([[s * 0.196, h - 0.001]])
            hard.append(buckle(trunk, spot[0], over(spot)[0] + 0.001, (0.026, 0.026)))
        flat = np.array([[s * 0.084, 0.390]])
        hard.append(buckle(trunk, flat[0], flap.top(flat)[0], (0.022, 0.018)))
        # Shoulder straps: a padded band sewn on top of the front panel and of the back.
        path, out = harness(trunk, front, back, s)
        # The strap rests on the garment even as the scapula raises the shoulder.
        for _ in range(6):
            _, sample = shell.query(path, k=30)
            top = np.mean(shirt.place[sample], axis=1)
            blend = np.clip((path[:, 1] - 0.545) / 0.032, 0, 1)[:, None]
            gap = np.sum((top - path) * out, axis=1, keepdims=True)
            path = soften(path + out * (gap + 0.007) * blend, 8)
            ahead = unit(np.gradient(path, axis=0))
            out = unit(np.cross(ahead, [1, 0, 0]) + [s * 0.31, 0, 0])
        _, sample = shell.query(path, k=30)
        # The pad, tape and webbing bend together. Separate nearest-point weights on the
        # outer strap and its lining let them shear through one another in a high brace.
        weights = trunk.weights(path)
        weights += blend * (shirt.weights[sample].mean(1) - weights)
        weights = gaussian_filter1d(weights, 4, axis=0)
        layers = [
            ("VestSide", 0, len(path), 0.0, 0.046, 0.013),
            ("Webbing", 2, len(path) - 2, 0.0076, 0.022, 0.0025),
            ("Reflector", 15, 23, 0.0090, 0.018, 0.0012),
        ]
        for look, first, end, lift, width, depth in layers:
            line = path[first:end] + out[first:end] * lift
            piece = ribbon(look, line, out[first:end], width, depth, 0.39, sides=8)
            # Ribbon closes each end with one additional row.
            rows = np.pad(weights[first:end], ((1, 1), (0, 0)), mode="edge")
            piece.weights = np.repeat(rows, len(piece.place) // len(rows), axis=0)
            straps.append(piece)
        k = 10
        axes = np.stack([unit(np.cross(ahead[k], out[k])), ahead[k], out[k]])
        lock = block("Plastic", path[k] + out[k] * 0.0085, axes, (0.032, 0.026, 0.006), 0.35)

        lock.weights = np.broadcast_to(weights[k], (len(lock.place), len(weights[k])))
        hard.append(lock)
    cloth.append(back.piece(trunk, "Vest", 0.0055))
    trim.append(back.piping(trunk, "Piping"))
    # Rescue tab and two long strips of reflective tape sewn to the back panel.
    centre = np.pi * GIRTH
    for sign in (-1, 1):
        tape = np.array([(centre + sign * 0.073, 0.492), (centre + sign * 0.067, 0.540)])
        straps.append(strap(trunk, tape, back.top, 0.018, 0.0012, "Reflector"))
    tab = np.array([(centre - 0.045, 0.459), (centre, 0.456), (centre + 0.045, 0.459)])
    straps.append(strap(trunk, tab, back.top, 0.020))
    # A zip guard covers the back pocket. Its seam catches light across the top of the foam.
    flap = Pad(
        [[centre - 0.083, 0.393], [centre + 0.083, 0.393], [centre + 0.079, 0.436], [centre - 0.079, 0.436]],
        0.007,
        0.008,
        back,
        seed=12,
    )
    trim.extend([flap.piece(trunk, "VestSide"), flap.piping(trunk, "Piping")])
    for height in (0.342, 0.375):
        belt = np.array([(centre - 0.160, height), (centre + 0.160, height)])
        straps.append(strap(trunk, belt, back.top, 0.018))

    def front_top(flat):
        return np.maximum(pads[1][0].top(flat), pads[-1][0].top(flat))

    # The zip runs between the front panels, with a belt across.
    zip_line = np.array([(0, 0.296), (0, 0.502)])
    straps.append(strap(trunk, zip_line, lambda f: np.full(len(f), 0.0235), 0.018, 0.003, "Zip"))
    pull = trunk.wrap(np.array([[0.0, 0.486]]), np.array([0.029]))[0]
    hard.append(block("Steel", pull, np.eye(3) * [-1, 1, -1], (0.007, 0.012, 0.005), 0.5))
    hard.append(tube("Webbing", pull + np.linspace(0, 1, 6)[:, None] * [0.001, -0.032, -0.003], 0.0016))
    belt = np.array([(-0.160, 0.308), (0.160, 0.308)])
    straps.append(strap(trunk, belt, lambda f: gaussian_filter(front_top(f), 5), 0.025))
    middle = np.array([[0.0, 0.308]])
    hard.append(buckle(trunk, middle[0], 0.0275, (0.056, 0.036)))
    pieces = cloth + trim + straps + hard
    for piece in pieces:
        if piece.weights is not None:
            continue
        piece.weights = trunk.weights(piece.place)
        if piece.place[:, 1].max() > 0.56:
            _, near = shell.query(piece.place, k=8)
            follow = np.clip((piece.place[:, 1] - 0.54) / 0.05, 0, 1)[:, None]
            piece.weights += follow * (shirt.weights[near].mean(1) - piece.weights)
    return pieces


def harness(trunk, front, back, sign):
    """One strap crosses a shoulder at constant distance from the neck, over both foam panels."""
    height = np.linspace(0.504, 0.624, 54)
    theta = np.full_like(height, 0.68)
    for _ in range(8):
        theta = np.arcsin(np.clip(0.091 / trunk.radius(theta, height), 0, 1))

    def strap_side(panel, a, reverse):
        flat = np.stack([a * GIRTH, height], 1)
        sample = flat.copy()
        if reverse and sign < 0:
            sample[:, 0] += 2 * np.pi * GIRTH
        # Sink the sewn end into the foam. The centreline bends out around the neck seal.
        end = np.clip((height - 0.504) / 0.025, 0, 1)
        lift = gaussian_filter(panel.top(sample), 4) + 0.006 * end
        path = trunk.wrap(flat, lift)
        neck = np.clip((height - 0.53) / 0.08, 0, 1)
        path[:, 0] += neck * (sign * 0.104 - path[:, 0])
        return path

    chest = strap_side(front, sign * theta, False)
    spine = strap_side(back, sign * (np.pi - theta), True)[::-1]
    bridge = np.linspace(chest[-1], spine[0], 24)[1:-1]
    bridge[:, 1] += 0.009 * np.sin(np.linspace(0, np.pi, len(bridge)))
    path = resample(soften(np.vstack([chest, bridge, spine]), 20), 0.0045)
    tangent = unit(np.gradient(path, axis=0))
    out = unit(np.cross(tangent, [1, 0, 0]) + [sign * 0.35, 0, 0])
    return path, out
