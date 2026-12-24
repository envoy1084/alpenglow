"""The trunk and arms of the sculpt in any pose of the game's skeleton.

Bones move the sculpt linearly, which pinches at the joints. Delta mush then puts the volume back: the posed surface is
smoothed, and the detail that smoothing takes out of the standing sculpt is added again in local axes
(Mancewicz and others, "Delta Mush", 2014).
"""

import numpy as np
import skeleton as sk
from hands import unit
from scipy.sparse import coo_matrix, diags
from scipy.spatial.transform import Rotation
from skeleton import step

# Joints of the standing sculpt, right side, from the crowd's rig.
STANDING = {
    "trunk": np.array([[0, 0.92, 0.0], [0, 1.03, 0.03], [0, 1.16, 0.035], [0, 1.29, 0.04], [0, 1.49, 0.03]]),
    "clavicle": np.array([0.028, 1.435, -0.015]),
    "shoulder": np.array([0.185, 1.415, 0.015]),
    "elbow": np.array([0.302, 1.145, 0.003]),
    "wrist": np.array([0.388, 0.915, -0.065]),
}
ARM = [sk.SHOULDER, sk.UPPER, sk.ELBOW, sk.FOREARM, sk.HAND]
PARENTS = {sk.SHOULDER: sk.CLAVICLE, sk.UPPER: sk.SHOULDER, sk.ELBOW: sk.UPPER, sk.FOREARM: sk.ELBOW, sk.HAND: sk.FOREARM}


def smoother(quads, count, rounds):
    ends = np.stack([quads, np.roll(quads, -1, 1)], -1).reshape(-1, 2)
    ends = np.unique(np.vstack([ends, ends[:, ::-1]]), axis=0)
    link = coo_matrix((np.ones(len(ends)), ends.T), (count, count)).tocsr()
    average = diags(1 / np.maximum(np.asarray(link.sum(1)).ravel(), 1)) @ link

    def smooth(place):
        for _ in range(rounds):
            place = 0.5 * place + 0.5 * (average @ place)
        return place

    first = np.zeros(count, int)
    first[ends[:, 0]] = ends[:, 1]
    return smooth, first


def axes(place, quads, first):
    """Local axes on a surface: along an edge, across it, and out."""
    a, b, c, d = (place[quads[:, k]] for k in range(4))
    face = np.cross(c - a, d - b)
    out = np.stack([np.bincount(quads.ravel(), np.repeat(face[:, k], 4), len(place)) for k in range(3)], 1)
    out = unit(out + 1e-14)
    along = place[first] - place
    along = unit(along - out * (along * out).sum(1, keepdims=True))
    return np.stack([along, np.cross(out, along), out], -1)


def aligned(a, b, c, d):
    """The turn that takes direction `a` to `b`, and as nearly as it can `c` to `d`."""
    return sk.frame(b, d) @ sk.frame(a, c).T


class Bone:
    """Takes standing places to seated ones: a turn about a joint, and a stretch along the bone."""

    def __init__(self, turn, joint, seat, along=None, stretch=1.0):
        matrix = np.eye(3)
        if along is not None:
            matrix += (stretch - 1) * np.outer(along, along)
        self.matrix = turn @ matrix
        self.offset = seat - self.matrix @ joint


