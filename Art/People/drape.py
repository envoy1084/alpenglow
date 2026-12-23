"""How loose cloth and foam sit on a trunk: they span its hollows and hang from whatever sticks out."""

import numpy as np
from anatomy import step
from scipy.ndimage import gaussian_filter
from scipy.spatial import ConvexHull

ROWS, TURNS = 0.008, 96


class Girth:
    """Distance from a line up the middle of the trunk to the cloth, by height and angle. Angle 0 is ahead."""

    def __init__(self, place, middle, taper):
        """`taper` is how fast hanging cloth may fall back in, in metres for each metre down."""
        self.low, self.middle = place[:, 1].min(), middle
        rows = max(2, int(np.ceil(np.ptp(place[:, 1]) / ROWS)) + 1)
        turn = (np.arange(TURNS) + 0.5) / TURNS * 2 * np.pi - np.pi
        way = np.stack([np.sin(turn), -np.cos(turn)], 1)
        table = np.zeros((rows, TURNS))
        for k in range(rows):
            near = place[abs(place[:, 1] - self.low - k * ROWS) < 0.014][:, [0, 2]] - [0, middle]
            edges = ConvexHull(near).equations
            lean = edges[:, :2] @ way.T
            table[k] = np.where(lean > 1e-6, -edges[:, 2:] / np.maximum(lean, 1e-6), np.inf).min(0)
        for k in range(rows - 2, -1, -1):
            table[k] = np.maximum(table[k], table[k + 1] - taper * ROWS)
        self.table = gaussian_filter(table, (2, 2.5), mode=("nearest", "wrap"))

    def angle(self, place):
        return np.arctan2(place[:, 0], -(place[:, 2] - self.middle))

    def radius(self, angle, height):
        r = np.clip((height - self.low) / ROWS, 0, len(self.table) - 1.001)
        c = (angle + np.pi) / (2 * np.pi) * TURNS - 0.5
        r0, c0 = np.floor(r).astype(int), np.floor(c).astype(int)
        s, t = r - r0, c - c0
        g = self.table
        return ((g[r0, c0 % TURNS] * (1 - t) + g[r0, (c0 + 1) % TURNS] * t) * (1 - s)
                + (g[r0 + 1, c0 % TURNS] * (1 - t) + g[r0 + 1, (c0 + 1) % TURNS] * t) * s)

    def fill(self, place, share):
        """Push points out to the cloth's girth, by `share`."""
        away = (place - [0, 0, self.middle]) * [1, 0, 1]
        now = np.linalg.norm(away, axis=1)
        grow = np.maximum(0, self.radius(self.angle(place), place[:, 1]) - now) * share
        return place + away * (grow / np.maximum(now, 1e-6))[:, None]


def trunk_share(arms, height, shoulder):
    """1 on the trunk, 0 towards the arms and over the shoulders."""
    return (1 - step(0.02, 0.45, arms)) * step(shoulder + 0.02, shoulder - 0.07, height)
