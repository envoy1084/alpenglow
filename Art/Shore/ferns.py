"""Male fern: a shuttlecock of feathered fronds, painted and built here.

python Art/Shore/ferns.py    Run after stock.py. Writes Malefern.model and the Fronds map to Assets/Shore.
"""

import numpy as np

import stock
from cards import UP, Bush, Painting, arch, ring

# Whole fronds for the distance on the left of the map, single leaflets beside them.
FROND = (0, 0, 8, 16)
LEAFLETS = [(8, 0, 10, 16), (10, 0, 12, 16), (12, 0, 14, 16), (14, 0, 16, 16)]
RIB = (15.9, 15.2, 16, 15.9)
PAIRS = 22


def reach(t):
    """Length of the leaflets along a frond, as a share of the longest."""
    return np.clip((t + 0.2) / 0.5, 0, 1) ** 0.6 * (1 - np.clip((t - 0.3) / 0.72, 0, 1) ** 1.5)


def leaflet(p, cell, color):
    """One leaflet, root at the bottom, cut into round lobes down to its rib."""
    lobes = 17
    for k in range(lobes):
        t = (k + 0.5) / lobes
        for side in (-1, 1):
            a = np.linspace(0, np.pi, 14)
            wide = 0.47 * (1 - t**2.2 * 0.8)
            x = 0.5 + side * wide * np.sin(a) ** 0.55 * (1 - 0.1 * np.cos(a))
            y = 1 - t - 0.012 + 0.46 / lobes * np.cos(a) - 0.02 * np.sin(a)
            p.shape(cell, list(zip(x, np.clip(y, 0.002, 0.998))), p.shade(color, 6), 140 + 18 * (k % 2))
            p.line(cell, [(0.5, 1 - t), (0.5 + side * wide * 0.8, 1 - t - 0.03)], np.array(color) * 1.18, 4, 175)
    p.line(cell, [(0.5, 0.03), (0.5, 1)], np.array(color) * 1.35, 9, 215)


def whole(p, cell, color):
    for k in range(PAIRS):
        t = k / PAIRS
        y, long = 0.86 - 0.84 * t, 0.47 * reach(t)
        for side in (-1, 1):
            lift = 0.10 + 0.55 * t
            tip = np.array([0.5 + side * long * np.cos(lift), y - long * np.sin(lift) / 2])
            half = 0.0105 * (0.4 + 0.6 * reach(t))
            p.shape(cell, [(0.5, y - half), ((0.5 + tip[0]) / 2, (y + tip[1]) / 2 - half), tuple(np.maximum(tip, 0.002)),
                           ((0.5 + tip[0]) / 2, (y + tip[1]) / 2 + half), (0.5, y + half)], p.shade(color, 6))
    p.line(cell, [(0.5, 0.02), (0.5, 1.0)], (92, 88, 44), 12, 220)


def fern(rng, fronds, rows, pairs, wide):
    """`pairs` of leaflets on each frond, or none to hang the picture of a whole one on a ribbon."""
    bush = Bush()
    for k in range(fronds):
        a = 6.28 * k / fronds + rng.normal(0, 0.22)
        long, lean = rng.uniform(0.55, 0.95), rng.uniform(0.3, 0.85)
        spots = arch(ring(a) * 0.035, a, long, lean, rng.uniform(0.45, 0.9), rows)
        side = np.cross(ring(a), UP)
        if not pairs:
            bush.strip(spots, np.full(rows, long * 0.5 * wide), side, FROND, UP)
            continue
        bush.strip(spots, np.linspace(0.010, 0.002, rows), side, RIB, UP)
        for t in (np.arange(pairs) + 0.5) / pairs:
            at = 0.13 + 0.86 * t
            i = min(int(at * (rows - 1)), rows - 2)
            root = spots[i] + (spots[i + 1] - spots[i]) * (at * (rows - 1) - i)
            way = spots[i + 1] - spots[i]
            way /= np.linalg.norm(way)
            up = np.cross(way, side)
            up *= np.sign(up @ UP + 1e-6)
            size = long * 0.25 * reach(t) * rng.uniform(0.9, 1.08)
            for s in (-1, 1):
                lift = 0.12 + 0.55 * t
                out = side * s * np.cos(lift) + way * np.sin(lift) + up * rng.uniform(0.1, 0.35)
                out /= np.linalg.norm(out)
                n = np.linspace(0, 1, 3)[:, None]
                bush.strip(root + size * (out * n - UP * 0.16 * n**2), np.array([1, 0.95, 0.7]) * size * 0.185 * wide,
                           way, LEAFLETS[rng.integers(0, 4)], UP)
    return bush.done()


def main():
    p = Painting(1851)
    whole(p, FROND, (58, 74, 26))
    for cell, color in zip(LEAFLETS, [(56, 72, 24), (62, 78, 27), (50, 66, 24), (70, 86, 32)]):
        leaflet(p, cell, color)
    p.finish("Fronds")
    rng = np.random.default_rng(12)
    levels = [fern(rng, 12, 8, 22, 1), fern(rng, 11, 5, 15, 1.4), fern(rng, 8, 4, 0, 1.15)]
    stock.write_model("Malefern", levels, "Fronds")


if __name__ == "__main__":
    main()