class Figure:
    """`grip` holds the turn, centre and seat of each closed hand from body.py."""

    def __init__(self, sculpt, grip, joints):
        place, quads, uv = sculpt["place"], sculpt["quads"], sculpt["uv"]
        tile = np.floor(uv.mean(1)).astype(int)
        middle = place[quads].mean(1)
        mine = (tile[:, 0] == 3) | (tile[:, 0] == 2) | (np.isin(tile[:, 0], (0, 1)) & (tile[:, 1] % 2 == 1))
        mine |= (tile[:, 0] == 0) & (middle[:, 1] < 1.50)
        self.ids, quads = np.unique(quads[mine], return_inverse=True)
        self.quads = quads.reshape(-1, 4)
        self.uv, self.tile = uv[mine], tile[mine]
        self.rest = place[self.ids].copy()
        self.trunk = np.zeros(len(self.rest), bool)
        self.trunk[self.quads[self.tile[:, 1] % 2 == 1]] = True
        self.joints = joints
        self.smooth, self.first = smoother(self.quads, len(self.rest), 70)
        soft = self.smooth(self.rest)
        self.detail = np.einsum("nji,nj->ni", axes(soft, self.quads, self.first), self.rest - soft)
        self.bones = self.seat(grip)
        self.weights = self.bind()

    def seat(self, grip):
        bones = {}
        trunk, seats = STANDING["trunk"], self.joints[sk.PELVIS : sk.NECK + 1]
        for k, bone in enumerate(range(sk.PELVIS, sk.NECK)):
            a, b = trunk[k + 1] - trunk[k], seats[k + 1] - seats[k]
            across = np.array([1.0, 0, 0])
            turn = aligned(a, b, across, across)
            bones[bone] = Bone(turn, trunk[k], seats[k], unit(a), np.linalg.norm(b) / np.linalg.norm(a))
        bones[sk.NECK] = Bone(np.eye(3), trunk[-1], seats[-1])
        for side, sign in zip("LR", (-1, 1)):
            flip = np.array([sign, 1, 1])
            root, shoulder, elbow, wrist = (STANDING[k] * flip for k in ("clavicle", "shoulder", "elbow", "wrist"))
            seat = {b: self.joints[sk.arm(side, b)] for b in range(6)}
            to = seat[sk.SHOULDER]
            bones[sk.arm(side, sk.CLAVICLE)] = Bone(
                bones[sk.CHEST].matrix, shoulder, to
            )
            upper, lower = elbow - shoulder, wrist - elbow
            hinge, seated = np.cross(upper, lower), np.cross(seat[sk.ELBOW] - to, seat[sk.HAND] - seat[sk.ELBOW])
            long = sk.UPPER_LENGTH / np.linalg.norm(upper), sk.LOWER_LENGTH / np.linalg.norm(lower)
            whole = aligned(upper, seat[sk.ELBOW] - to, hinge, seated)
            # The ball of the shoulder turns the shortest way. The twist builds up on the way to the elbow.
            plain = shortest(unit(upper), unit(seat[sk.ELBOW] - to))
            half = between(plain, whole, 0.5)
            lower_turn = aligned(lower, seat[sk.HAND] - seat[sk.ELBOW], hinge, seated)
            hand = grip["turn"][side]
            palm = Bone(hand, grip["centre"][side], grip["seat"][side])
            parts = {
                sk.SHOULDER: Bone(plain, shoulder, to, unit(upper), long[0]),
                sk.UPPER: Bone(half, shoulder, to, unit(upper), long[0]),
                sk.ELBOW: Bone(lower_turn, elbow, seat[sk.ELBOW], unit(lower), long[1]),
                sk.FOREARM: Bone(
                    between(lower_turn, about(hand @ lower_turn.T, unit(seat[sk.HAND] - seat[sk.ELBOW])) @ lower_turn, 0.5),
                    elbow, seat[sk.ELBOW], unit(lower), long[1],
                ),
                sk.HAND: palm,
            }
            for bone, part in parts.items():
                bones[sk.arm(side, bone)] = part
            bones[sk.extra(side, "biceps")] = Bone(whole, shoulder, to, unit(upper), long[0])
            middle = between(whole, lower_turn, 0.5)
            bones[sk.extra(side, "olecranon")] = Bone(middle, elbow, seat[sk.ELBOW])
            radius = about(hand @ lower_turn.T, unit(seat[sk.HAND] - seat[sk.ELBOW])) @ lower_turn
            bones[sk.extra(side, "radius")] = Bone(
                between(lower_turn, radius, 0.8), elbow, seat[sk.ELBOW], unit(lower), long[1]
            )
            bones[sk.extra(side, "carpal")] = Bone(between(radius, hand, 0.5), wrist, seat[sk.HAND])
            for name in ("scapula", "pectoral"):
                bones[sk.extra(side, name)] = bones[sk.arm(side, sk.CLAVICLE)]
        return bones

    def bind(self):
        """Skin weights in the standing pose, by where each point lies along the trunk and the arm."""
        p = self.rest
        weights = sk.weights(len(p))
        y = p[:, 1]
        spine, ribs, chest = step(0.97, 1.09, y), step(1.07, 1.19, y), step(1.17, 1.33, y)
        for bone, share in ((sk.PELVIS, 1 - spine), (sk.SPINE, spine - ribs), (sk.RIBS, ribs - chest), (sk.CHEST, chest)):
            weights[:, bone] = share
        self.along = np.full(len(p), -1.0)
        for side, sign in zip("LR", (-1, 1)):
            shoulder, elbow, wrist = (STANDING[k] * [sign, 1, 1] for k in ("shoulder", "elbow", "wrist"))
            x = sign * p[:, 0]
            girdle = step(1.24, 1.40, y) * step(0.05, 0.165, x) * (x > 0)
            back = step(-0.005, 0.045, p[:, 2])
            weights *= 1 - girdle[:, None]
            weights[:, sk.arm(side, sk.CLAVICLE)] += girdle * 0.55
            weights[:, sk.extra(side, "scapula")] += girdle * 0.45 * back
            weights[:, sk.extra(side, "pectoral")] += girdle * 0.45 * (1 - back)
            upper, lower = unit(elbow - shoulder), unit(wrist - elbow)
            a, b = (p - shoulder) @ upper, (p - elbow) @ lower
            length = np.linalg.norm(elbow - shoulder)
            below = step(-0.03, 0.03, (p - elbow) @ unit(upper + lower))
            d = a / length * sk.UPPER_LENGTH * (1 - below)
            d += below * (sk.UPPER_LENGTH + b / np.linalg.norm(wrist - elbow) * sk.LOWER_LENGTH)
            # The arm begins across a slanted plane through the armpit and the top of the shoulder.
            gate = (p - shoulder) @ unit(np.array([sign * 0.80, -0.42, 0])) + 0.012
            side_on = p - shoulder - np.outer(np.clip(a, 0, length), upper)
            trunk = self.trunk * step(0.075, 0.105, np.linalg.norm(side_on, axis=1))
            arm = step(-0.034, 0.040, gate) * (x > 0.10) * (1 - trunk)
            weights *= 1 - arm[:, None]
            weights += arm[:, None] * sleeve_weights(side, d)
            self.along = np.where(arm > 0.5, d, self.along)
        neck = step(1.445, 1.505, y) * step(0.12, 0.06, np.abs(p[:, 0]))
        weights *= 1 - neck[:, None]
        weights[:, sk.NECK] += neck
        return weights

    def pose(self, turns=None, places=None):
        """The surface with each bone turned and moved from the seated pose."""
        out = np.zeros_like(self.rest)
        for bone, part in self.bones.items():
            share = self.weights[:, bone]
            at = np.nonzero(share)[0]
            p = self.rest[at] @ part.matrix.T + part.offset
            if turns is not None:
                p = (p - self.joints[bone]) @ turns[bone].T + places[bone]
            out[at] += share[at, None] * p
        soft = self.smooth(out)
        out = soft + np.einsum("nij,nj->ni", axes(soft, self.quads, self.first), self.detail)
        joints = self.joints if places is None else places
        for side in "LR":
            out += elbow_bone(out, *(joints[sk.arm(side, b)] for b in (sk.SHOULDER, sk.ELBOW, sk.HAND)))
        return out


