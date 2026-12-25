"""Fit the open, low forks to the surveyed bank without moving the distant stand."""

import json
import struct
import sys
from functools import cache
from pathlib import Path

import numpy as np
from scipy.spatial import ConvexHull, cKDTree
from scipy.spatial.transform import Rotation

from bank_trees import FORMS, tree
from foliage import RECORD as VERTEX, SNAG, SPRUCE_BARK
from leaves import bank_blades
from plant import KIND, OUT, RECORD
from shelves import WALL, windows

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Shore"))
from contacts import vertices  # noqa: E402
from scatter import Heights  # noqa: E402

INDIVIDUALS = ("", "B", "C", "D")


def ledges(centres):
    """Convex bounds of the boulders and walls near the proposed stems."""
    folder = OUT.parent / "Shore"
    kinds = json.loads((folder / "kinds.json").read_text())
    # Scatter.bin stores a position, size and packed rotation before the kind and six dressing bytes.
    layout = [("p", "<f4", 3), ("s", "<f4"), ("q", "<i2", 4), ("k", "<u2"), ("spare", "V6")]
    rows = np.fromfile(folder / "Scatter.bin", layout, offset=8)
    nearby = cKDTree(centres)
    for i, kind in enumerate(kinds):
        if kind["sort"] != "rock" or "grown" in kind:
            continue
        points = vertices(kind["name"], 0)
        rocks = rows[rows["k"] == i]
        rocks = rocks[np.ptp(points[:, 1]) * rocks["s"] > .48]
        radii = np.linalg.norm(points, axis=1).max() * rocks["s"]
        # Allow five metres to find another seat and seven for the low fork over the lake.
        close = nearby.query(rocks["p"][:, ::2])[0] < radii + 12.
        hull = ConvexHull(points).equations
        for rock, radius in zip(rocks[close], radii[close]):
            normals = Rotation.from_quat(rock["q"]).apply(hull[:, :3])
            yield rock["p"], radius, normals.T, hull[:, 3] * rock["s"]


@cache
def woody_vertices(name):
    # Use the baked vertices. Crown fitting changes the height and bend after the spines are laid out.
    raw = (OUT / f"{name}0.tree").read_bytes()
    size = struct.unpack_from("<I", raw, 4)[0]
    head = json.loads(raw[8:8 + size])
    v = np.frombuffer(raw, VERTEX, head["vertices"], 8 + size)
    layer, sway = v["g"][:, 1:3].T
    # The fixed roots grip the rocks. Only the wood above the root collar should clear them.
    return head["height"], v["p"][(layer >= SPRUCE_BARK) & (layer <= SNAG) & (sway > 0)]


def low_stems(plant):
    variant, species = divmod(int(plant["kind"]) - len(KIND), len(FORMS))
    height, points = woody_vertices(list(FORMS)[species] + INDIVIDUALS[variant])
    wide = .80 + .46 * float(plant["wide"]) / 255.
    points = points * [wide, 1., wide] * (plant["height"] / height)
    points = points[(points[:, 1] >= .12) & (points[:, 1] < 2.1)]
    # One sample per cell. Half the diagonal is covered by the clearance tested below.
    cells = np.unique(np.rint(points / .1), axis=0) * .1
    return Rotation.from_euler("y", plant["heading"] * (2 * np.pi / 255)).apply(cells)


def clear_of_stone(spot, stems, rocks):
    for centre, radius, normals, offsets in rocks:
        points = stems + (spot - centre)
        points = points[np.linalg.norm(points, axis=1) < radius + .10]
        if len(points) and np.any((points @ normals + offsets).max(axis=1) < .10):
            return False
    return True


def slope(shore, x, z):
    dx = shore.at(x + 1, z) - shore.at(x - 1, z)
    dz = shore.at(x, z + 1) - shore.at(x, z - 1)
    return np.hypot(dx, dz) / 2


def fit_to_rocks(near, shore):
    """A dry point on the height survey may still lie inside a boulder added to the bank."""
    rocks = list(ledges(near["place"][:, ::2]))
    centres = np.array([r[0][::2] for r in rocks])
    radii = np.array([r[1] for r in rocks])
    grid = np.mgrid[-20:21, -20:21].reshape(2, -1).T * .25
    grid = grid[np.linalg.norm(grid, axis=1) <= 5.]
    keep = np.ones(len(near), dtype=bool)
    steep = slope(shore, *near["place"][:, ::2].T) > WALL
    for index, plant in enumerate(near):
        foot = plant["place"][::2]
        stems = low_stems(plant)
        distance = np.linalg.norm(centres - foot, axis=1) - radii
        reach = np.linalg.norm(stems[:, ::2], axis=1).max()
        local = [rocks[i] for i in np.flatnonzero(distance < reach + 5.1)]
        if not steep[index] and clear_of_stone(plant["place"], stems, local):
            continue
        # Keep to the same shelf where possible. Never crowd a neighbouring tree to save a shrub.
        trial = foot + grid
        height = shore.at(*trial.T) - .09
        rank = np.linalg.norm(grid, axis=1) + 1.2 * abs(height - plant["place"][1])
        other = np.delete(near["place"][:, ::2], index, 0)
        dry = np.flatnonzero((height > .08) & (height < 2.75) & (slope(shore, *trial.T) <= WALL))
        for j in dry[np.argsort(rank[dry])]:
            spot = np.array([trial[j, 0], height[j], trial[j, 1]])
            if np.linalg.norm(other - trial[j], axis=1).min() >= 3. and clear_of_stone(spot, stems, local):
                plant["place"] = spot
                break
        else:
            keep[index] = False
    return near[keep]


