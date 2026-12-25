"""A diver's watch worn over the left cuff, where a glance down from the lake finds it.

`watchHands` in Shaders/People/Watch.h paints the hands on the dial, so they can follow the clock.
"""

import numpy as np
import skeleton as sk
from hands import unit
from shapes import Piece, block, grid, ribbon

# How far down the arm it sits, and the size of its case.
ALONG, RADIUS, HIGH = 0.533, 0.0205, 0.0105


def turned(look, profile, axes, centre, count=48):
    """A round part. `profile` lists radius and height from the outer foot to the middle of its top."""
    profile = np.asarray(profile, float)
    turn = np.arange(count) / count * 2 * np.pi
    ring = np.stack([np.cos(turn), np.sin(turn)], 1)
    local = np.concatenate([np.c_[ring * r, np.full(count, h)] for r, h in profile])
    return Piece(look, centre + local @ axes, grid(len(profile), count, True), local[:, :2].copy())


def build(sleeve, joints):
    """`sleeve` is the finished cuff in the seated pose."""
    elbow, wrist = joints[sk.arm("L", sk.ELBOW)], joints[sk.arm("L", sk.HAND)]
    ahead = unit(wrist - elbow)
    middle = elbow + ahead * (ALONG - sk.UPPER_LENGTH)
    shaft = sk.SHAFT_BIND - wrist
    shaft[0] = 0
    back = -unit(shaft - ahead * (shaft @ ahead))
    side = np.cross(back, ahead)
    off = sleeve.place - middle
    near = (np.abs(off @ ahead) < 0.012) & (sleeve.place[:, 0] < 0) & (np.linalg.norm(off, axis=1) < 0.07)
    # The cuff is not quite centred on the bone.
    middle = middle + sum(0.5 * (np.max(off[near] @ way) + np.min(off[near] @ way)) * way for way in (side, back))
    off = sleeve.place - middle
    turn, far = np.arctan2(off[near] @ side, off[near] @ back), np.hypot(off[near] @ side, off[near] @ back)
    at = np.arange(64) / 64 * 2 * np.pi - np.pi
    gap = np.abs((turn[None] - at[:, None] + np.pi) % (2 * np.pi) - np.pi)
    ring = np.array([np.percentile(far[g < 0.16], 85) for g in gap])
    for _ in range(8):
        ring = 0.5 * ring + 0.25 * (np.roll(ring, 1) + np.roll(ring, -1))
    out = np.cos(at)[:, None] * back + np.sin(at)[:, None] * side
    top = middle + back * (ring[32] + 0.0018)
    path = middle + out * (ring[:, None] + 0.0014)
    # The strap leaves the case in a straight line and bends round the wrist from there.
    lift = np.clip(1 - np.abs(at) / 0.75, 0, 1)[:, None]
    path += back * 0.0022 * lift
    axes = np.stack([ahead, side, back])
    case = [(0.0165, 0), (0.0195, 0.0012), (RADIUS, 0.003), (RADIUS, 0.0070), (0.0195, 0.0082)]
    bezel = [(0.0198, 0.0078), (0.0206, 0.0086), (0.0204, HIGH), (0.0168, HIGH + 0.0006), (0.0160, HIGH)]
    pieces = [
        ribbon("Strap", path, out, 0.0215, 0.0026, 0.35, closed=True),
        turned("Case", case, axes, top),
        turned("Bezel", bezel, axes, top),
        turned("Dial", [(0.0162, HIGH - 0.0008), (0.0001, HIGH - 0.0008)], axes, top),
        block("Case", top - side * 0.0222 + back * 0.0052, axes, (0.0042, 0.0040, 0.0042), 0.6),
    ]
    face = top + back * (HIGH - 0.0006)

    def mark(angle, inner, outer, width):
        # Twelve points up the arm's outer side, as the wearer reads it.
        way = np.cos(angle) * side + np.sin(angle) * ahead
        spot, own = face + way * (inner + outer) / 2, np.stack([way, np.cross(back, way), back])
        pieces.append(block("Lume", spot, own, (outer - inner, width, 0.0005), 0.3, 6))

    for hour in range(12):
        mark(hour / 6 * np.pi, 0.0118 if hour % 3 else 0.0102, 0.0146, 0.0014 if hour % 3 else 0.0022)
    weight = sleeve.weights[near].mean(0)
    for piece in pieces:
        piece.weights = np.tile(weight / weight.sum(), (len(piece.place), 1))
    return pieces
