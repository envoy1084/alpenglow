"""Fit the open, low forks to the surveyed bank without moving the distant stand."""

import sys
from pathlib import Path

import numpy as np
from scipy.spatial import cKDTree

from bank_trees import FORMS, tree
from plant import KIND, OUT, RECORD
from leaves import bank_blades

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Shore"))
from scatter import Heights  # noqa: E402

INDIVIDUALS = ("", "B", "C", "D")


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
    near = near[near["place"][:, 1] > .04]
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
