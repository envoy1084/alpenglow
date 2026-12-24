"""Closest approach from connected lake water, in the same survey as the kayak."""

import numpy as np
import shapely
from scipy.ndimage import binary_erosion, label
from scipy.spatial import cKDTree

from surveyed import ROOT

CLOSE, MIDDLE = 30, 150
EYE = 0.96


class Water:
    def __init__(self, ground):
        falls = ground.grid(ROOT / "Assets/Lake/Falls.height")
        self.tiles = []
        rims = []
        for grid, centre in ((ground.shore, (0, 0)), (falls, (3650, -2050)), (ground.basin, (0, 0))):
            bed, step, low, span = grid
            # The keel reaches 11 cm below water. Exclude isolated hollows inland.
            groups, _ = label(bed < (-0.11 - low) * 65535 / span)
            wet = groups == np.bincount(groups.ravel())[1:].argmax() + 1
            edge = wet & ~binary_erosion(wet, border_value=1)
            points = (np.argwhere(edge)[:, ::-1] + 0.5 - len(wet) / 2) * step + centre
            for tile, spacing, origin in self.tiles:
                points = points[np.abs(points - origin).max(1) >= spacing * (len(tile) / 2 - 2)]
            rims.append(points)
            self.tiles.append((wet, step, centre))
        self.rim = cKDTree(np.vstack(rims))

    def distances(self, points, height):
        away = self.rim.query(points)[0]
        remaining = np.ones(len(away), bool)
        for wet, step, centre in self.tiles:
            indices = np.floor((points - centre) / step + len(wet) / 2).astype(int)
            inside = remaining & np.all((indices >= 2) & (indices < len(wet) - 2), axis=1)
            i, j = indices[inside].T
            remaining[inside] = False
            away[np.flatnonzero(inside)[wet[j, i]]] = 0
        return np.hypot(away, np.maximum(0, height - EYE))

    def building(self, building, ground):
        rim = shapely.segmentize(building.foot.boundary, 0.5)
        points = shapely.get_coordinates(rim) + building.centre[[0, 2]]
        return self.distances(points, ground.height(*points.T)).min()

    def mesh(self, mesh, at):
        positions = np.concatenate([block[0] for parts in mesh.blocks.values() for block in parts]) + at
        return self.distances(positions[:, [0, 2]], positions[:, 1]).min()
