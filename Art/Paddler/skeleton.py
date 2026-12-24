"""Joint order shared with Skeleton.swift. Metres, X right, Y up, -Z forward."""

import numpy as np
from hands import unit

HULL, PELVIS, SPINE, RIBS, CHEST, NECK, HEAD = range(7)
CLAVICLE, SHOULDER, UPPER, ELBOW, FOREARM, HAND = range(6)
NAMES = ["hull", "pelvis", "spine", "ribs", "chest", "neck", "head"] + [
    f"{n}.{s}" for s in "LR" for n in ("clavicle", "shoulder", "upper", "elbow", "forearm", "hand")
]
EYE, LID, JAW, DECK = 19, 21, 23, 24
NAMES += ["eye.L", "eye.R", "lid.L", "lid.R", "jaw", "deck"]
DIGITS = ["index", "middle", "ring", "little", "thumb"]
SECONDARY = [
    "scapula",
    "pectoral",
    "biceps",
    "olecranon",
    "radius",
    "carpal",
    "thigh",
    "knee",
    "foot",
    "brow",
    "corner",
    "lowerLid",
]
SECONDARY += [f"{f}.{i}" for f in DIGITS for i in range(1, 4)]
SECONDARY.append("palm")
NAMES += [f"{name}.{s}" for s in "LR" for name in SECONDARY]

SHAFT_BIND = np.array([0, 0.49, -0.40])
GRIP = 0.34
# Landmarks in the source sculpt, before fitting the longer legs and torso.
REST_WRIST = np.array([-0.388, 0.915, -0.065])
REST_HEAD = np.array([0, 1.565, 0])
# Facial landmarks and paint are in the head's own frame.
SKULL = np.array([0, 0.7211, 0.1012])
LIFT = np.array([0, 0.020, 0.0])
UPPER_LENGTH, LOWER_LENGTH = 0.314, 0.262


def arm(side, bone):
    return 7 + 6 * "LR".index(side) + bone


def extra(side, name):
    return 25 + len(SECONDARY) * "LR".index(side) + SECONDARY.index(name)


def weights(count):
    return np.zeros((count, len(NAMES)), np.float32)


def rigid(piece, bone):
    piece.weights = weights(len(piece.place))
    piece.weights[:, bone] = 1
    return piece


def trunk_weights(place):
    y = place[:, 1]
    out = weights(len(place))
    spine, ribs, chest = step(0.14, 0.26, y), step(0.24, 0.36, y), step(0.34, 0.52, y)
    out[:, PELVIS] = 1 - spine
    out[:, SPINE] = spine - ribs
    out[:, RIBS] = ribs - chest
    out[:, CHEST] = chest
    return out


def step(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def frame(along, hinge):
    along = unit(along)
    hinge = unit(hinge - along * (hinge @ along))
    return np.stack([along, hinge, np.cross(along, hinge)], 1)


def reach(root, goal, pole):
    length = np.linalg.norm(goal - root)
    d = unit(goal - root)
    side = unit(pole - d * (pole @ d))
    x = (UPPER_LENGTH**2 - LOWER_LENGTH**2 + length**2) / (2 * length)
    return root + d * x + side * np.sqrt(UPPER_LENGTH**2 - x * x)


def seated(eyes):
    joints = np.zeros((len(NAMES), 3))
    joints[:7] = [
        [0, 0, 0],
        [0, 0.090, 0.130],
        [0, 0.203, 0.161],
        [0, 0.333, 0.165],
        [0, 0.469, 0.151],
        [0, 0.652, 0.104],
        SKULL + LIFT,
    ]
    joints[EYE:DECK] = np.vstack([eyes, eyes, [0, 0.748, 0.045]]) + LIFT
    joints[DECK] = [0, 0.265, -0.14]
    return joints


def fit_arm(joints, side, hand):
    sign = 1 if side == "R" else -1
    mirror = [-sign, 1, 1]
    grip = SHAFT_BIND + [sign * GRIP, 0, 0]
    shoulder = np.array([sign * 0.185, 0.598, 0.095])
    point = np.array([0, 0.3, -1.0])
    for _ in range(12):
        rotation = frame(np.array([-sign, 0, 0.0]), point) @ frame(hand.axis * mirror, hand.ahead * mirror).T
        wrist = grip + rotation @ ((REST_WRIST - hand.centre) * mirror)
        elbow = reach(shoulder, wrist, np.array([sign * 0.38, -1, 0.2]))
        point = wrist - elbow
    first = arm(side, CLAVICLE)
    joints[first : first + 6] = [
        [sign * 0.028, 0.605, 0.04],
        shoulder,
        shoulder + (elbow - shoulder) * 0.38,
        elbow,
        elbow + point * 0.52,
        wrist,
    ]
    start = extra(side, "scapula")
    joints[start : start + 12] = [
        shoulder,
        shoulder,
        shoulder + (elbow - shoulder) * 0.68,
        elbow,
        elbow + point * 0.8,
        wrist,
        [0.086 * sign, 0.096, 0.127],
        [0.132 * sign, 0.153, -0.315],
        [0.091 * sign, 0.026, -0.753],
        [0.035 * sign, 0.826, -0.040],
        [0.026 * sign, 0.724, -0.043],
        joints[EYE + "LR".index(side)],
    ]
    joints[extra(side, "palm")] = grip
    return rotation, grip
