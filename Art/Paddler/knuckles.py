"""How the bones shape the back of a closed hand: a hard head at each knuckle, a hollow between neighbours and square
ends on the middle joints."""

import numpy as np
from hands import unit
from skeleton import step


def frame(hand, finger, turns, places, k):
    """Along the finger, across it and out of its back, halfway through the bend at joint `k`."""
    before = turns[k - 1] if k else np.eye(3)
    first = max(k, 1)
    along = unit(before @ (finger.joints[first] - finger.joints[first - 1]))
    along = unit(along + turns[k] @ unit(finger.joints[k + 1] - finger.joints[k]))
    side = unit(np.cross(along, turns[k] @ hand.palm))
    out = np.cross(side, along)
    return along, side, -out * np.sign(out @ turns[k] @ hand.palm)


def head(o, t, s):
    """The knuckle, and the tendon that keeps to its top and runs back from it."""
    ball = 0.0019 * np.exp(-((t / 0.0085) ** 2) - (s / 0.0078) ** 4)
    tendon = 0.0007 * np.exp(-(((t + 0.014) / 0.012) ** 2) - (s / 0.0030) ** 2)
    return step(0.001, 0.008, o) * (ball + tendon)


def square(o, t, s, wide):
    """The two rounded corners at the end of a bone, with the groove between them."""
    end = np.exp(-((t / wide) ** 4) - (s / wide) ** 4)
    groove = 0.35 * np.exp(-((s / 0.0020) ** 2) - (t / wide) ** 4)
    return step(0.0, 0.005, o) * (end - groove)


def shape(hand, closed):
    move, heads = np.zeros_like(closed), []
    for name in ("index", "middle", "ring", "little"):
        k = next(i for i, f in enumerate(hand.fingers) if f.name == name)
        finger = hand.fingers[k]
        turns, places = hand.chain(finger, hand.angles[k])
        size = finger.lengths[2] / 0.050
        for joint, (height, wide) in enumerate(((0, 0), (0.0011, 0.0062), (0.0006, 0.0050))):
            along, side, out = frame(hand, finger, turns, places, joint)
            q = closed - places[joint]
            o, t, s = q @ out, q @ along, q @ side
            if joint == 0:
                heads.append((places[0], along, side, out))
                rise = head(o, t, s)
            else:
                rise = height * square(o, t, s, wide)
            move += (size * rise)[:, None] * out
    for (a, along, side, out), (b, along2, _, out2) in zip(heads[:-1], heads[1:]):
        q = closed - (a + b) / 2
        out, along = unit(out + out2), unit(along + along2)
        o, t, s = q @ out, q @ along - 0.004, q @ side
        hollow = np.exp(-((t / 0.0115) ** 2) - (s / 0.0050) ** 2) * step(0.0, 0.006, o)
        move -= (0.0024 * hollow)[:, None] * out
    return closed + move
