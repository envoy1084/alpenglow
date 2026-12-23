"""How much sky each point of the dressed paddler sees, and how thin the flesh is behind it.

blender -b --python Art/Paddler/shade.py -- FOLDER    reads dressed.npz, writes open.npy and thin.npy
"""

import sys
from pathlib import Path

import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

folder = Path(sys.argv[-1])
data = np.load(folder / "dressed.npz")
place, normal = data["place"], data["normals"]
tree = BVHTree.FromPolygons(place.tolist(), data["triangles"].tolist())
RAYS, REACH = 40, 0.55
k = np.arange(RAYS) + 0.5
turn = np.pi * (1 + 5**0.5) * k
high = np.sqrt(1 - k / RAYS)
fan = np.stack([np.cos(turn) * np.sqrt(k / RAYS), np.sin(turn) * np.sqrt(k / RAYS), high], 1)
open_, thin = np.ones(len(place), np.float32), np.zeros(len(place), np.float32)
for i, (p, n) in enumerate(zip(place, normal)):
    a = np.cross(n, [0, 1, 0] if abs(n[1]) < 0.9 else [1, 0, 0])
    a /= np.linalg.norm(a)
    rays = fan @ np.stack([a, np.cross(n, a), n])
    start = Vector(p + n * 0.0012)
    seen = 0.0
    for d in rays:
        hit = tree.ray_cast(start, Vector(d), REACH)[3]
        seen += 1 if hit is None else min(1, hit / REACH) ** 1.5
    open_[i] = seen / RAYS
    # Of the head only the ears let light through. Behind lids and lips lie hollows in the mesh, not air.
    if data["flesh"][i] and (p[1] < 0.6 or abs(p[0]) > 0.070):
        deep = tree.ray_cast(Vector(p - n * 0.0004), Vector(-n), 0.03)[3]
        thin[i] = 0 if deep is None else max(0, 1 - deep / 0.013)
np.save(folder / "open.npy", open_)
np.save(folder / "thin.npy", thin)
print("SHADE", open_.mean(), thin.mean())
