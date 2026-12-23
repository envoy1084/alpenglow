"""Patterns painted on skins and feathers: noise, overlapping tiles for scales and plumage, single feathers."""

import numpy as np


def lattice(*axes):
    """A fixed random number for each whole-number place."""
    h = np.zeros(np.broadcast(*axes).shape, np.uint64)
    for a, k in zip(axes, (0x9E3779B1, 0x85EBCA77, 0xC2B2AE3D, 0x27D4EB2F)):
        h = (h ^ (np.asarray(a).astype(np.int64).astype(np.uint64) * np.uint64(k))) * np.uint64(0x2545F4914F6CDD1D)
        h ^= h >> np.uint64(29)
    return (h >> np.uint64(40)).astype(np.float64) / 2**24


def noise(p, salt=0):
    """Smooth noise of points with any number of columns up to three."""
    i = np.floor(p).astype(np.int64)
    t = p - i
    t = t * t * (3 - 2 * t)
    total = 0
    n = p.shape[-1]
    for corner in range(2**n):
        bits = [(corner >> k) & 1 for k in range(n)]
        w = np.prod([t[..., k] if b else 1 - t[..., k] for k, b in enumerate(bits)], axis=0)
        total = total + w * lattice(*[i[..., k] + b for k, b in enumerate(bits)], np.int64(salt))
    return total


def cloud(p, salt=0, octaves=4):
    total, weight = 0, 0.5
    for k in range(octaves):
        total = total + weight * noise(p * 2.03**k, salt + k)
        weight *= 0.5
    return total / (1 - 0.5**octaves)


def ramp(low, high, x):
    t = np.clip((x - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    """Blend numbers, or colours when either side ends in three channels that `t` lacks."""
    a, b, t = np.asarray(a, float), np.asarray(b, float), np.asarray(t, float)
    colored = any(c.ndim and c.shape[-1] == 3 and c.shape != t.shape for c in (a, b))
    return a + (b - a) * (t[..., None] if colored else t)


def rgb(hexadecimal):
    c = np.array([int(hexadecimal[i:i + 2], 16) / 255 for i in (0, 2, 4)])
    return np.where(c < 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


class Tiles:
    """Overlapping rounded tiles laid in staggered rows, each covering the root of the one behind it.

    `along` grows towards the head. `pitch` is the distance between rows, `count` how many tiles go round, both per row
    place. Gives every texel its tile's number, its place in the tile (0 root to 1 tip, -1 to 1 across) and a height.
    """

    def __init__(self, along, round_, pitch, girth, aspect=1.0, reach=2.4, salt=0, jitter=0.12):
        table = np.linspace(along.min() - 0.02, along.max() + 0.02, 1500)
        rows = np.concatenate([[0], np.cumsum(np.diff(table) / pitch(table[1:]))])
        a = np.interp(along, table, rows)
        shape = a.shape
        self.id, self.down, self.across = np.zeros(shape), np.ones(shape), np.zeros(shape)
        found = np.zeros(shape, bool)
        for k in range(int(np.ceil(reach)), -1, -1):
            row = np.floor(a) + k
            shift = (lattice(row, np.int64(salt + 5)) - 0.5) * jitter * 2
            down = (row + shift - a) / reach
            at = np.interp(row, rows, table)
            around = np.maximum(5, np.round(2 * np.pi * girth(at) / (pitch(at) * aspect)))
            spot = round_ / (2 * np.pi) * around + (row % 2) * 0.5
            column = np.round(spot) % around
            seed = lattice(row, column, np.int64(salt))
            across = (spot - np.round(spot) + (seed - 0.5) * jitter) / 0.60
            down = down + (seed - 0.5) * jitter * 0.6
            # Blunt oval tip.
            wide = np.sqrt(np.clip(1 - np.clip((down - 0.45) / 0.55, 0, 1) ** 2.2, 0, 1))
            hit = ~found & (down >= 0) & (down < 1) & (np.abs(across) < wide)
            self.id[hit], self.down[hit], self.across[hit] = seed[hit], down[hit], across[hit]
            found |= hit
        self.rim = np.maximum(np.abs(self.across), ramp(0.35, 1.0, self.down) * 1.0)
        self.height = self.down * (1 - 0.35 * self.across**2)

    def barbs(self, fineness=46):
        """Fine hairlines that sweep out from the shaft."""
        q = np.stack([self.across * fineness * 0.5, self.down * 5 - np.abs(self.across) * 3, self.id * 977], -1)
        return noise(q, 3)


def feather(u, v, point=2.0, vane=0.5, split=0.35, salt=0):
    """Shape of one flight or body feather in its cell: coverage, height, place across (-1 to 1), hairlines."""
    shaft = 0.5 + (vane - 0.5)
    across = np.where(u > shaft, (u - shaft) / (1 - shaft), (u - shaft) / shaft)
    tip = np.sqrt(np.clip(1 - np.clip((v - 0.60) / 0.40, 0, 1) ** point, 0, 1))
    wide = np.minimum(tip, 0.35 + 0.65 * ramp(0.0, 0.18, v))
    lines = noise(np.stack([(v - np.abs(across) * 0.10) * 120, across * 2.5 + 7], -1), salt)
    ragged = (noise(np.stack([v * 34, np.sign(across) * 3], -1), salt + 1) - 0.5) * split * 0.22
    # Now and then the barbs part.
    gap = ramp(0.80, 0.90, noise(np.stack([(v - np.abs(across) * 0.14) * 11, np.sign(across) + 5], -1), salt + 2))
    edge = wide * (1 + ragged) - np.abs(across) - gap * ramp(0.55, 1.0, np.abs(across)) * split
    cover = np.clip(edge * 14 + 0.5, 0, 1)
    height = lines * 0.004 + 0.02 * np.exp(-((across / 0.05) ** 2)) * (1 - v * 0.7)
    return cover, height, across, lines
