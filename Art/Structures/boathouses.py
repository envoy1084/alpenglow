"""Private boathouses around the lake, on their surveyed shapes: boards on a stone footing, with a gate over the water."""

import numpy as np
import shapely

import joinery
import roofing
from house import House, Style

NUMBERS = (680, 789, 1154, 2118, 2676, 3068, 3348, 3710, 5356, 5473, 5739)


class Boathouse(House):
    dress = Style(lower=("Built_Board", (0.95, 0.84, 0.75)), upper=("Built_Board", (0.95, 0.84, 0.75)), base_high=0.45, balconies=False, chimneys=0, window=(0.8, 0.7),
                  pitch=2.6, shutter=None, flowers=False, trim=(0.5, 0.42, 0.36), door=("Built_GreyBoard", (1.1, 1.0, 0.9)),
                  roof=roofing.Look(tint=(0.85, 0.66, 0.58), moss=0.4))

    def __init__(self, *rest):
        super().__init__(*rest)
        self.level = 0.35

    def deep(self, wall):
        """Depth of the lake bed in front of a wall."""
        p = wall.at([wall.shape.centroid.coords[0]])[0] + 5 * wall.n
        return float(self.ground(p[0], p[2]))

    def furnish(self, wall, show):
        a, foot, b, top = wall.shape.bounds
        lakeward = min((w for w in self.building.walls if np.ptp(w.shape.bounds[::2]) > 2.4), key=self.deep, default=None)
        if lakeward is not None and np.allclose(wall.n, lakeward.n) and b - a > 2.4:
            gates = max(1, int((b - a) / 5.5))
            for k in range(gates):
                middle = a + (b - a) * (k + 0.5) / gates
                wide = min(3.0, (b - a) / gates - 0.7)
                high = min(2.5, wall.shape.intersection(shapely.box(middle - wide / 2, -9, middle + wide / 2, 99)).bounds[3] - 0.7)
                joinery.door(wall, middle - wide / 2, 0.12, wide, high, self.style, True)
            self.surfaces(wall, top + 1, a, b, foot, top)
        else:
            super().furnish(wall, show)


def solids(building):
    """The box a kayak bumps into, in the building's own axes."""
    corner = np.array(building.foot.minimum_rotated_rectangle.exterior.coords)
    (x, z), side, end = corner[:4].mean(0), corner[1] - corner[0], corner[2] - corner[1]
    return [[round(float(k), 3) for k in (x, 0, z, np.hypot(*side) / 2, 4, np.hypot(*end) / 2, -np.degrees(np.arctan2(side[1], side[0])))]]
