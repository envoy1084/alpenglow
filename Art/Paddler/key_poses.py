"""The arm poses in which the shirt is draped and the skin is corrected.

`key_poses.json` holds them for the right arm: the turns of clavicle, shoulder, upper arm, elbow, forearm and hand in the
chest's axes, picked so that no arm in 24 recorded strokes is far from one. The left arm mirrors them.
"""

import json
from pathlib import Path

import numpy as np
import skeleton as sk
from scipy.spatial.transform import Rotation

KEYS = np.array(json.loads(Path(__file__).with_name("key_poses.json").read_text()))
MIRROR = np.array([1, -1, -1, 1])


def slerp(a, b, share):
    return Rotation.from_rotvec((b * a.inv()).as_rotvec() * share) * a


def blend(first, second, share):
    """The arm on its way from one key to the next."""
    pairs = zip(Rotation.from_quat(first), Rotation.from_quat(second))
    return np.array([slerp(a, b, share).as_quat() for a, b in pairs])


def seated():
    return np.tile([0.0, 0, 0, 1], (6, 1))


def skeleton_in(arm, joints):
    """Turns and places of every bone with both arms in the pose `arm`, as `Skeleton.secondary` lays them out."""
    turns = np.tile(np.eye(3), (len(sk.NAMES), 1, 1))
    places = joints.copy()
    for side in "LR":
        r = {b: Rotation.from_quat(arm[b] * (MIRROR if side == "L" else 1)) for b in range(6)}
        chest = Rotation.identity()

        def put(bone, turn, parent):
            turns[bone] = turn.as_matrix()
            places[bone] = places[parent] + turns[parent] @ (joints[bone] - joints[parent])

        bone = {b: sk.arm(side, b) for b in range(6)}
        put(bone[0], r[0], sk.CHEST)
        for b in range(1, 6):
            put(bone[b], r[b], bone[b - 1])
        for name, share in (("scapula", 0.85), ("pectoral", 0.48)):
            i = sk.extra(side, name)
            turns[i] = slerp(chest, r[0], share).as_matrix()
            places[i] = places[bone[0]] + turns[i] @ (joints[i] - joints[bone[0]])
        put(sk.extra(side, "biceps"), slerp(r[1], r[2], 0.92), bone[2])
        put(sk.extra(side, "olecranon"), slerp(r[2], r[3], 0.5), bone[3])
        put(sk.extra(side, "radius"), slerp(r[4], r[5], 0.54), bone[3])
        put(sk.extra(side, "carpal"), slerp(r[4], r[5], 0.78), bone[5])
    return turns, places
