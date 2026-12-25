"""The Giessbach wall in east/elevation coordinates. Z can go out over the lake as the rock rises."""

import json
import sys
from pathlib import Path

import numpy as np
from scipy import ndimage
from shapely.geometry import LineString

sys.path.insert(0, str(Path(__file__).resolve().parent))
from cliff_scans import ledges  # noqa: E402
from cliff_tiles import write  # noqa: E402
from scatter import FALLS, Heights, OUT, noise  # noqa: E402

WEST, EAST = 3687., 3751.
STEP = .0625
ORIGIN = np.array([3719., 25., -2288.])


def ramp(a, b, value):
    t = np.clip((value - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def section(x, y):
    """Intersect horizontal cuts with the lake side of the half-metre survey."""
    survey = Heights("Falls", FALLS)
    south = np.arange(-2300., -2240., .125)
    profile = survey.at(*np.meshgrid(x, south))
    z = np.column_stack([np.interp(y, np.maximum.accumulate(column), south) for column in profile.T])
    east = np.broadcast_to(x, z.shape)
    dx = survey.at(east + .5, z) - survey.at(east - .5, z)
    dz = survey.at(east, z + .5) - survey.at(east, z - .5)
    steep = np.hypot(dx, dz) > np.tan(np.radians(50.))
    # Join narrow steps between two steep faces, leaving slopes of soil in the survey.
    core = ndimage.binary_closing(steep, np.ones((9, 7)), border_value=1)
    return z, ndimage.gaussian_filter(core.astype(float), 1.6)


def fractures(x, y):
    rng = np.random.default_rng(1874)
    bent = y + .27 * (x - ORIGIN[0]) + 1.3 * noise(x, y, 7., 31) + .26 * noise(x, y, 1.4, 39)
    planes = -18 + np.cumsum(rng.uniform(.4, 3., 80))
    bed = np.searchsorted(planes, bent)
    distance = np.minimum(bent - planes[bed - 1], planes[bed] - bent)

    def joints(line, seed, width):
        cuts = 3600 + np.cumsum(rng.uniform(width * .48, width * 1.52, 100))
        line = line + 1.1 * noise(x, y, 3.7, seed) + .22 * noise(x, y, .57, seed + 40)
        index = np.searchsorted(cuts, line)
        return index, np.minimum(line - cuts[index - 1], cuts[index] - line)

    a, first = joints(x + .32 * y, 50, 4.7)
    b, second = joints(x - .67 * y, 51, 7.9)
    # Only some fractures run through to the next bed. The rest die out at a change in hardness.
    seams = ramp(.13, .01, distance) * ramp(.19, .62, noise(x, y, 2.3, 41))
    shear = ramp(.15, .01, first) * ramp(.27, .67, noise(x, y, 3.6, 42))
    split = ramp(.10, .01, second) * ramp(.44, .76, noise(x, y, 3., 43))
    block = rng.uniform(0., 1.2, (80, 100, 100))[bed, a, b]
    joint = np.maximum(seams, np.maximum(shear, split))
    step = block * .68 + rng.uniform(0., 1.2, 80)[bed] * .32
    # Ease abrupt steps between contiguous blocks before cutting the sharp cracks into them.
    step = ndimage.gaussian_filter(step, (.76, .84))
    return step * (1. - joint * .54) - joint * .095, joint


def wash(z, joint):
    """Rain follows recesses across one row at a time. A protruding lip sheds some of the flow."""
    flow = np.zeros_like(z)
    for i in range(len(z) - 2, -1, -1):
        previous = flow[i + 1] * np.exp(-.024 - np.maximum(z[i + 1] - z[i], 0.) * 1.6) + .2 + joint[i]
        seek = ndimage.gaussian_filter1d(z[i], 1.3) + .06 * joint[i]
        left = np.clip(.14 + np.diff(seek, prepend=seek[0]) * -1.7, 0, .46)
        right = np.clip(.14 + np.diff(seek, append=seek[-1]) * 1.7, 0, .46)
        flow[i] = previous * (1. - left - right)
        flow[i, 1:] += (previous * right)[:-1]
        flow[i, :-1] += (previous * left)[1:]
    return ramp(4., 19., flow)


def wall():
    # Keep the quarter-metre survey remesh. Four samples per edge resolve the scan under the boat's eye.
    east = np.arange(WEST, EAST + STEP, STEP)
    height = np.r_[np.arange(-2., 12., STEP), np.arange(12., 52.25, .25)]
    coarse = np.arange(-2., 52.25, .25)
    z, steep = section(east[::4], coarse)
    x, y = np.meshgrid(east, height)
    coords = [(y + 2.) * 4, (x - WEST) * 4]
    z, steep = (ndimage.map_coordinates(grid, coords, order=1) for grid in (z, steep))
    projection, joint = fractures(x, y)
    low = y[:, 0] < 12.
    relief, tone = ledges(x[low], y[low], STEP)
    colour = np.ones_like(z)
    colour[low] = tone
    influence = ramp(12., 8., y[low])
    projection[low] += (1.38 * relief + (.51 - projection[low]) * .47) * influence + relief * (1. - influence)
    # The deepest water touches the near-vertical survey here. The underside climbs towards the lake.
    apron = ramp(5.7, 3.4, abs(x - 3704. + y * .18))
    lip = 2.25 + .12 * (x - 3704.) + .28 * noise(x, y, 1.5, 84)
    overhang = apron * ramp(lip, lip + .72, y) * ramp(9., 4., y)
    projection = np.maximum(.02, projection) + overhang * (2.54 + .39 * noise(x, y, 1.9, 91))
    top = np.interp(east, [WEST, 3700., 3719., 3734., EAST], [33., 35., 49., 47., 43.])
    rim = np.minimum.reduce([x - WEST, EAST - x, top - y, y + 2.])
    coverage = ramp(-.3, 1.4, rim) * ramp(.12, .74, steep)
    # Both sides meet inside solid ground. No naked rim remains, even below the lake.
    front = z + (1. - coverage) * 1.35 - coverage * projection
    back = front + ramp(0., 1., np.minimum.reduce([x - WEST, EAST - x, y + 2., 52. - y])) * (z + 3. - front)
    open_ = np.ones_like(front)
    for radius, strength in ((.18, 1.7), (.6, 1.25), (1.8, .74)):
        around = ndimage.gaussian_filter(front, (radius / .125, radius / STEP))
        open_ *= np.exp(-strength * np.maximum(0., front - around))
    open_ *= 1. - .53 * joint
    runoff = wash(front, joint)
    fade = ramp(0., .30, z - front + .5 * coverage)
    return x, y, front, back, np.stack([open_, runoff, colour * .5, fade], -1), coverage


def contacts(x, y, front):
    """Fit short boxes along the exposed outline. Each box also costs a dispatch in the wake pass."""
    rows = []
    for low, high in ((-.125, .3125), (.3125, 1.)):
        band = (y[:, 0] >= low) & (y[:, 0] <= high)
        lake = np.min(front[band], axis=0)
        outline = np.array(LineString(np.column_stack([x[0], lake])).simplify(.035).coords)
        for a, b in zip(outline, outline[1:]):
            dx, dz = b - a
            width = np.hypot(dx, dz)
            # Extend the ends into the next piece so a pointed bow cannot slip through the turn.
            east, south = (a + b) * .5 + np.array([-dz, dx]) * (.12 / width)
            rows.append([east, (low + high) * .5, south, width * .5 + .018, (high - low) * .5,
                         .14, np.arctan2(dz, dx)])
    (OUT / "cliff.json").write_text(json.dumps(np.round(rows, 5).tolist(), separators=(",", ":")))
    print(len(rows), "hull and paddler slices")


if __name__ == "__main__":
    grid = wall()
    OUT.mkdir(exist_ok=True, parents=True)
    write(OUT / "Giessbach.cliff", ORIGIN, *grid)
    contacts(*grid[:3])
