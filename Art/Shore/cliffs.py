"""Rock walls at the water, each a grid along the wall and up it. The rock can go out over the lake as it rises."""

import json
import sys
from dataclasses import dataclass
from functools import cached_property
from pathlib import Path

import numpy as np
from scipy import ndimage
from scipy.spatial import cKDTree
from shapely.geometry import LineString

sys.path.insert(0, str(Path(__file__).resolve().parent))
from cliff_scans import ledges  # noqa: E402
from cliff_tiles import write  # noqa: E402
from scatter import Bank, OUT, ROOT, noise  # noqa: E402

STEP = .0625
WIDE, TALL = 64., 52.
GROUND = Bank()
STREAMS = json.loads((ROOT / "Assets/Lake/Streams.json").read_text())


@dataclass
class Wall:
    name: str
    x: float
    z: float
    into: tuple  # the way into the rock, east and south
    seed: int
    dip: float  # how far a bed climbs along each metre of the wall
    beds: float = 1.  # thickness of the beds against those of the slabs west of Giessbach
    # Where a roof stands out: along the wall, half its width, height of its lip, and how far.
    roof: tuple | None = None

    @cached_property
    def axes(self):
        south = np.array(self.into) / np.hypot(*self.into)
        return np.array([south[1], -south[0]]), south

    @property
    def origin(self):
        return np.array([self.x, 25., self.z])

    def world(self, along, inward):
        a, b = self.axes
        return self.x + along * a[0] + inward * b[0], self.z + along * a[1] + inward * b[1]


WALLS = [
    Wall("Slabs", 3719, -2288, (0, 1), 0, .27, roof=(-15, 5.7, 2.25, 2.54)),
    Wall("North", 3790, -2298, (.18, .98), 1, -.11, 1.5, (6, 9, 2.5, 3.1)),
    Wall("Bay", 3856, -2322, (.49, .87), 9, -.3, .8, (12, 5, 2, 1.6)),
    Wall("Headland", 3927, -2322, (-.4, .92), 2, .42, .8),
    Wall("Cove", 4009, -2300, (-.49, .87), 3, .12, 1.2, (-9, 4.5, 1.9, 1.8)),
    Wall("Plates", 4080, -2304, (.07, 1), 10, .45, .9),
    Wall("Border", 4135, -2309, (.31, .95), 11, .3, 1.1),
    Wall("Corner", 3656, -2247, (.94, .34), 12, .15, 1.2),
    Wall("Step", 3620, -2192, (.82, .57), 4, -.3, .7),
    Wall("Mouth", 3470, -2076, (.57, .82), 5, .2, .9),
    Wall("Stream", 340, -2, (.68, .74), 6, -.22, 1.1),
    Wall("Culvert", 86, 235, (.54, .84), 13, .25, .8),
    Wall("Narrows", 756, -319, (.55, .83), 14, .3),
    Wall("Gool", 809, -362, (.43, .9), 7, .08, 1.4, (4, 5, 2.1, 1.5)),
    Wall("Seeburg", -786, 444, (.63, .78), 8, .35, .6),
    Wall("West", -2425, 1718, (.67, .74), 15, .31, 1.3),
    Wall("Elbow", -2336, 1618, (.85, .52), 16, .24, .8),
    Wall("Landslip", 1175, -677, (.45, .89), 17, -.17),
    Wall("Shoulder", 1321, -772, (.64, .77), 18, .28, 1.3),
    Wall("Flank", 1596, -958, (.61, .79), 19, .19, .8),
    Wall("Hohflue", 1656, -999, (.63, .78), 20, .23, 1.4),
    Wall("Brow", 1715, -1039, (.45, .89), 21, .3, .9),
    Wall("Nose", 1799, -1082, (.56, .83), 22, .37, 1.2),
    Wall("Cleft", 2065, -1205, (.61, .79), 23, -.13),
    Wall("Foot", 2149, -1282, (.61, .79), 24, -.2, .7),
    Wall("Buttress", 4186, -2350, (.8, .61), 25, .22, 1.2),
    Wall("Reef", 4295, -2407, (.3, .95), 26, .34, .8),
    Wall("Spur", 4329, -2451, (.83, .56), 27, .4, 1.1),
    Wall("Curtain", 4424, -2515, (.23, .97), 28, .26, 1.4),
    Wall("Pillar", 4487, -2530, (.52, .85), 29, .21, .9),
    Wall("Bastion", 4535, -2566, (.66, .75), 30, .29, 1.2),
    Wall("East", 4582, -2589, (.4, .92), 31, .33, .7),
]


