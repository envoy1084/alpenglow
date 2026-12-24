"""How a hand closes on the paddle shaft: where the shaft lies in the palm and the angle of every joint.

The angles start from those of a relaxed power grip and give way until the skin of each bone rests on the shaft and the
fingers lie side by side. Works on the left hand of `hands.py`.
"""

import numpy as np
from hands import SHAFT, turn, unit
from scipy.optimize import least_squares

# Bend at the knuckle, the middle and the last joint in degrees for a rod of 29 mm: between the means that Shimawaki and
# others measured by CT on rods of 10 and 60 mm (2019, doi 10.1155/2019/3052902).
CURL = {"index": (50, 71, 40), "middle": (58, 71, 47), "ring": (54, 74, 39), "little": (47, 57, 45)}
# How deep the skin gives way, in metres.
PRESS = 0.0012
# The loose bones behind the ring and the little finger fold towards the palm.
CUP = 0.0075
# Where the end of the thumb sits on the shaft, from straight under the palm towards the fingertips.
ROUND = np.radians(25)
THUMB_LOW, THUMB_HIGH = np.array([-1.9, -1.6, -1.6, -0.1, -0.2]), np.array([1.9, 1.6, 1.6, 0.9, 1.2])


def cup(hand):
    """Let the outer edge of the palm fold in, as it does in every fist."""
    middle = hand.fingers[1].joints[0]
    ray = unit(middle - hand.wrist)
    length = np.linalg.norm(middle - hand.wrist)

    def fold(p):
        q = p - hand.wrist
        out = np.clip(-(q @ hand.across) / 0.040, 0, 1.3)
        way = np.clip((q @ ray) / length, 0, 1)
        return p + np.outer(CUP * out**1.5 * way**2, hand.palm)

    hand.place = fold(hand.place)
    for finger in hand.fingers:
        if finger.name != "thumb":
            finger.joints = finger.joints + (fold(finger.joints[:1]) - finger.joints[0])
    return hand


