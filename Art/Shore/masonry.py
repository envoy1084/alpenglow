"""Lay a dry-stone wall from the limestone scan: the module the village's banks are held with. Run after stock.py.

Writes Wall.model to Assets/Shore: 3 m long, 2.1 m high, faced towards +Z.
"""

import json
import struct

import numpy as np

import stock

LONG, HIGH, DEEP = 3.0, 2.1, 0.55


def scan(name, level):
    raw = (stock.OUT / f"{name}.model").read_bytes()
    size = struct.unpack("<I", raw[4:8])[0]
    head = json.loads(raw[8:8 + size])
    kind = np.dtype([("p", "<f4", 3), ("n", "<i2", 2), ("t", "<f4", 2)])
    table = np.frombuffer(raw[8 + size:8 + size + 24 * head["vertices"]], kind)
    faces = np.frombuffer(raw[8 + size + 24 * head["vertices"]:], "<u4")
    part = head["parts"][level]
    faces = faces[part["start"]:part["start"] + part["count"]].reshape(-1, 3)
    used, faces = np.unique(faces, return_inverse=True)
    table = table[used]
    e = table["n"] / 32767.0
    n = np.dstack([e[:, 0], e[:, 1], 1 - np.abs(e).sum(1)])[0]
    under = np.maximum(-n[:, 2], 0)
    n[:, :2] += np.where(n[:, :2] >= 0, -1, 1) * under[:, None]
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    return np.concatenate([table["p"], n, table["t"]], 1).astype(float), faces.reshape(-1, 3).astype(np.uint32)


def stones(rng):
    """Middle and size of each stone, in courses that never line up."""
    y = -0.25
    while y < HIGH - 0.12:
        tall, x = rng.uniform(0.2, 0.36), -LONG / 2 - rng.uniform(0, 0.4)
        while x < LONG / 2:
            long = tall * rng.uniform(1.0, 2.6)
            high = tall * rng.uniform(0.88, 1.06)
            # The wall leans back into the bank.
            yield np.array([x + long / 2, y, -y * 0.12 + rng.uniform(-0.035, 0.035)]), np.array([long, high, DEEP])
            x += long
        y += tall * 0.94


def wall(seed=3):
    rng = np.random.default_rng(seed)
    points, faces, count = [], [], 0
    source, corners = scan("Wedge", 2)
    low, high = source[:, :3].min(0), source[:, :3].max(0)
    for middle, size in stones(rng):
        part, order = source.copy(), corners.copy()
        turn = int(rng.integers(0, 4))
        scaled = (part[:, :3] - (low + high) / 2) / (high - low)
        # Any of four sides can be the face. Swapping axes changes the winding.
        axes, sign = [([0, 1, 2], [1, 1, 1]), ([0, 1, 2], [-1, 1, -1]), ([0, 2, 1], [1, 1, 1]), ([0, 2, 1], [-1, 1, 1])][turn]
        scaled = scaled[:, axes] * sign
        grow = size * [1.10, 1.22, 1.1]
        normal = part[:, 3:6][:, axes] * sign / grow
        # A mason squares the stones, so push the scan part of the way out to its box.
        square = np.abs(scaled).max(1, keepdims=True) / (np.linalg.norm(scaled, axis=1, keepdims=True) + 1e-6)
        scaled *= 1 + 0.55 * (0.5 / (np.abs(scaled).max(1, keepdims=True) + 1e-6) - 1) * square
        lean = rng.normal(0, 0.035)
        spun = scaled * grow
        spun[:, :2] = spun[:, :2] @ np.array([[np.cos(lean), np.sin(lean)], [-np.sin(lean), np.cos(lean)]])
        part[:, :3] = spun + middle + [0, size[1] / 2, -DEEP / 2]
        part[:, 3:6] = normal / np.linalg.norm(normal, axis=1, keepdims=True)
        points.append(part)
        # Nobody sees behind it.
        shown = part[order, 5].mean(1) > -0.25
        faces.append(order[shown] + count)
        count += len(part)
    return np.concatenate(points).astype(np.float32), np.concatenate(faces).astype(np.uint32)


if __name__ == "__main__":
    stock.write_model("Wall", [wall()] * 3, "Wedge")
