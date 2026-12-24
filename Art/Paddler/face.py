"""Bones that only the face and the spray deck use, and the skin that follows them.

They come after the body's own bones, in the order `Skeleton.Extra` has them in the game.
"""

import numpy as np
import skeleton as sk
from hands import unit
from shapes import Piece, grid
from skeleton import DECK, JAW, LID, step

# Where the lips meet, from the middle of the mouth to its corner.
MOUTH = ([0, 0.012, 0.020, 0.026], [0.7050, 0.7062, 0.7081, 0.7092])


def hand_over(weights, bone, share):
    """Give `share` of each point to `bone`."""
    weights *= (1 - share)[:, None]
    weights[:, bone] += share


def lid_share(q):
    """How much of a blink each point takes, `q` from the middle of the eye."""
    r = np.linalg.norm(q, axis=1)
    rise = np.degrees(np.arctan2(q[:, 1], -q[:, 2]))
    wide = np.sqrt(np.clip(1 - (q[:, 0] / 0.0158) ** 2, 0, 1))
    return step(31, 9, rise) * (rise > -16) * step(0.0185, 0.0160, r) * wide * (q[:, 2] < 0)


def jaw_share(p, facing):
    """How far each point follows the jaw. `facing` is the height of its normal."""
    x, y, z = np.abs(p[:, 0]), p[:, 1], p[:, 2]
    # Lips part along a sharp line. Cheeks stretch.
    blend = 0.0003 + 0.024 * step(0.023, 0.046, x) + 0.02 * step(-0.034, 0.0, z)
    # The lips touch, so only the way they face tells the upper from the lower.
    above = y - np.interp(x, *MOUTH) - 0.0015 * facing * step(0.026, 0.021, x) * step(-0.034, -0.044, z)
    return step(blend, -blend, above) * step(0.055, 0.0, z) * step(0.658, 0.682, y)


def skull_share(p):
    """The skull is stiff. Only the neck below the jaw and the nape bends."""
    low = np.interp(p[:, 2], [-0.02, 0.08], [0.645, 0.705])
    return step(low, low + 0.035, p[:, 1])


def rig_skin(face, eyes):
    hand_over(face.weights, sk.HEAD, skull_share(face.place))
    for k, eye in enumerate(eyes):
        q = face.place - eye
        side = "LR"[k]
        hand_over(face.weights, LID + k, lid_share(q))
        lower = (
            step(-0.015, -0.006, q[:, 1]) * step(-0.001, -0.004, q[:, 1]) * step(0.018, 0.011, np.linalg.norm(q, axis=1))
        )
        hand_over(face.weights, sk.extra(side, "lowerLid"), lower * (q[:, 2] < 0))
        brow = np.exp(-np.sum(((q - [0, 0.019, -0.01]) / [0.025, 0.008, 0.024]) ** 2, 1))
        hand_over(face.weights, sk.extra(side, "brow"), brow)
        corner = np.exp(-np.sum(((face.place - [0.026 * (k * 2 - 1), 0.705, -0.042]) / [0.012, 0.013, 0.021]) ** 2, 1))
        hand_over(face.weights, sk.extra(side, "corner"), corner)
    hand_over(face.weights, JAW, jaw_share(face.place, face.tags["normals"][:, 1]))


def rig_lash(lash, eye, k, upper):
    lash.weights = sk.weights(len(lash.place))
    lash.weights[:, sk.HEAD] = 1
    bone = LID + k if upper else sk.extra("LR"[k], "lowerLid")
    x = lash.place[:, 0] - eye[0]
    hand_over(lash.weights, bone, np.sqrt(np.clip(1 - (x / 0.0158) ** 2, 0, 1)))


def rig_deck(deck):
    """The sheet between the rim and the waist sags and bounces."""
    share = deck.tags["share"] ** (1 / 1.5)
    ahead = step(0.30, -0.10, deck.place[:, 2])
    hand_over(deck.weights, DECK, np.clip(4 * share * (1 - share), 0, 1) * (0.35 + 0.65 * ahead))


def teeth():
    """Two rows, seen only when the mouth opens."""
    rows = []
    for bone, front, low, high, wide in (
        (sk.HEAD, -0.0445, 0.7030, 0.7130, 0.0078),
        (JAW, -0.0405, 0.6950, 0.7025, 0.0056),
    ):
        turn = np.linspace(-1.25, 1.25, 121)
        height = np.linspace(0, 1, 7)
        arch = np.stack([0.0235 * np.sin(turn), 0 * turn, front + 0.024 * (1 - np.cos(turn))], 1)
        gap = np.abs(np.sin(np.pi * arch[:, 0] / wide)) ** 0.35
        out = unit(np.stack([np.sin(turn), 0 * turn, -np.cos(turn)], 1))
        biting = 0 if bone == sk.HEAD else 1
        place = []
        for h in height:
            tip = abs(h - biting)
            bulge = 0.0012 * np.sin(np.pi * np.clip(h * 0.8 + 0.1, 0, 1)) - 0.0005 * (1 - gap)
            y = low + (high - low) * h + (0.0003 * (1 - gap) * (1 if biting == 0 else -1)) * (tip < 0.2)
            place.append(arch + out * bulge[:, None] + np.stack([0 * turn, y, 0 * turn], 1))
        place = np.array(place)
        uv = np.stack(np.broadcast_arrays(turn * 0.03, height[:, None] * 0.009), -1)
        row = Piece("Teeth", place.reshape(-1, 3), grid(7, 121), uv.reshape(-1, 2))
        row.weights = sk.weights(len(row.place))
        row.weights[:, bone] = 1
        rows.append(row)
    return rows


def collar_floor(joints_):
    """Closes the neck hole, which is only seen with the head left out."""
    middle = joints_[sk.NECK] + [0, 0.002, -0.024]
    turn = np.linspace(0, 2 * np.pi, 33)[:-1]
    rings = [
        middle + np.stack([np.sin(turn) * r, 0 * turn + 0.006 * (1 - r / 0.066), -np.cos(turn) * r * 1.08], 1)
        for r in (0.066, 0.045, 0.022, 0.001)
    ]
    place = np.array(rings)
    floor = Piece("Cuff", place.reshape(-1, 3), grid(4, 32, True), place.reshape(-1, 3)[:, [0, 2]].copy())
    floor.weights = sk.weights(len(floor.place))
    floor.weights[:, sk.NECK] = 1
    return floor
