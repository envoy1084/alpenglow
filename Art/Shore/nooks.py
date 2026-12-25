"""Seat ferns and grass on the ledges and in the joints of the rock walls.

python Art/Shore/nooks.py    Run after cliffs.py. Writes Assets/Shore/Nooks.bin, records like those of scatter.py.
"""

import json
import struct
from pathlib import Path

import numpy as np
from scipy import ndimage
from scipy.spatial import cKDTree

from scatter import OUT, after, leaning, noise, turn

KINDS = [k["name"] for k in json.loads((Path(__file__).parent / "kinds.json").read_text())]
# What grows where: name, share, least and greatest size, how far it leans out, how deep it sits in metres.
DAMP = [("Hartstongue", .34, .5, 1.0, .75, .03), ("Malefern", .40, .28, .75, .7, .04), ("Turf", .26, .45, .85, .55, .05)]
DRY = [("Turf", .58, .45, 1.15, .5, .05), ("Sedge", .28, .4, .9, .45, .03), ("Bells", .14, .7, 1.0, .35, .01)]


def wall(path):
    """Points of a wall in metres, the unit normals, and its marks from 0 to 1."""
    raw = path.read_bytes()
    size = struct.unpack("<I", raw[4:8])[0]
    head = json.loads(raw[8:8 + size])
    shape = (head["rows"], head["columns"])
    data = np.frombuffer(raw, np.dtype([("p", "<i2", 4), ("n", "i1", 4), ("m", "u1", 4)]), np.prod(shape), 8 + size)
    place = data["p"][:, :3].reshape(*shape, 3) / 512
    normal = data["n"][:, :3].reshape(*shape, 3) / 127
    cover = data["n"][:, 3].view("u1").reshape(shape) / 255
    return head, place, normal, cover, data["m"].reshape(*shape, 4) / 255


def seats(path, rng):
    head, place, normal, cover, marks = wall(path)
    low = place[..., 1] + head["origin"][1] < 11.8
    lift = place[..., 1] + head["origin"][1]
    # A seat is a hand's breadth that faces up, with the wall rising again behind it.
    flat = ndimage.uniform_filter(normal[..., 1], 3)
    front = ndimage.gaussian_filter(place[..., 2], 2)
    behind = ndimage.shift(front, (-6, 0), order=0, mode="nearest") - front
    joint = 1 - marks[..., 0]
    good = (cover > .8) & low & (lift > .45)
    ledge = good & (flat > .55) & (behind > -.05)
    crack = good & (joint > .62) & (flat > -.1)
    # Rows on top of each other can fold, so chance goes by the area that a cell really has.
    dense = np.where(ledge, .13, np.where(crack, .02, 0.))
    x, z = place[..., 0], place[..., 2]
    along, inward = np.array(head["along"]), np.array([-head["along"][1], head["along"][0]])
    east = head["origin"][0] + x * along[0] + z * inward[0]
    south = head["origin"][2] + x * along[1] + z * inward[1]
    patch = noise(east + lift * .7, south + lift, 5.5, 31)
    dense = dense * np.clip((patch - .42) * 4.5, 0, 1) * np.clip((lift - .4) / .8, .25, 1)
    chosen = np.argwhere(rng.random(dense.shape) < dense)
    rng.shuffle(chosen)
    i, j = chosen.T
    at = np.stack([east, lift, south], -1)[i, j]
    # Neighbours keep a hand between them.
    keep = np.ones(len(at), bool)
    for a, b in cKDTree(at).query_pairs(.17):
        if keep[a]:
            keep[b] = False
    i, j, at = i[keep], j[keep], at[keep]
    out = normal[i, j]
    facing = np.stack([out[:, 0] * along[0] + out[:, 2] * inward[0], out[:, 1],
                       out[:, 0] * along[1] + out[:, 2] * inward[1]], -1)
    damp = np.clip(marks[i, j, 1] * 1.2 + joint[i, j] * .7 - lift[i, j] * .02, 0, 1)
    return at, facing, damp, ledge[i, j], -inward


def plants(path, rng):
    at, facing, damp, ledge, lakewards = seats(path, rng)
    n = len(at)
    wet = rng.random(n) < damp * 1.3
    rows = []
    for table, some in ((DAMP, wet), (DRY, ~wet)):
        pick = rng.choice(len(table), n, p=[t[1] for t in table])
        for k, (name, _, least, most, lean, deep) in enumerate(table):
            mine = np.flatnonzero(some & (pick == k))
            # Only small growth holds in a crack.
            size = least + (most - least) * rng.random(len(mine)) ** 1.6 * np.where(ledge[mine], 1, .45)
            tip = facing[mine] * np.array([1, .2, 1]) * lean + np.array([lakewards[0], 0, lakewards[1]]) * .25 * lean
            up = tip + [0, 1, 0] + rng.normal(0, .10, (len(mine), 3))
            up /= np.linalg.norm(up, axis=1, keepdims=True)
            yaw = rng.uniform(0, 2 * np.pi, len(mine))
            if name == "Turf":
                yaw = np.arctan2(lakewards[0], lakewards[1]) + rng.normal(0, .4, len(mine))
            q = after(leaning(up), turn(np.tile([0., 1., 0.], (len(mine), 1)), yaw))
            rows.append((at[mine] - up * deep, size, q, np.full(len(mine), KINDS.index(name))))
    return [np.concatenate(v) for v in zip(*rows)]


if __name__ == "__main__":
    rng = np.random.default_rng(29)
    place, size, q, kind = (np.concatenate(v) for v in zip(*(plants(p, rng) for p in sorted(OUT.glob("*.cliff")))))
    table = np.zeros(len(place), [("p", "<f4", 3), ("s", "<f4"), ("q", "<i2", 4), ("k", "<u2"), ("r", "<u2"), ("n", "<f4")])
    table["p"], table["s"], table["k"] = place, size, kind
    table["q"] = np.round(q / np.linalg.norm(q, axis=1, keepdims=True) * 32767)
    table["r"] = rng.integers(0, 65536, len(place))
    # Too small to matter from across the bay, whatever their kind reaches elsewhere.
    table["n"] = np.clip(size * 75, 28, 75)
    (OUT / "Nooks.bin").write_bytes(b"ASCT" + struct.pack("<I", len(table)) + table.tobytes())
    print({KINDS[k]: int(c) for k, c in enumerate(np.bincount(kind)) if c}, len(table))
