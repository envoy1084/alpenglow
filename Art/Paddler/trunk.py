"""The dressed trunk as a map of radii, so that foam and neoprene can be drawn flat and wrapped round it."""

import numpy as np
import skeleton as sk
from scipy.ndimage import gaussian_filter, map_coordinates
from scipy.spatial import cKDTree

GIRTH = 0.15  # metres round per radian
COLUMNS, LOW, HIGH, ROWS = 180, 0.150, 0.640, 99


class Trunk:
    """`shirt` is the seated shirt and `figure` the body in it. Sleeves are left out of the map."""

    def __init__(self, figure, place, along):
        body = figure.pose()
        mine = along < 0
        low = (body[:, 1] < place[:, 1].min() + 0.01) & (figure.along < 0)
        points = np.vstack([place[mine], body[low]])
        middle = [
            (h, (points[abs(points[:, 1] - h) < 0.012, 2].min() + points[abs(points[:, 1] - h) < 0.012, 2].max()) / 2)
            for h in np.linspace(0.20, 0.54, 24)
        ]
        self.line = np.polyfit(*np.transpose(middle), 1)
        x, y, z = points.T
        z = z - np.polyval(self.line, y)
        self.map = self.fill(np.arctan2(x, -z), y, np.hypot(x, z))
        free = figure.weights[:, [sk.arm(s, b) for s in "LR" for b in range(1, 6)]].sum(1) < 0.02
        self.tree, self.bones = cKDTree(body[free & (figure.along < 0)]), figure.weights[free & (figure.along < 0)]

    @staticmethod
    def fill(angle, height, radius):
        """Averages of the points near each cell, from ever farther away where there are none."""
        column = np.round((angle + np.pi) / (2 * np.pi) * COLUMNS).astype(int) % COLUMNS
        row = np.round((height - LOW) / (HIGH - LOW) * (ROWS - 1)).astype(int)
        inside = (row >= 0) & (row < ROWS)
        count, total = np.zeros((ROWS, COLUMNS)), np.zeros((ROWS, COLUMNS))
        np.add.at(count, (row[inside], column[inside]), 1)
        np.add.at(total, (row[inside], column[inside]), radius[inside])
        out, known = np.zeros_like(total), np.zeros_like(total)
        for blur in (1.6, 3, 6, 12, 24):
            weight, mean = (gaussian_filter(a, blur, mode=("nearest", "wrap")) for a in (count, total))
            share = (1 - known) * np.clip(weight / 0.12, 0, 1)
            out += share * mean / np.maximum(weight, 1e-9)
            known += share
        return gaussian_filter(out / np.maximum(known, 1e-9), 1.2, mode=("nearest", "wrap"))

    def radius(self, angle, height):
        angle, height = np.broadcast_arrays(angle, height)
        row = (height - LOW) / (HIGH - LOW) * (ROWS - 1)
        column = (angle + np.pi) / (2 * np.pi) * COLUMNS
        wide = np.hstack([self.map[:, -3:], self.map, self.map[:, :3]])
        return map_coordinates(wide, [row, column % COLUMNS + 3], order=1, mode="nearest")

    def wrap(self, flat, lift):
        angle, height = flat[:, 0] / GIRTH, flat[:, 1]
        r = self.radius(angle, height) + lift
        return np.stack([np.sin(angle) * r, height, np.polyval(self.line, height) - np.cos(angle) * r], 1)

    def out(self, flat):
        angle = flat[:, 0] / GIRTH
        return np.stack([np.sin(angle), np.zeros(len(flat)), -np.cos(angle)], 1)

    def weights(self, place):
        """Foam bends with the body under it, evened out over a hand's width."""
        _, near = self.tree.query(place, k=160)
        return self.bones[near].mean(1)
