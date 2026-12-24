"""Fit the exposed parts of the multires sculpt into the seated rig."""

import sys
from pathlib import Path

import numpy as np
import skeleton as sk
from hands import Hand, shaft_contact, unit
from skeleton import step


def tiles(uv):
    return np.floor(uv.mean(1)).astype(int)


def portrait(place, eyes):
    """Resculpt both sides of the skull in metres, keeping the lip and lid rims together."""
    p = place - sk.REST_HEAD + sk.SKULL
    x, y, z = p.T.copy()
    a, side = np.abs(x), np.sign(x)

    def brush(cx, cy, cz, w, h, d):
        return np.exp(-(((a - cx) / w) ** 2 + ((y - cy) / h) ** 2 + ((z - cz) / d) ** 2))

    cheek = brush(0.046, 0.757, -0.023, 0.026, 0.022, 0.034)
    jaw = brush(0.055, 0.704, 0.018, 0.033, 0.039, 0.052)
    chin = brush(0.008, 0.677, -0.041, 0.031, 0.021, 0.026)
    nose = brush(0.006, 0.749, -0.065, 0.017, 0.016, 0.014)
    bridge = brush(0.003, 0.773, -0.055, 0.009, 0.021, 0.013)
    lips = brush(0.008, 0.710, -0.052, 0.027, 0.016, 0.015)
    corner = brush(0.026, 0.711, -0.046, 0.012, 0.014, 0.023)
    temple = brush(0.071, 0.801, 0.019, 0.022, 0.052, 0.043)
    ear = brush(0.092, 0.773, 0.070, 0.012, 0.049, 0.03)
    brow = brush(0.031, 0.805, -0.037, 0.031, 0.010, 0.021)
    # Keep the lip crease and smile lines together as the left corner curls up.
    smile = brush(0.030, 0.714, -0.042, 0.016, 0.012, 0.023)
    groove = brush(0.025 + 0.45 * (0.735 - y), 0.727, -0.041, 0.0036, 0.019, 0.026)
    p[:, 0] += 0.0011 * side * smile
    p[:, 1] += (0.0012 + side * 0.00055) * smile + 0.0017 * cheek
    p[:, 2] += 0.00135 * groove - 0.0018 * cheek
    # Broad jaw, short chin, less prominent ears.
    p[:, 0] += side * (-0.0012 * jaw + 0.0005 * cheek + 0.0018 * corner - 0.0025 * temple - 0.005 * ear)
    p[:, 0] += 0.0013 * nose + side * 0.0009 * nose - 0.0009 * chin
    p[:, 1] += 0.0018 * chin - 0.0065 * step(0.778, 0.722, y) * step(0.028, -0.028, z)
    p[:, 1] += (0.0037 + side * 0.0011) * corner + 0.0009 * side * brow - 0.0018 * nose
    p[:, 2] -= 0.0031 * cheek + 0.0038 * chin + 0.0015 * lips + 0.002 * brow + 0.0016 * bridge
    p[:, 2] += 0.0028 * nose + 0.0016 * corner
    for eye in eyes:
        q = p - eye
        rise = np.degrees(np.arctan2(q[:, 1], -q[:, 2]))
        near = step(0.022, 0.014, np.linalg.norm(q, axis=1)) * step(0.017, 0.006, abs(q[:, 0]))
        # The lower lid rises against glare, and one eye is a little more hooded.
        angle = (
            np.radians(
                np.interp(rise, [-65, -28, -6, 4, 22, 48, 75], [0, 4.1, 4.1, -6.7, -6.7, -3.4, 0])
                + 0.50 * np.sign(eye[0])
            )
            * near
        )
        c, s = np.cos(angle), np.sin(angle)
        p[:, 1] = eye[1] + q[:, 1] * c - q[:, 2] * s
        p[:, 2] = eye[2] + q[:, 1] * s + q[:, 2] * c
    # The neck gasket compresses the trapezius under its top edge.
    band = step(0.67, 0.641, y)
    p[:, 0] *= 1 - 0.22 * band
    p[:, 2] += (0.074 - z) * 0.22 * band
    return p


def tendons(hand):
    """Lift the extensor tendons across the back of the hand before closing the fingers."""
    rise = np.zeros(len(hand.place))
    for finger in hand.fingers[:4]:
        end = finger.joints[0]
        start = hand.wrist + hand.across * ((end - hand.wrist) @ hand.across) * 0.38
        d = end - start
        along = (hand.place - start) @ d / (d @ d)
        away = (hand.place - start - np.outer(along, d)) @ hand.across
        relief = np.exp(-((away / 0.0031) ** 2)) * step(0.02, 0.27, along) * step(1.15, 0.85, along)
        rise += relief * step(-0.004, -0.011, (hand.place - start) @ hand.palm)
    hand.place -= np.outer(0.0011 * rise, hand.palm)


