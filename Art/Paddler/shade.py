"""Short-range occlusion and subsurface transmission for the dressed paddler."""

import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene
from hands import unit
from scipy.spatial import cKDTree

# Cards that let light by.
STRANDS = ("Hair", "Brows", "Lashes", "Tear", "Beard", "Down", "ArmHair")
# Only one of these is worn at a time. The bare arms go with the shirt.
SHIRT, JACKET = ("Shirt", "ShirtFloor"), ("Jacket", "Cuff", "JacketFloor", "Strap", "Case", "Bezel", "Dial", "Lume")


def hem(piece):
    """Rays from the turned edge of thin cloth start inside its fold. It takes its light from the edge beside it."""
    under, open_ = piece.tags["under"], piece.tags["open"]
    outside = under == 0
    near = cKDTree(piece.place[outside]).query(piece.place[~outside])[1]
    share = np.interp(under[~outside], [0.0005, 0.0017], [0.9, 0.45])
    open_[~outside] = np.maximum(open_[~outside], open_[outside][near] * share)


def worn(looks, without):
    scene = EmbreeScene()
    for look, piece in looks.items():
        if look not in STRANDS + without:
            TriangleMesh(scene, piece.place[piece.triangles].astype(np.float32))
    return scene


def bake(looks):
    in_shirt, in_jacket = worn(looks, JACKET), worn(looks, SHIRT)
    for look, piece in looks.items():
        scene = in_jacket if look in JACKET else in_shirt
        place, normal = piece.place, piece.tags["normals"]
        if look in (*STRANDS, "Eye"):
            piece.tags["open"] = np.full(len(place), 1 if look in ("Eye", "Tear") else 0.73)
            continue
        a = unit(np.cross(normal, np.where(np.abs(normal[:, 1:2]) < 0.9, [[0, 1.0, 0]], [[1.0, 0, 0]])))
        b = np.cross(normal, a)
        amount = np.zeros(len(place))
        count = 48 if look in ("Face", "Scalp", "Hands", "Arms") else 24
        start = (place + normal * 0.00065).astype(np.float32)
        for k in np.arange(count) + 0.5:
            angle = np.pi * (1 + np.sqrt(5)) * k
            ray = np.sqrt(k / count) * (a * np.cos(angle) + b * np.sin(angle)) + normal * np.sqrt(1 - k / count)
            reach = np.full(len(place), 0.175, np.float32)
            hit = scene.run(start, ray.astype(np.float32), reach, query="DISTANCE")
            amount += np.clip(hit / 0.175, 0, 1) ** 0.85
        piece.tags["open"] = np.maximum(0.14, amount / count)
        if "under" in piece.tags:
            hem(piece)
        if look in ("Teeth", "Gums"):
            piece.tags["open"] *= 0.22
        if look in ("Face", "Scalp", "Hands", "Arms"):
            start = (place - normal * 0.00024).astype(np.float32)
            depth = scene.run(
                start, -normal.astype(np.float32), np.full(len(place), 0.035, np.float32), query="DISTANCE"
            )
            thin = np.exp(-np.maximum(depth, 0) / 0.009)
            if look not in ("Hands", "Arms"):
                thin *= np.clip((abs(place[:, 0]) - 0.062) / 0.013, 0, 1)
            piece.tags["thin"] = thin
