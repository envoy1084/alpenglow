"""The arms in 24 strokes of the game, from which the shirt's folds and the shape of bent arms are learned.

`stroke_poses.npz` was recorded from `Body.turns` at 15 frames a second: for each frame the left and the right arm, each as
turns of clavicle, shoulder, upper arm, elbow, forearm and hand in the chest's axes. The left arm is stored mirrored.
"""

from pathlib import Path

import numpy as np
import skeleton as sk
from scipy.spatial.transform import Rotation

MIRROR = np.array([1, -1, -1, 1])
SEATED = np.tile([0.0, 0, 0, 1], (2, 6, 1))


def recorded():
    """One array of frames x sides x bones x quaternion for each stroke."""
    data = np.load(Path(__file__).with_name("stroke_poses.npz"))
    arms = data["arms"] / 32767
    return np.split(arms / np.linalg.norm(arms, axis=-1, keepdims=True), data["ends"][:-1])


def slerp(a, b, share):
    return Rotation.from_rotvec((b * a.inv()).as_rotvec() * share) * a


def blend(first, second, share):
    """Both arms on their way from one pose to the next."""
    a, b = (Rotation.from_quat(np.reshape(q, (-1, 4))) for q in (first, second))
    return slerp(a, b, share).as_quat().reshape(np.shape(first))


def skeleton_in(arms, joints):
    """Turns and places of every bone with the arms like this, as `Skeleton.secondary` lays them out."""
    turns = np.tile(np.eye(3), (len(sk.NAMES), 1, 1))
    places = joints.copy()
    for side, arm in zip("LR", arms):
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
        # The palm and the fingers go with the hand.
        for name in ("palm", *(f"{f}.{i}" for f in sk.DIGITS for i in (1, 2, 3))):
            put(sk.extra(side, name), r[5], bone[5])
    return turns, places