def seat(folder):
    sculpt = np.load(folder / "body2.npz")
    tile = tiles(sculpt["uv"])
    exposed = (tile[:, 0] < 3) & np.isin(tile[:, 1], [0, 2])
    ids, quads = np.unique(sculpt["quads"][exposed], return_inverse=True)
    quads = quads.reshape(-1, 4)
    rest, uv = sculpt["place"][ids], sculpt["uv"][exposed]
    tile = tile[exposed]
    balls = np.load(folder / "eyes.npz")
    eyes = np.stack([balls[k] - sk.REST_HEAD + sk.SKULL for k in "LR"])
    joints = sk.seated(eyes)
    place = portrait(rest, eyes)
    weights = sk.weights(len(place))
    weights[:, sk.NECK] = 1
    nails = []
    for side, column, sign in (("L", 2, -1), ("R", 0, 1)):
        mine = quads[(tile == [2, column]).all(1)]
        ids, inverse = np.unique(mine, return_inverse=True)
        mirror = np.array([-sign, 1, 1])
        hand = Hand(rest[ids] * mirror, inverse.reshape(-1, 4), sk.REST_WRIST).solve()
        tendons(hand)
        rotation, grip = sk.fit_arm(joints, side, hand)

        def bind(p, hand=hand, mirror=mirror, rotation=rotation, grip=grip):
            return ((p - hand.centre) * mirror) @ rotation.T + grip

        share = hand.weights()
        closed = bind(hand.grip(share))
        shaft_contact(closed, inverse.reshape(-1, 4), grip)
        place[ids] = closed
        wrist_bone = sk.arm(side, sk.HAND)
        weights[ids, sk.NECK] = 0
        weights[ids, wrist_bone] = share[:, 0]
        first = sk.extra(side, "index.1")
        weights[ids, first : first + 15] = share[:, 1:]
        for finger, angles in zip(hand.fingers, hand.angles):
            start = sk.extra(side, finger.name + ".1")
            joints[start : start + 3] = bind(hand.chain(finger, angles)[1][:3])
            second, last, tip = finger.joints[1:]
            ahead = unit(tip - last)
            out = -hand.palm if finger.name != "thumb" else unit(np.cross(hand.across, ahead))
            out = unit(out - ahead * (out @ ahead))
            nails.append(np.array([last * 0.32 + tip * 0.68, ahead, out, second, last]) * mirror)
        # Cut off the source forearm inside the gasket. Its flare would otherwise escape the cuff.
        wrist, elbow = joints[wrist_bone], joints[sk.arm(side, sk.ELBOW)]
        along = unit(wrist - elbow)
        distance = (place[ids] - wrist) @ along
        # Compress the wrist under the seal. The gasket and wrist share the same cross sections.
        radial = place[ids] - wrist - np.outer(distance, along)
        reach = np.linalg.norm(radial, axis=1)
        taper = step(0.025, -0.005, distance)
        place[ids] -= radial * (taper * np.maximum(0, 1 - 0.028 / reach))[:, None]
        place[ids] += np.outer(np.maximum(-0.022 - distance, 0), along)
        # A wrist can deviate while a closed fist stays square to the shaft. Blend that deviation
        # through the back of the hand, keeping the palm and the web of each finger in contact.
        radial = np.linalg.norm((place[ids] - grip)[:, 1:], axis=1)
        palm = step(0.082, 0.034, radial)
        weights[ids, sk.extra(side, "palm")] = share[:, 0] * palm
        weights[ids, wrist_bone] *= 1 - palm
        carpal = step(0.025, -0.002, distance) * (1 - palm)
        weights[ids] *= 1 - carpal[:, None]
        weights[ids, sk.extra(side, "carpal")] += carpal
        print(
            side,
            "grip contacts in mm",
            [round(float(1000 * radial[share[:, 1 + i * 3 : 4 + i * 3].sum(1) > 0.65].min()), 2) for i in range(5)],
        )
    np.savez(
        folder / "seated.npz",
        place=place,
        quads=quads,
        uv=uv,
        weights=weights,
        joints=joints,
        standing=rest,
        eyes=eyes,
        nails=nails,
    )


if __name__ == "__main__":
    seat(Path(sys.argv[1]))
