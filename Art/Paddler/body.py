"""Close the hands of the multires sculpt round the shaft of the seated rig."""

import sys
from pathlib import Path

import knuckles
import numpy as np
import skeleton as sk
from grasp import Grasp, cup
from hands import Hand, shaft_contact, unit
from skeleton import step


# No two hands lie on a shaft alike.
SLANTS = {"L": 10.5, "R": 13.0}


def tiles(uv):
    return np.floor(uv.mean(1)).astype(int)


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
    hand.place -= np.outer(0.0003 * rise, hand.palm)


def seat(folder):
    sculpt = np.load(folder / "body2.npz")
    tile = tiles(sculpt["uv"])
    exposed = (tile[:, 0] == 2) & np.isin(tile[:, 1], [0, 2])
    points, quads = np.unique(sculpt["quads"][exposed], return_inverse=True)
    quads = quads.reshape(-1, 4)
    rest, uv = sculpt["place"][points], sculpt["uv"][exposed]
    tile = tile[exposed]
    balls = np.load(folder / "eyes.npz")
    eyes = np.stack([balls[k] - sk.REST_HEAD + sk.SKULL for k in "LR"])
    joints = sk.seated(eyes)
    place = rest.copy()
    weights = sk.weights(len(place))
    nails, heads, held = [], [], []
    for side, column, sign in (("L", 2, -1), ("R", 0, 1)):
        mine = quads[(tile == [2, column]).all(1)]
        ids, inverse = np.unique(mine, return_inverse=True)
        mirror = np.array([-sign, 1, 1])
        hand = cup(Hand(rest[ids] * mirror, inverse.reshape(-1, 4), sk.REST_WRIST))
        hand.angles = Grasp(hand, SLANTS[side]).solve()
        tendons(hand)
        rotation, grip = sk.fit_arm(joints, side, hand)
        held.append(np.vstack([rotation, hand.centre * mirror, grip]))

        def bind(p, hand=hand, mirror=mirror, rotation=rotation, grip=grip):
            return ((p - hand.centre) * mirror) @ rotation.T + grip

        share = hand.weights()
        closed = bind(knuckles.shape(hand, hand.grip(share)))
        shaft_contact(closed, inverse.reshape(-1, 4), grip)
        place[ids] = closed
        wrist_bone = sk.arm(side, sk.HAND)
        weights[ids, wrist_bone] = share[:, 0]
        first = sk.extra(side, "index.1")
        weights[ids, first : first + 15] = share[:, 1:]
        for finger, angles in zip(hand.fingers, hand.angles):
            start = sk.extra(side, finger.name + ".1")
            joints[start : start + 3] = bind(hand.chain(finger, angles)[1][:3])
            first, second, last, tip = finger.joints
            ahead = unit(tip - last)
            out = -hand.palm if finger.name != "thumb" else unit(np.cross(hand.across, ahead))
            out = unit(out - ahead * (out @ ahead))
            nails.append(np.array([last * 0.32 + tip * 0.68, ahead, out, second, last]) * mirror)
            if finger.name != "thumb":
                heads.append(np.array([first, unit(second - first), -hand.palm]) * mirror)
        wrist, elbow = joints[wrist_bone], joints[sk.arm(side, sk.ELBOW)]
        distance = (place[ids] - wrist) @ unit(wrist - elbow)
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
        ids=points,
        place=place,
        quads=quads,
        uv=uv,
        weights=weights,
        joints=joints,
        standing=rest,
        eyes=eyes,
        nails=nails,
        heads=heads,
        held=held,
    )


if __name__ == "__main__":
    seat(Path(sys.argv[1]))