def elbow_bone(place, shoulder, elbow, wrist):
    """How the tip of the ulna moves the skin of a bent elbow: a hard point, flat tendon and bone on either side of it
    along the arm, and a hollow on each side across it."""
    up, down = unit(shoulder - elbow), unit(wrist - elbow)
    bend = np.pi - np.arccos(np.clip(up @ down, -1, 1))
    share = step(0.7, 1.9, bend)
    if share == 0:
        return np.zeros_like(place)
    out, along = -unit(up + down), unit(down - up)
    q = place - elbow
    o, t, s = q @ out, q @ along - 0.003, q @ np.cross(out, along)
    behind = step(0.004, 0.022, o) * step(0.09, 0.07, np.linalg.norm(q, axis=1))
    point = 0.0085 * np.exp(-((t / 0.015) ** 2) - (s / 0.0145) ** 2)
    flat = 0.0032 * np.exp(-(((np.abs(t) - 0.036) / 0.016) ** 2) - (s / 0.022) ** 2)
    hollow = 0.0030 * np.exp(-(((np.abs(s) - 0.026) / 0.010) ** 2) - (t / 0.018) ** 2)
    return (share * behind * (point - flat - hollow))[:, None] * out


def sleeve_weights(side, distance):
    length = sk.UPPER_LENGTH
    bones = [
        sk.arm(side, sk.SHOULDER),
        sk.arm(side, sk.UPPER),
        sk.extra(side, "biceps"),
        sk.extra(side, "olecranon"),
        sk.arm(side, sk.ELBOW),
        sk.arm(side, sk.FOREARM),
        sk.extra(side, "radius"),
        sk.extra(side, "carpal"),
        sk.arm(side, sk.HAND),
    ]
    knots = [0.028, 0.136, length - 0.055, length, length + 0.050, length + 0.13, length + 0.21, length + 0.256, length + 0.278]
    weights = sk.weights(len(distance))
    for i, bone in enumerate(bones):
        before = step(knots[i - 1], knots[i], distance) if i else 1
        after = step(knots[i], knots[i + 1], distance) if i + 1 < len(bones) else 0
        weights[:, bone] = before - after
    return weights


def turn_vector(turn):
    return Rotation.from_matrix(turn).as_rotvec()


def between(a, b, share):
    return Rotation.from_rotvec(turn_vector(b @ a.T) * share).as_matrix() @ a


def about(turn, axis):
    """The part of a turn that spins about `axis`."""
    q = Rotation.from_matrix(turn).as_quat()
    twist = np.r_[axis * (q[:3] @ axis), q[3]]
    return Rotation.from_quat(twist).as_matrix()


def shortest(a, b):
    axis = np.cross(a, b)
    size = np.linalg.norm(axis)
    return Rotation.from_rotvec(axis / size * np.arctan2(size, a @ b)).as_matrix()
