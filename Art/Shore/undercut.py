"""Roots and litter on the lowest wooded shelves of the bank."""

import numpy as np
from scipy.spatial.transform import Rotation

from contacts import vertices
from heaps import record
from stock import OUT


def undercut(shore, table):
    # Plants.bin from Art/Forest/plant.py. The shorter trees in bank.py get their own modelled feet.
    plants = np.fromfile(OUT.parent / "Forest/Plants.bin", [("p", "<f4", 3), ("height", "<f4"), ("crown", "V8")])
    x, y, z = plants["p"].T
    near = (plants["height"] >= 12.) & (y > -1.5) & (y < 4.) & (x > -6300.) & (x < 4160.)
    near &= shore.lakeside(x, z)
    x, z, tall = x[near], z[near], plants["height"][near]
    height = shore.bank.at(x, z)
    slope = shore.bank.slope(x, z, .65)
    grade = np.linalg.norm(slope, axis=1)
    keep = (height > .32) & (height < 4.) & (grade < 1.35)
    rng = np.random.default_rng(3014)
    rows = []
    for i in np.flatnonzero(keep):
        centre = np.array([x[i], z[i]])
        angle = np.arctan2(*-slope[i])
        if height[i] < 2.35 and grade[i] > .46:
            # The scan falls 1.45 m over 2.3 m in +Z. Match that slope to the lip below the trunk.
            size = np.clip(tall[i] * .032, .39, .79)
            pose = Rotation.from_euler("YX", [angle + rng.uniform(-.14, .14), np.arctan(grade[i]) - .56])
            socket = pose.apply([0, .83, -.29]) * size
            base = [x[i], height[i], z[i]] - socket
            # The scan includes soil between roots. Sink the bed, leaving the ridges proud.
            u, v, w = (base + pose.apply(vertices("Tangle", 2)) * size).T
            exposed = v - shore.bank.at(u, w)
            base[1] -= max(np.quantile(exposed, .68), exposed.max() - .32)
            rows.append(("Tangle", base, size, pose.as_quat(), 48.))
        else:
            # Start each run inside the trunk, then disappear into soil below the flare.
            for a in angle + rng.uniform(-1.6, 1.6, rng.integers(3, 6)):
                way = np.array([np.sin(a), np.cos(a)])
                size = rng.uniform(.28, .51)
                end = centre + way * size * 1.7
                drop = height[i] - shore.bank.at(*end[:, None])[0]
                pitch = np.arctan2(drop + .10, 1.7 * size)
                pose = Rotation.from_euler("YX", [a, pitch])
                base = np.array([x[i], height[i] + .025, z[i]]) - pose.apply([0, 0, -.83]) * size
                rows.append(("Root", base, size, pose.as_quat(), 28.))

        # Small patches leave bare soil between trunks. Keep leaf litter above the wet band.
        sites = centre + rng.uniform(-1., 1., (6, 2))
        foot = shore.bank.at(*sites.T)
        across = shore.bank.slope(*sites.T, .3)
        for j, (u, v) in enumerate(sites):
            rise = np.linalg.norm(across[j])
            if foot[j] < .36 or rise > .8:
                continue
            pose = Rotation.from_euler("YXY", [np.arctan2(*-across[j]), np.arctan(rise), rng.uniform(0, 6.28)])
            if j < 3:
                name, sink, size = "Litter", .018, rng.uniform(.42, .74)
            elif j < 5:
                name, sink, size = "Twig", .024, rng.uniform(.48, .97)
            elif rng.random() < .31:
                name, sink, size = "Bramble", .05, rng.uniform(.46, .78)
            else:
                continue
            rows.append((name, [u, foot[j] - sink, v], size, pose.as_quat(), 25.))
    print("Rooted trees", keep.sum(), "roots and litter", len(rows))
    return np.concatenate([table, record(shore, rows, table.dtype)])
