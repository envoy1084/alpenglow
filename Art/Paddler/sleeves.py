"""What the game needs to keep the upper arm inside its sleeve: how far the skin reaches from the bone in every direction.

The folds of the sleeve are learned and only roughly right, so `keepOut` in Person.metal pushes the cloth off the arm last.
"""

import numpy as np
import skeleton as sk
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene
from hands import unit
from scipy.ndimage import gaussian_filter
from skeleton import step

# Rings along the bone and directions around it, `sleeveRings` and `sleeveTurns` in the game.
RINGS, TURNS = 24, 48
# How far the outside of the cloth stays from the skin.
ROOM = 0.0036


def axes(joints, side):
    """The shoulder, the way to the elbow, and two directions across."""
    root, end = joints[sk.arm(side, sk.SHOULDER)], joints[sk.arm(side, sk.ELBOW)]
    along = unit(end - root)
    first = unit(np.cross(along, [0, 0, 1.0]))
    return root, along, first, np.cross(along, first)


def reach(arm, joints):
    """Header entries for both sides, from the drawn skin of the arms."""
    trunk = [*range(sk.NECK + 1), *(sk.arm(s, sk.CLAVICLE) for s in "LR")]
    trunk += [sk.extra(s, name) for s in "LR" for name in ("scapula", "pectoral")]
    limb = arm.weights[:, trunk].sum(1) < 0.35
    scene = EmbreeScene()
    TriangleMesh(scene, arm.place[arm.triangles[limb[arm.triangles].all(1)]].astype(np.float32))
    turn = np.arange(TURNS) / TURNS * 2 * np.pi
    out = []
    for side in "LR":
        root, along, first, second = axes(joints, side)
        start = root + along * (np.arange(RINGS) / (RINGS - 1) * sk.UPPER_LENGTH)[:, None]
        rays = np.cos(turn)[:, None] * first + np.sin(turn)[:, None] * second
        a = np.repeat(start, TURNS, 0).astype(np.float32)
        b = np.tile(rays, (RINGS, 1)).astype(np.float32)
        far = scene.run(a, b, np.full(len(a), 0.12, np.float32), query="DISTANCE").reshape(RINGS, TURNS)
        far = np.where(far >= 0.119, 0, far)
        far = np.maximum(far, gaussian_filter(far, 1.0, mode=("nearest", "wrap")))
        out.append({"root": root, "along": np.r_[along, sk.UPPER_LENGTH], "first": first, "second": second, "reach": far.round(5).ravel()})
    return [{name: np.round(value, 6).tolist() for name, value in side.items()} for side in out]


def grip(along, under):
    """For the points of a sleeve: whether they are kept out, and how far, both 0 to 1. `under` is how deep a fold lies."""
    return step(0.045, 0.100, along), np.clip((ROOM - under) / 0.01, 0, 1)
