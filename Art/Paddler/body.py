"""Seat the sculpted body and close its hands on the shaft.

python Art/Paddler/body.py stand FOLDER   writes what heat.py needs
python Art/Paddler/body.py seat FOLDER    writes seated.npz: skin meshes and joints in the bind pose
"""

import sys
from pathlib import Path

import numpy as np
import skeleton as sk
from hands import Hand, edges, unit
from scipy.sparse import coo_matrix
from scipy.spatial import cKDTree


def tiles(uv):
    return np.floor(uv.mean(1)).astype(int)


def stand(folder):
    body = np.load(folder / "body1.npz")
    joints = sk.standing()
    tails = joints + [0, 0.05, 0]
    for bone in range(sk.PELVIS, sk.HEAD):
        tails[bone] = joints[bone + 1]
    tails[sk.HEAD] = joints[sk.HEAD] + [0, 0.16, -0.01]
    for side in "LR":
        for bone in range(sk.HAND):
            tails[sk.arm(side, bone)] = joints[sk.arm(side, bone + 1)]
        hand = sk.arm(side, sk.HAND)
        tails[hand] = joints[hand] + (joints[hand] - joints[hand - 1]) * 1.4
    np.savez(folder / "standing.npz", place=body["place"], quads=body["quads"], names=sk.NAMES, joints=joints,
             tails=tails)


def smooth(weights, quads, rounds):
    e = edges(quads)
    n = len(weights)
    link = coo_matrix((np.ones(2 * len(e)), (np.r_[e[:, 0], e[:, 1]], np.r_[e[:, 1], e[:, 0]])), (n, n)).tocsr()
    link = link.multiply(1 / np.maximum(1, link.sum(1))).tocsr()
    for _ in range(rounds):
        weights = 0.5 * weights + 0.5 * (link @ weights)
    return weights / weights.sum(1, keepdims=True)


def along_arm(weights, place, rest):
    """Heat finds which arm; the share of each bone along it is set by hand, so the elbow bends cleanly."""
    for side in "LR":
        at = [sk.arm(side, b) for b in range(1, 6)]
        whole = weights[:, at].sum(1)
        ramps = []
        for bone, wide in ((sk.UPPER, 0.05), (sk.ELBOW, 0.032), (sk.FOREARM, 0.06), (sk.HAND, 0.022)):
            i = sk.arm(side, bone)
            tail = rest[i + 1] if bone != sk.HAND else rest[i] * 2 - rest[i - 1]
            d = (rest[i] - rest[i - 1]) / np.linalg.norm(rest[i] - rest[i - 1]) + (tail - rest[i]) / np.linalg.norm(
                tail - rest[i])
            t = np.clip((place - rest[i]) @ (d / np.linalg.norm(d)) / (2 * wide) + 0.5, 0, 1)
            ramps.append(t * t * (3 - 2 * t))
        left = np.ones(len(place))
        for bone, ramp in zip(at, [*ramps, np.zeros(len(place))]):
            weights[:, bone] = whole * left * (1 - ramp)
            left = left * ramp
    return weights


def squint(place, eyes):
    """Narrow the eyes the way people do on bright water: both lids slide over the eyeball."""
    place = place.copy()
    for eye in eyes:
        q = place - eye
        rise = np.degrees(np.arctan2(q[:, 1], -q[:, 2]))
        near = np.clip((0.021 - np.linalg.norm(q, axis=1)) / 0.007, 0, 1)
        near = near * near * (3 - 2 * near) * np.clip((0.019 - np.abs(q[:, 0])) / 0.010, 0, 1)
        slide = np.interp(rise, [-60, -28, -6, 4, 22, 45, 75], [0, 3.5, 3.5, -7.5, -7.5, -4, 0]) * near
        c, s = np.cos(np.radians(slide)), np.sin(np.radians(slide))
        # Positive slides up.
        y, z = q[:, 1] * c - q[:, 2] * s, q[:, 2] * c + q[:, 1] * s
        place[:, 1], place[:, 2] = eye[1] + y, eye[2] + z
    return place


