"""The paddler's bones: where they are in the standing sculpt and in the seated bind pose.

Every bone turns about its joint. In the bind pose all turns are identity, so a bone is just a place.
Kayak axes, metres. `Game/Paddling/Skeleton.swift` lists the same bones in the same order.
"""

import numpy as np
from hands import SHAFT, turn, unit

HULL, PELVIS, SPINE, RIBS, CHEST, NECK, HEAD = range(7)
CLAVICLE, SHOULDER, UPPER, ELBOW, FOREARM, HAND = range(6)
NAMES = ["hull", "pelvis", "spine", "ribs", "chest", "neck", "head"] + [
    f"{n}.{s}" for s in "LR" for n in ("clavicle", "shoulder", "upper", "elbow", "forearm", "hand")]
STANDING = {
    "hull": (0, 0.80, 0), "pelvis": (0, 0.92, 0.0), "spine": (0, 1.03, 0.030), "ribs": (0, 1.16, 0.035),
    "chest": (0, 1.29, 0.040), "neck": (0, 1.490, 0.030), "head": (0, 1.565, 0.000)}
ARM = {"clavicle": (0.028, 1.435, -0.015), "shoulder": (0.185, 1.415, 0.015), "upper": (0.225, 1.325, 0.012),
       "elbow": (0.302, 1.145, 0.003), "forearm": (0.348, 1.020, -0.031), "hand": (0.388, 0.915, -0.065)}
HIP = np.array([0, 0.090, 0.130])
# Degrees each trunk bone leans ahead of upright, summed from the hips.
LEAN = {"pelvis": -9, "spine": -2, "ribs": 5, "chest": 9, "neck": 6, "head": 0}
GRIP = 0.34
SHAFT_BIND = np.array([0, 0.49, -0.40])
ELBOW_BIND = np.array([0.38, -1.0, 0.20])


def arm(side, bone):
    return 7 + 6 * "LR".index(side) + bone


def standing():
    place = [STANDING[n] for n in NAMES[:7]]
    for s in (-1, 1):
        place += [np.array(p) * [s, 1, 1] for p in ARM.values()]
    return np.array(place, float)


def pitch(degrees):
    """Lean ahead, towards -Z."""
    return turn([1, 0, 0], -np.radians(degrees))


def frame(along, hinge):
    along = unit(along)
    hinge = unit(hinge - along * (hinge @ along))
    return np.stack([along, hinge, np.cross(along, hinge)], 1)


def reach(root, goal, a, b, pole):
    """Elbow place for upper arm `a` and forearm `b`."""
    d = goal - root
    far = min(np.linalg.norm(d), (a + b) * 0.999)
    d = unit(d)
    side = unit(pole - d * (pole @ d))
    x = (a * a - b * b + far * far) / (2 * far)
    return root + d * x + side * np.sqrt(max(0, a * a - x * x))


def seated(hands):
    """Turns and places of every bone for the seated bind pose. `hands` maps L and R to (axis, centre, ahead)."""
    rest = standing()
    turns = [np.eye(3)] * len(rest)
    place = rest.copy()
    place[HULL] = 0
    place[PELVIS] = HIP
    for bone in range(PELVIS, HEAD + 1):
        turns[bone] = pitch(LEAN[NAMES[bone]])
        if bone > PELVIS:
            place[bone] = place[bone - 1] + turns[bone - 1] @ (rest[bone] - rest[bone - 1])
    for side, s in (("L", -1), ("R", 1)):
        at = [arm(side, b) for b in range(6)]
        clavicle, shoulder, upper, elbow, forearm, hand = at
        place[clavicle] = place[CHEST] + turns[CHEST] @ (rest[clavicle] - rest[CHEST])
        turns[clavicle] = turn([0, 1, 0], s * 0.16) @ turns[CHEST]
        place[shoulder] = place[clavicle] + turns[clavicle] @ (rest[shoulder] - rest[clavicle])
        axis, centre, ahead = hands[side]
        grip = SHAFT_BIND + [s * GRIP, 0, 0]
        a, b = (np.linalg.norm(rest[elbow] - rest[shoulder]), np.linalg.norm(rest[hand] - rest[elbow]))
        point = np.array([0, 0.3, -1.0])
        for _ in range(8):
            # Thumbs point to the middle of the shaft and the palm follows the forearm.
            turns[hand] = frame(np.array([-s, 0, 0.0]), point) @ frame(axis, ahead).T
            place[hand] = grip + turns[hand] @ (rest[hand] - centre)
            place[elbow] = reach(place[shoulder], place[hand], a, b, ELBOW_BIND * [s, 1, 1])
            point = place[hand] - place[elbow]
        up, low = rest[elbow] - rest[shoulder], rest[hand] - rest[elbow]
        up_, low_ = place[elbow] - place[shoulder], place[hand] - place[elbow]
        hinge, hinge_ = np.cross(up, low), np.cross(up_, low_)
        turns[upper] = frame(up_, hinge_) @ frame(up, hinge).T
        turns[elbow] = frame(low_, hinge_) @ frame(low, hinge).T
        turns[shoulder] = twist(turns[upper] @ turns[clavicle].T, unit(up_), -0.6) @ turns[upper]
        turns[forearm] = twist(turns[hand] @ turns[elbow].T, unit(low_), 0.55) @ turns[elbow]
        for bone, before, whole in ((upper, shoulder, up_), (forearm, elbow, low_)):
            rest_whole = up if bone == upper else low
            place[bone] = place[before] + whole * ((rest[bone] - rest[before]) @ rest_whole / (rest_whole @ rest_whole))
            rest[bone] = rest[before] + rest_whole * ((rest[bone] - rest[before]) @ rest_whole / (rest_whole @ rest_whole))
    return rest, np.array(turns), place


def twist(rotation, axis, share):
    """The part of `rotation` that rolls about `axis`, scaled."""
    w = np.sqrt(max(1e-12, 1 + np.trace(rotation))) / 2
    v = np.array([rotation[2, 1] - rotation[1, 2], rotation[0, 2] - rotation[2, 0], rotation[1, 0] - rotation[0, 1]])
    return turn(axis, 2 * np.arctan2(v @ axis / (4 * w), w) * share)


def skin(place, weights, rest, turns, joints):
    out = np.zeros_like(place)
    for bone in range(len(rest)):
        out += weights[:, bone, None] * ((place - rest[bone]) @ turns[bone].T + joints[bone])
    return out


def between(turns, share):
    """Bone turns part of the way from standing to seated."""
    out = []
    for r in turns:
        angle = np.arccos(np.clip((np.trace(r) - 1) / 2, -1, 1))
        axis = np.array([r[2, 1] - r[1, 2], r[0, 2] - r[2, 0], r[1, 0] - r[0, 1]])
        out.append(turn(axis, angle * share) if angle > 1e-5 else np.eye(3))
    return np.array(out)


PARENT = [HULL, HULL, PELVIS, SPINE, RIBS, CHEST, NECK] + [
    CHEST if b == CLAVICLE else 7 + 6 * s + b - 1 for s in range(2) for b in range(6)]


def pose(rest, turns, root):
    """Places of all joints when the pelvis is at `root`."""
    place = rest.copy()
    place[HULL], place[PELVIS] = 0, root
    for bone in range(SPINE, len(rest)):
        up = PARENT[bone]
        place[bone] = place[up] + turns[up] @ (rest[bone] - rest[up])
    return place
