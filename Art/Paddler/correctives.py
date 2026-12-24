"""Learns how skin and cloth stand off from plain skinning, from many frames of real strokes.

The game skins with dual quaternions and then adds a few shapes, weighted by where each arm points. The shapes are the least
squares fit to the simulated frames. This is pose space deformation (Lewis and others, 2000) with learned shapes, close to
what Unreal's ML Deformer does with its morph targets.
"""

import numpy as np
import skeleton as sk
from hands import unit
from scipy.cluster.vq import kmeans2
from scipy.spatial.transform import Rotation
from skeleton import step
from stroke_poses import SEATED, recorded, skeleton_in

# Shapes, `PoseKeys.count` in the game. How wide a key reaches among the directions of the two arm bones.
COUNT, WIDTH = 24, 0.33
# Within this distance of the middle both arms count.
MIDDLE = 0.06


def directions(arm, joints):
    """Where the upper arm and the forearm point, in the axes of the chest, for an arm stored as a right one."""
    ends = ((sk.UPPER, sk.SHOULDER, sk.ELBOW), (sk.FOREARM, sk.ELBOW, sk.HAND))
    built = [unit(joints[sk.arm("R", b)] - joints[sk.arm("R", a)]) for _, a, b in ends]
    return np.concatenate([Rotation.from_quat(arm[..., e[0], :]).apply(v) for e, v in zip(ends, built)], -1)


class Keys:
    """Poses spread over all that the arms do. The seated one comes first and needs no shape."""

    def __init__(self, joints):
        self.joints = joints
        poses = directions(np.concatenate(recorded()).reshape(-1, 6, 4), joints)
        self.seated = directions(SEATED, joints)[:1]
        rng = np.random.default_rng(3)
        # Rare poses weigh as much as common ones.
        cell = np.unique(np.round(poses / 0.12), axis=0, return_index=True)[1]
        centres, _ = kmeans2(poses[cell], COUNT, minit="++", seed=rng, iter=60)
        self.places = np.vstack([self.seated, centres])

    def shares(self, arm):
        apart = ((directions(arm, self.joints)[:, None] - self.places) ** 2).sum(-1)
        near = np.exp(-apart / (2 * WIDTH**2))
        return (near / np.maximum(near.sum(1, keepdims=True), 1e-6))[:, 1:]

    def header(self):
        return {"keys": np.round(self.places, 5).tolist(), "width": WIDTH}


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


class Lesson:
    """Fits the shapes of one mesh. `arms` holds both arms in each frame to learn from."""

    def __init__(self, keys, weights, place, arms):
        self.keys, self.weights, self.place, self.arms = keys, weights, place, arms
        self.moves = [carried(weights, *skeleton_in(a, keys.joints), keys.joints) for a in arms]
        left, right = keys.shares(arms[:, 0]), keys.shares(arms[:, 1])
        level = np.round(step(-MIDDLE, MIDDLE, place[:, 0]) * 16).astype(int)
        self.groups = [(level == k, left * (1 - k / 16) + right * k / 16) for k in np.unique(level)]

    def back(self, frame, place):
        """A place in some frame, undone to the seated pose."""
        turn, move = self.moves[frame]
        return turn.inv().apply(place - move)

    def turned_back(self, frame, normal):
        return self.moves[frame][0].inv().apply(normal)

    def fit(self, targets, rest):
        """Shapes for `targets`, frames x points x 3 in the seated pose, measured from `rest`."""
        shapes = np.empty((len(rest), COUNT, 3), np.float32)
        for mine, shares in self.groups:
            gram = shares.T @ shares + 2e-4 * len(shares) * np.eye(COUNT)
            wanted = (targets[:, mine] - rest[mine]).reshape(len(targets), -1)
            shapes[mine] = np.linalg.solve(gram, shares.T @ wanted).reshape(COUNT, -1, 3).transpose(1, 0, 2)
        return shapes

    def shown(self, frame, shapes):
        """What the game will draw in a frame."""
        still = self.place.copy()
        for mine, shares in self.groups:
            still[mine] += np.einsum("k,nkd->nd", shares[frame], shapes[mine])
        turn, move = self.moves[frame]
        return turn.apply(still) + move