def seat(folder):
    coarse, fine = np.load(folder / "body1.npz"), np.load(folder / "body2.npz")
    heat = np.load(folder / "heat.npy")
    bad = heat.sum(1) < 0.5
    if bad.any():
        heat[bad] = heat[~bad][cKDTree(coarse["place"][~bad]).query(coarse["place"][bad])[1]]
    heat = smooth(heat / heat.sum(1, keepdims=True), coarse["quads"], 6)
    place, quads, tile = fine["place"].copy(), fine["quads"], tiles(fine["uv"])
    joints = sk.standing()
    hands, nails = {}, []
    for side, column, s in (("L", 2, -1), ("R", 0, 1)):
        mine = quads[(tile == [2, column]).all(1)]
        ids, inverse = np.unique(mine, return_inverse=True)
        mirror = np.array([-s, 1, 1])
        hand = Hand(place[ids] * mirror, inverse.reshape(-1, 4), joints[sk.arm("L", sk.HAND)]).solve()
        place[ids] = hand.grip() * mirror
        for finger in hand.fingers:
            # The back of the last joint, where the nail is: middle, way to the tip, way out.
            tip, last = finger.joints[3], finger.joints[2]
            ahead = unit(tip - last)
            out = -hand.palm if finger.name != "thumb" else unit(np.cross(hand.across, ahead) * [1, 1, 1])
            out = unit(out - ahead * (out @ ahead))
            nails.append([(last * 0.32 + tip * 0.68) * mirror, ahead * mirror, out * mirror,
                          finger.joints[1] * mirror, last * mirror])
        hands[side] = [v * mirror for v in (hand.axis, hand.centre, hand.ahead)]
    rest, turns, seats = sk.seated(hands)

    def bind(place, level):
        away, near = cKDTree(coarse["place"]).query(level["place"], k=4)
        share = 1 / (away + 1e-4)
        weights = (heat[near] * (share / share.sum(1, keepdims=True))[..., None]).sum(1)
        weights = along_arm(weights, level["place"], rest)
        for side, column in (("L", 2), ("R", 0)):
            grid = tiles(level["uv"])
            ids = np.unique(level["quads"][(grid == [2, column]).all(1)])
            hand = sk.arm(side, sk.HAND)
            far = np.linalg.norm(level["place"][ids] - rest[hand], axis=1)
            beyond = (level["place"][ids] - rest[hand]) @ (rest[hand] - rest[hand - 1]) > 0
            grip = ids[beyond & (far > 0.035)]
            weights[grip] = 0
            weights[grip, hand] = 1
        return weights

    weights = bind(place, fine)
    eyes = np.load(folder / "eyes.npz")
    place = squint(place, [eyes[k] for k in eyes])
    out = sk.skin(place, weights, rest, turns, seats)
    whole = sk.skin(coarse["place"], bind(coarse["place"], coarse), rest, turns, seats)
    head = np.stack([(eyes[k] - rest[sk.HEAD]) @ turns[sk.HEAD].T + seats[sk.HEAD] for k in sorted(eyes)])
    np.savez(folder / "seated.npz", place=out, quads=quads, uv=fine["uv"], weights=weights, joints=seats,
             standing=fine["place"], coarse=whole, coarse_quads=coarse["quads"], coarse_uv=coarse["uv"],
             coarse_weights=bind(coarse["place"], coarse), eyes=head, rest=rest, turns=turns, nails=nails)
    # Steps between standing and seated, for the cloth to follow.
    steps = np.linspace(0, 1, 11)
    many = [sk.between(turns, t) for t in steps]
    roots = [rest[sk.PELVIS] * (1 - t) + sk.HIP * t for t in steps]
    places = [sk.pose(rest, m, r) for m, r in zip(many, roots)]
    share = bind(coarse["place"], coarse)
    bodies = [sk.skin(coarse["place"], share, rest, m, p) for m, p in zip(many, places)]
    np.savez(folder / "stages.npz", bodies=bodies, quads=coarse["quads"], rest=rest, turns=many, places=places,
             weights=share)
    assert abs(places[-1] - seats).max() < 2e-3, abs(places[-1] - seats).max()
    print("eyes", head.round(3).tolist(), "wrists", seats[[12, 18]].round(3).tolist(), "elbows",
          seats[[10, 16]].round(3).tolist(), "shoulders", seats[[8, 14]].round(3).tolist())


if __name__ == "__main__":
    {"stand": stand, "seat": seat}[sys.argv[1]](Path(sys.argv[2]))