def place():
    plants = np.fromfile(OUT / "Plants.bin", RECORD)
    plants = plants[plants["kind"] < len(KIND)]
    plants["spare"] = 0
    x, y, z = plants["place"].T
    # Only the low infill on the fine shore survey gets a separate close form.
    shore = Heights("Shore")
    bank = shore.covers(x, z) & (y < 3.6) & (plants["height"] < 12)
    lake = np.isin(plants["kind"], [KIND[k] for k in (
        "Overhang", "WillowA", "WillowB", "WillowC", "WillowD", "AlderA", "AlderB", "AlderD",
        "HazelA", "HazelB", "Thicket", "BeechYoung")]) & (plants["closed"] == 102)
    # Lidar points can have the same closure byte as the infill. Keep every surveyed stem.
    measured = np.fromfile(OUT.parent / "Lake/Trees.bin", "<f4").reshape(-1, 8)
    surveyed = cKDTree(measured[:, [0, 2]]).query(plants["place"][bank, ::2])[0] < .001
    bank[bank] &= ~surveyed
    row = np.flatnonzero(bank & lake)
    water = cKDTree(plants["place"][row, ::2])
    bushes = np.isin(plants["kind"], [KIND[k] for k in ("HazelA", "HazelB", "HazelC", "Thicket", "BeechYoung")])
    close = np.flatnonzero(bank & bushes & (plants["hue"] < 182))
    close = close[water.query(plants["place"][close, ::2])[0] < 4.]
    plants["spare"][np.union1d(row, close), 0] = 1

    # The low beech reaches across the little inlet. Leave the pale stones beside the ash exposed.
    # Each tuple gives X, Z, tree, height, heading in degrees from +X towards -Z and individual.
    chosen = [(93.7, 217.65, "BankAsh", 7.8, 137, 0), (100.05, 214.10, "BankBeech", 5.65, 105, 0),
              (103.44, 212.05, "BankHazel", 2.8, 146, 0), (108.81, 207.96, "BankAlder", 6.9, 119, 0),
              (113.7, 206.21, "BankHazel", 3.05, 58, 3), (118.47, 203.67, "BankBeech", 4.15, 154, 2)]
    rng = np.random.default_rng(4167)
    for i in rng.permutation(row):
        if y[i] > 1.4 or plants["height"][i] < 2.1:
            continue
        if any((a - x[i])**2 + (b - z[i])**2 < 4.6**2 for a, b, *_ in chosen):
            continue
        name = rng.choice(list(FORMS))
        height = FORMS[name][2] * rng.uniform(.75, 1.16)
        variant = len(chosen) % len(INDIVIDUALS)
        chosen.append((x[i], z[i], name, height, plants["heading"][i] * (360 / 255), variant))
    near = np.zeros(len(chosen), RECORD)
    for i, (a, b, name, height, heading, variant) in enumerate(chosen):
        near["place"][i] = [a, 0, b]
        near["height"][i] = height
        near["heading"][i] = round(heading / 360 * 255) % 255
        near["kind"][i] = len(KIND) + variant * len(FORMS) + list(FORMS).index(name)
    near["place"][:, 1] = shore.at(*near["place"][:, ::2].T) - .09
    near["closed"] = rng.integers(25, 104, len(near))
    near["light"] = rng.integers(130, 222, len(near))
    near["hue"] = rng.integers(16, 241, len(near))
    near["wide"] = rng.integers(61, 191, len(near))
    near["spare"][:, 0] = 2
    near = fit_to_rocks(near[near["place"][:, 1] > .04], shore)
    near = windows(near)
    near = near[np.argsort(near["place"][:, 0])]
    np.concatenate([plants, near]).tofile(OUT / "Plants.bin")
    print("near", len(near), "distant", np.count_nonzero(plants["spare"][:, 0]))


if __name__ == "__main__":
    bank_blades()
    for variant, suffix in enumerate(INDIVIDUALS):
        for name in FORMS:
            crown = None
            for level in range(4):
                mesh, height = tree(name, level, variant)
                crown = mesh.finish(f"{name}{suffix}{level}.tree", height, .61, crown)
    place()