def ramp(a, b, value):
    t = np.clip((value - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def section(wall, x, y):
    """Intersect horizontal cuts with the lake side of the half-metre survey."""
    south = np.arange(-14., 48., .125)
    profile = np.maximum.accumulate(GROUND.at(*wall.world(*np.meshgrid(x, south))), 0)
    z = np.column_stack([np.interp(y, column, south) for column in profile.T])
    east = np.broadcast_to(x, z.shape)
    dx, dz = GROUND.slope(*wall.world(east, z), .5).transpose(2, 0, 1)
    steep = np.hypot(dx, dz) > np.tan(np.radians(50.))
    # Join narrow steps between two steep faces, leaving slopes of soil in the survey.
    core = ndimage.binary_closing(steep, np.ones((9, 7)), border_value=1)
    return z, ndimage.gaussian_filter(core.astype(float), 1.6), profile[-1]


def fractures(wall, x, y):
    rng = np.random.default_rng(1874 + wall.seed)
    shift = 97 * wall.seed
    bent = y + wall.dip * x + 1.3 * noise(x, y, 7., 31 + shift) + .26 * noise(x, y, 1.4, 39 + shift)
    planes = -34 + np.cumsum(rng.uniform(.4, 3., 120) * wall.beds)
    bed = np.searchsorted(planes, bent)
    distance = np.minimum(bent - planes[bed - 1], planes[bed] - bent)

    def joints(line, seed, width):
        cuts = -119 + np.cumsum(rng.uniform(width * .48, width * 1.52, 100))
        line = line + 1.1 * noise(x, y, 3.7, seed + shift) + .22 * noise(x, y, .57, seed + 40 + shift)
        index = np.searchsorted(cuts, line)
        return index, np.minimum(line - cuts[index - 1], cuts[index] - line)

    a, first = joints(x + .32 * y, 50, 4.7)
    b, second = joints(x - .67 * y, 51, 7.9)
    # Only some fractures run through to the next bed. The rest die out at a change in hardness.
    seams = ramp(.13, .01, distance) * ramp(.19, .62, noise(x, y, 2.3, 41 + shift))
    shear = ramp(.15, .01, first) * ramp(.27, .67, noise(x, y, 3.6, 42 + shift))
    split = ramp(.10, .01, second) * ramp(.44, .76, noise(x, y, 3., 43 + shift))
    block = rng.uniform(0., 1.2, (120, 100, 100))[bed, a, b]
    joint = np.maximum(seams, np.maximum(shear, split))
    step = block * .68 + rng.uniform(0., 1.2, 120)[bed] * .32
    # Ease abrupt steps between contiguous blocks before cutting the sharp cracks into them.
    step = ndimage.gaussian_filter(step, .5)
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


def besides_water(wall, x, z):
    """Where a stream runs, its bed stays as surveyed: the water was poured over that."""
    clear = np.ones_like(x)
    for stream in STREAMS:
        line = np.array(stream["line"])[:, [0, 2]]
        near = line[np.hypot(*(line - [wall.x, wall.z]).T) < 60.]
        if len(near):
            away, _ = cKDTree(near).query(np.stack(wall.world(x, z), -1))
            clear *= ramp(stream["width"] * .5 + .3, stream["width"] * .5 + 2.2, away)
    return clear


def raise_(wall):
    # Keep the quarter-metre survey remesh. Four samples per edge resolve the scan under the boat's eye.
    east = np.arange(-WIDE / 2, WIDE / 2 + STEP, STEP)
    height = np.r_[np.arange(-2., 12., STEP), np.arange(12., TALL + .25, .25)]
    coarse = np.arange(-2., TALL + .25, .25)
    z, steep, top = section(wall, east[::4], coarse)
    x, y = np.meshgrid(east, height)
    coords = [(y + 2.) * 4, (x + WIDE / 2) * 4]
    z, steep = (ndimage.map_coordinates(grid, coords, order=1) for grid in (z, steep))
    # Rows over the top of the ground all lie on its edge.
    top = np.interp(east, east[::4], top)
    y = np.minimum(y, np.maximum(top - .2, 0.))
    projection, joint = fractures(wall, x, y)
    # Higher up the rows stand four times as far apart. A crack that crosses them would tear into teeth.
    high = height >= 11.
    projection[high], joint[high] = (ndimage.gaussian_filter(grid[high], (.6, 2.4)) for grid in (projection, joint))
    low = height < 12.
    relief, tone = ledges(x[low], np.broadcast_to(height[low, None], x[low].shape), STEP, wall.seed)
    colour = np.ones_like(z)
    colour[low] = tone
    influence = ramp(12., 8., y[low])
    projection[low] += (.86 * relief + (.3 - projection[low]) * .2) * influence + relief * (1. - influence)
    # Towards the rim the blocks sink back into the face, or a straight ledge would mark where the cut ends.
    ragged = 7. * (noise(x, y, 6., 57 + wall.seed) - .5)
    inside = np.minimum(WIDE / 2 - abs(x), np.minimum(TALL - 3. - y, 40.)) + ragged
    projection *= ramp(1., 11., inside)
    projection = np.maximum(.02, projection)
    if wall.roof:
        # Deep water touches a near-vertical survey here. The underside climbs towards the lake.
        middle, half, lip, out = wall.roof
        apron = ramp(half, half * .6, abs(x - middle + y * .18))
        lip = lip + .12 * (x - middle) + .28 * noise(x, y, 1.5, 84)
        overhang = apron * ramp(lip, lip + .72, y) * ramp(9., 4., y)
        projection += overhang * (out + .39 * noise(x, y, 1.9, 91))
    rim = np.minimum.reduce([x + WIDE / 2, WIDE / 2 - x, np.minimum(top, TALL - 3.) - y, y + 2.])
    coverage = ramp(-.3, 1.4, rim) * ramp(.12, .74, steep) * besides_water(wall, x, z)
    # Both sides meet inside solid ground. No naked rim remains, even below the lake.
    front = z + (1. - coverage) * 1.35 - coverage * projection
    back = front + ramp(0., 1., np.minimum.reduce([x + WIDE / 2, WIDE / 2 - x, y + 2., np.maximum(0., TALL - height[:, None]) + 0. * y])) * (z + 3. - front)
    open_ = np.ones_like(front)
    for radius, strength in ((.18, 1.7), (.6, 1.25), (1.8, .74)):
        around = ndimage.gaussian_filter(front, (radius / .125, radius / STEP))
        open_ *= np.exp(-strength * np.maximum(0., front - around))
    open_ *= 1. - .53 * joint
    runoff = wash(front, joint)
    fade = ramp(0., .30, z - front + .5 * coverage)
    return x, y, front, back, np.stack([open_, runoff, colour * .5, fade], -1), coverage


def contacts(wall, x, y, front):
    """Fit short boxes along the exposed outline. Each box also costs a dispatch in the wake pass."""
    rows = []
    for low, high in ((-.125, .3125), (.3125, 1.)):
        band = (y[:, 0] >= low) & (y[:, 0] <= high)
        lake = np.min(front[band], axis=0)
        outline = np.array(LineString(np.column_stack([x[0], lake])).simplify(.035).coords)
        for a, b in zip(outline, outline[1:]):
            a, b = np.array(wall.world(*a)), np.array(wall.world(*b))
            dx, dz = b - a
            width = np.hypot(dx, dz)
            # Extend the ends into the next piece so a pointed bow cannot slip through the turn.
            east, south = (a + b) * .5 + np.array([-dz, dx]) * (.12 / width)
            rows.append([east, (low + high) * .5, south, width * .5 + .018, (high - low) * .5,
                         .14, np.arctan2(dz, dx)])
    print(len(rows), "hull and paddler slices")
    return np.round(rows, 5).tolist()


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True, parents=True)
    slices = []
    for wall in WALLS:
        print(wall.name)
        grid = raise_(wall)
        write(OUT / f"{wall.name}.cliff", wall, *grid)
        slices += contacts(wall, *grid[:3])
    (OUT / "cliff.json").write_text(json.dumps(slices, separators=(",", ":")))
