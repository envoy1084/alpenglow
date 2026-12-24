"""Wood stranded on the bank and the apron of gravel below a stream mouth."""

import numpy as np
from scipy.spatial.transform import Rotation

from contacts import vertices


def outlet(shore, stream):
    line = np.array(stream["line"])[:, ::2]
    heights = shore.bank.at(*line.T)
    mouth = np.flatnonzero(heights > 0)[-1]
    return line, mouth


def fan(shore, stream):
    line, mouth = outlet(shore, stream)
    start = line[mouth]
    forward = start - line[mouth - 4]
    forward /= np.linalg.norm(forward)
    side = np.array([-forward[1], forward[0]])
    width = stream["width"]
    # Coarse gravel collects on either side of the outflow. Fine chips wash further.
    rng = shore.rng
    count = int(95 * width)
    reach = min(7., width * 2.6)
    along = rng.uniform(-.9, reach, count)
    across = rng.uniform(-1., 1., count) * (.88 * width + .72 * along)
    x, z = (start + np.outer(along, forward) + np.outer(across, side)).T
    h = shore.bank.at(x, z)
    slope = np.linalg.norm(shore.bank.slope(x, z, .32), axis=1)
    keep = (h > -2.4) & (h < .48) & (slope < .82) & (np.abs(across) > .24 * width - .16 * along)
    size = rng.uniform(.06, .26, count) * (1 - .48 * along / reach)
    shore.place([f"Karst{i:02}" for i in range(8, 12)], x[keep], z[keep], size[keep],
                np.full(keep.sum(), .32), .12, .94)
    print(stream["name"], "fan", start, "stones", keep.sum())


def sunken(shore):
    x, z, h = shore.candidates(.015, -2.75, -.52)
    slope = shore.bank.slope(x, z)
    keep = (np.linalg.norm(slope, axis=1) < .56) & shore.lakeside(x, z)
    # A submerged log rolls downhill until it lies across the slope.
    angle = np.arctan2(slope[keep, 0], slope[keep, 1])
    shore.place(["Trunk", "Trunk", "Driftlog"], x[keep], z[keep],
                shore.rng.uniform(.4, .86, keep.sum()), np.full(keep.sum(), .18), .02, .86, angle)
    print("Sunken logs", keep.sum())


def fallen(shore):
    # The foot of a windthrow is wedged in the bank east of the culvert. +X is the
    # broken top of the snag. The uneven trunk descends into the lake at its outer end.
    foot = np.array([25.45, .12, 264.20])
    rotation = Rotation.from_euler("YZ", [2.16, -.19])
    size = 1.32
    centre = foot - rotation.apply([-2.63, .54, .11]) * size

    def add(name, at, scale, pose):
        shore.records.append((at[None], np.array([scale]), pose.as_quat()[None],
                              np.array([shore.names.index(name)])))

    add("Snag", centre, size, rotation)
    # Seat the sockets inside the measured cross section, with the forks above the lake.
    trunk = vertices("Snag", 0)
    branch = vertices("Branch", 0)
    socket = np.median(branch[branch[:, 2] > .81], axis=0)
    for x, angle, lift, scale in [(-1.1, 1.4, .16, .68), (-.52, -1.07, .35, .77), (.33, 1.83, .48, .88)]:
        section = trunk[abs(trunk[:, 0] - x) < .12]
        base = centre + rotation.apply(np.median(section, axis=0)) * size
        pose = rotation * Rotation.from_euler("YX", [angle, lift])
        add("Branch", base - pose.apply(socket) * scale, scale, pose)
    points = centre + rotation.apply(trunk) * size
    print("Windthrow bounds", points.min(0), points.max(0))
