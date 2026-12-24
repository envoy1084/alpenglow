"""How far skin and cloth stand from plain skinning in each key pose of the arms.

The game skins with dual quaternions, adds these offsets by how near an arm is to each key, and so gets the folds of the
simulated shirt and the shape of a bent arm back (Lewis and others, "Pose Space Deformation", 2000).
"""

import numpy as np
import skeleton as sk
from hands import unit
from key_poses import KEYS, seated, skeleton_in
from scipy.spatial.transform import Rotation

# How wide a key reaches among the directions of the two arm bones.
WIDTH = 0.42


def directions(turns, joints):
    """Where the right upper arm and forearm point, in the axes of the chest."""
    ends = ((sk.UPPER, sk.SHOULDER, sk.ELBOW), (sk.FOREARM, sk.ELBOW, sk.HAND))
    return np.concatenate(
        [turns[sk.arm("R", bone)] @ unit(joints[sk.arm("R", b)] - joints[sk.arm("R", a)]) for bone, a, b in ends]
    )


def carried(weights, turns, places, joints):
    """The turn and the move that skinning gives each point, as `skinned` in Person.metal blends them."""
    real = Rotation.from_matrix(turns).as_quat()
    offset = places - np.einsum("nij,nj->ni", turns, joints)
    w, v = real[:, 3:], real[:, :3]
    dual = 0.5 * np.c_[offset * w + np.cross(offset, v), -(offset * v).sum(1)]
    order = np.argsort(-weights, 1)[:, :8]
    share = np.take_along_axis(weights, order, 1).astype(float)
    share /= share.sum(1, keepdims=True)
    q, d = real[order], dual[order]
    share = share * np.where((q * q[:, :1]).sum(2) < 0, -1, 1)
    q, d = (q * share[..., None]).sum(1), (d * share[..., None]).sum(1)
    size = np.linalg.norm(q, axis=1, keepdims=True)
    q, d = q / size, d / size
    v, w = q[:, :3], q[:, 3:]
    move = 2 * (w * d[:, :3] - d[:, 3:] * v + np.cross(v, d[:, :3]))
    return Rotation.from_quat(q), move


def residual(weights, joints, place, normal, posed, turned):
    """Offsets of places and normals in the seated pose that bring skinning to `posed` in each key."""
    moves, turns = [], []
    for arm, p, n in zip(KEYS, posed, turned):
        turn, move = carried(weights, *skeleton_in(arm, joints), joints)
        moves.append(turn.inv().apply(p - move) - place)
        turns.append(turn.inv().apply(n) - normal)
    return np.stack(moves, 1), np.stack(turns, 1)


def drivers(joints):
    """What the game needs to weigh the keys: their directions, the seated pose first."""
    arms = [seated(), *KEYS]
    keys = [directions(skeleton_in(arm, joints)[0], joints) for arm in arms]
    return {"keys": np.round(keys, 5).tolist(), "width": WIDTH}
