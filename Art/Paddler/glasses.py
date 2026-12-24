"""Sunglasses for bright water: two wrapped lenses in a sports frame, and a cord that keeps them out of the lake."""

import numpy as np
from hands import unit
from scipy.spatial import cKDTree
from shapes import Piece, block, grid, join, resample, ribbon, soften, tube

# Middle of a lens, and half its width and height, in the head's own frame.
LENS, HALF = np.array([0.0352, 0.7835]), np.array([0.0295, 0.0180])
FRONT, WRAP = -0.0665, 6.4


def surface(x, y):
    """The bowed sheet that both lenses are cut from. It leans in towards the cheeks."""
    return np.stack([x, y, FRONT + WRAP * x**2 + 0.10 * (0.80 - y) + 3.0 * (y - LENS[1]) ** 2], -1)


def outline(count, side):
    """A lens is squarer at the top and falls away towards the ear."""
    turn = np.arange(count) / count * 2 * np.pi
    c, s = np.cos(turn), np.sin(turn)
    power = np.where(s > 0, 0.52, 0.80)
    x, y = np.sign(c) * np.abs(c) ** power, np.sign(s) * np.abs(s) ** power
    x = x * (1 + 0.05 * y)
    return side * (LENS[0] + HALF[0] * x), LENS[1] + HALF[1] * y * (1 - 0.16 * x) + 0.0016 * x


def lens(side):
    x, y = outline(72, side)
    share = np.linspace(0, 1, 12)[:, None]
    middle = side * LENS[0], LENS[1]
    at = surface(middle[0] + (x - middle[0]) * share, middle[1] + (y - middle[1]) * share)
    faces = grid(12, 72, True)
    return Piece("Lens", at.reshape(-1, 3), faces if side > 0 else faces[:, ::-1], at.reshape(-1, 3)[:, :2].copy())


def temple(side):
    path = np.array([
        [0.0655, 0.7925, -0.0405], [0.0700, 0.7930, -0.0310], [0.0735, 0.7935, -0.0100], [0.0775, 0.7950, 0.0150],
        [0.0805, 0.7965, 0.0380], [0.0815, 0.7945, 0.0560], [0.0800, 0.7860, 0.0720], [0.0785, 0.7730, 0.0830],
    ]) * [side, 1, 1]  # fmt: skip
    path = soften(resample(path, 0.003), 6)
    out = np.tile([side, 0.0, 0.0], (len(path), 1))
    return ribbon("Frame", path, out, 0.0062, 0.0026, 0.6), path[-1]


def cord(ends, skin, normals):
    """Hangs from both ends of the frame behind the neck."""
    low = np.array([[0.062, 0.735, 0.108], [0.034, 0.708, 0.130], [0.0, 0.700, 0.138]])
    left, right = ends
    path = np.vstack([right, low, low[-2::-1] * [-1, 1, 1], left])
    path = soften(resample(path, 0.004), 10)
    tree = cKDTree(skin)
    for _ in range(4):
        at = tree.query(path)[1]
        above = ((path - skin[at]) * normals[at]).sum(1)
        path += normals[at] * np.maximum(0.0045 - above, 0)[:, None]
        path = soften(path, 1)
    return tube("Frame", path, 0.0016)


def glasses(skin, normals):
    pieces, ends = [], []
    for side in (-1, 1):
        x, y = outline(96, side)
        rim = surface(x, y)
        out = np.array([side * 0.5, 0, -1.0]) * np.abs(rim[:, :1]) / 0.06 + [0, 0, -0.6]
        pieces.append(ribbon("Frame", rim, unit(out), 0.0022, 0.0034, 0.7, closed=True))
        # The brow bar is the strongest part and carries the hinge.
        top = y > LENS[1] + 0.55 * HALF[1]
        bar = rim[top][np.argsort(rim[top][:, 0])]
        pieces.append(ribbon("Frame", bar + [0, 0.0014, 0.0004], np.tile(unit([0.0, 0.15, -1.0]), (len(bar), 1)), 0.0052, 0.0044, 0.6))
        arm, end = temple(side)
        pieces.append(arm)
        ends.append(end)
        pieces.append(block("Frame", [side * 0.0650, 0.7920, -0.0405], np.eye(3), (0.0060, 0.0075, 0.0085), 0.5))
        # A soft pad rests on the side of the nose.
        pieces.append(block("Frame", [side * 0.0098, 0.7770, -0.0600], np.array([[0.5, 0, 0.86 * side], [0, 1, 0], [-0.86 * side, 0, 0.5]]), (0.006, 0.012, 0.0035), 0.7))
    across = np.linspace(-0.0085, 0.0085, 9)
    bridge = surface(across, 0.7900 + 0.0022 * np.cos(across / 0.0085 * np.pi / 2))
    pieces.append(ribbon("Frame", bridge, np.tile([0.0, 0.1, -1.0], (9, 1)), 0.0055, 0.0040, 0.6))
    pieces.append(cord(ends, skin, normals))
    return [join([lens(-1), lens(1)]), join(pieces)]