class Skin:
    """The points of each bone that can touch the shaft, held in the frame of the open hand."""

    def __init__(self, hand, share):
        def under(mine, most=260):
            ids = np.nonzero(mine)[0]
            return hand.place[ids[:: max(1, len(ids) // most)]]

        self.palm = under(share[:, 0] > 0.9, 900)
        self.bones = [[under(share[:, 1 + 3 * f + k] > 0.72) for k in range(3)] for f in range(5)]


def lowest(gaps, count=8):
    return np.partition(gaps, count)[:count].mean()


class Grasp:
    def __init__(self, hand, slant):
        """`slant`: the shaft crosses the palm from the root of the first finger to the heel, so it leaves the line of
        the knuckles by this many degrees."""
        self.hand, self.slant = hand, np.radians(slant)
        self.skin = Skin(hand, hand.weights())
        self.root = hand.fingers[1].joints[0].copy()

    def lay(self, slant, ahead, deep):
        """Put the shaft in the palm."""
        hand = self.hand
        lean = np.sign(np.cross(hand.palm, hand.across) @ hand.ahead)
        hand.axis = unit(turn(hand.palm, slant * lean) @ hand.across)
        hand.centre = self.root + hand.palm * deep + hand.ahead * ahead

    def gap(self, p):
        return self.hand.off(p) - SHAFT

    def touch(self, f, turns, places):
        """How far the skin of each bone is from the shaft."""
        joints = self.hand.fingers[f].joints
        return np.array([lowest(self.gap((s - joints[k]) @ turns[k].T + places[k])) for k, s in enumerate(self.skin.bones[f])])

    def fingers(self):
        hand, count = self.hand, 4
        rest = np.array([[*np.radians(CURL[f.name]), 0.0, 0.0] for f in hand.fingers[:count]])
        soft = np.radians([8, 8, 7, 5, 8])

        def cost(x):
            self.lay(*x[:3])
            angles = x[3:].reshape(count, 5)
            out = [(x[0] - self.slant) / 0.02, (x[1] + 0.013) / 0.0015, (lowest(self.gap(self.skin.palm), 24) + 2 * PRESS) / 0.0006]
            before = None
            for f in range(count):
                turns, places = hand.chain(hand.fingers[f], angles[f])
                touch = self.touch(f, turns, places) + PRESS
                bone = np.concatenate([places[:-1] * (1 - t) + places[1:] * t for t in (0.3, 0.7)])
                out += list(np.minimum(self.gap(bone) - 0.0055, 0) / 0.0004)
                out += [np.minimum(touch[0], 0) / 0.0008, touch[1] / 0.0010, touch[2] / 0.0006]
                along = (places - hand.centre) @ hand.axis
                if before is not None:
                    # Closed fingers lie against each other.
                    wide = [a + b for a, b in zip(before[1], self.width(f))]
                    out += list((before[0][1:] - along[1:] - wide) / 0.0007)
                before = along, self.width(f)
            return np.r_[out, ((angles - rest) / soft).ravel()]

        start = np.r_[self.slant, -0.013, 0.032, rest.ravel()]
        low = np.r_[0, -0.03, 0.02, np.tile(np.radians([35, 40, 8, -20, -25]), count)]
        high = np.r_[0.5, 0.01, 0.045, np.tile(np.radians([92, 100, 60, 20, 25]), count)]
        scale = np.r_[0.1, 0.005, 0.005, np.full(rest.size, 0.2)]
        opened = np.tile(np.radians([-12, -12, -8, 0, 0]), count)
        found = min(
            (least_squares(cost, start + np.r_[0, a, 0.002, opened * k], bounds=(low, high), x_scale=scale)
             for a in (-0.004, 0.004) for k in (0, 1)),
            key=lambda r: r.cost,
        )
        self.lay(*found.x[:3])
        return list(found.x[3:].reshape(count, 5))

    def width(self, f):
        """Half the breadth at the middle joint, the last one and the tip."""
        girth = self.hand.fingers[f].girth
        return np.array([girth[1] * 0.93, girth[1] * 0.86, girth[2] * 1.22])

    def thumb(self, index):
        """It comes round the shaft from the other side and lies against the end of the first finger."""
        hand, finger = self.hand, self.hand.fingers[4]
        first = hand.chain(hand.fingers[0], index)[1]
        lane = (first[2:].mean(0) - hand.centre) @ hand.axis + self.width(0)[1] + finger.girth[1] * 0.80
        ahead = np.cross(hand.axis, hand.palm)
        ahead *= np.sign(ahead @ hand.ahead)
        radial = np.cos(ROUND) * hand.palm + np.sin(ROUND) * ahead
        radial = unit(radial - hand.axis * (radial @ hand.axis))
        round_it = unit(np.cross(hand.axis, radial))
        round_it *= np.sign(round_it @ ahead)
        way = unit(round_it - 0.55 * hand.axis)
        rest = np.radians([0, 0, 0, 14, 26])

        def cost(angles):
            turns, places = hand.chain(finger, angles)
            touch = self.touch(4, turns, places) + PRESS
            pad = (places[2] + places[3]) / 2 - hand.centre
            return np.r_[
                (pad @ hand.axis - lane) / 0.002,
                (pad @ round_it) / 0.004,
                np.minimum(touch[0], 0) / 0.0008,
                # The web between thumb and first finger closes on the shaft.
                max(0, touch[0] - 0.004) / 0.004,
                touch[1] / 0.002,
                touch[2] / 0.0006,
                # The nail looks away from the shaft.
                (turns[2] @ self.nail - radial) / 0.90,
                (unit(places[3] - places[2]) - way) / 0.60,
                (angles - rest) / np.radians([20, 60, 60, 12, 14]),
            ]

        start = [np.array([s, t, u, 0.3, 0.4]) for s in (-0.8, 0, 0.8) for t in (-0.6, 0.3) for u in (-0.5, 0.5)]
        found = [least_squares(cost, s, bounds=(THUMB_LOW, THUMB_HIGH)) for s in start]
        return min(found, key=lambda r: r.cost).x

    def solve(self):
        thumb = self.hand.fingers[4]
        ahead = unit(thumb.joints[3] - thumb.joints[2])
        nail = unit(np.cross(self.hand.across, ahead))
        self.nail = unit(nail - ahead * (nail @ ahead))
        fingers = self.fingers()
        return [*fingers, self.thumb(fingers[0])]
