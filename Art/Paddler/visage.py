"""The paddler's head from the ICT face model: an invented identity, subdivided, with the shapes that move it.

The model is averaged from many scans, and random weights give a person who does not exist. Places come out in the head's own
frame: metres, X right, Y up, -Z forward, with the eyes where the seated rig has them.
"""

import os
from pathlib import Path

import numpy as np
import skeleton as sk
from scipy.sparse import coo_matrix, diags, vstack
from skeleton import step

MODEL = Path(os.environ.get("ICT_FACE", "research/scratchpad/human/ict/FaceXModel"))
SEED, STRENGTH = 5, 0.72
# Ranges in the model, from its README.
FACE, BACK = (0, 9230), (9230, 14034)
TEETH, TEARS, LASHES = (17006, 21496), (24692, 25018), (25304, 26384)
SCLERA = ((21451, 22221), (23021, 23791))
# Someone who looks across bright water, at ease.
REST = {
    "eyeSquint_L": 0.26, "eyeSquint_R": 0.36, "mouthSmile_L": 0.20, "mouthSmile_R": 0.07, "browDown_L": 0.16, "browDown_R": 0.05,
    "browOuterUp_R": 0.12, "mouthPress": 0.10, "cheekSquint_L": 0.12,
}  # fmt: skip
# In the order of `Face.shapes` in the game: which expressions of the model each one adds up.
SHAPES = {
    "blinkLeft": {"eyeBlink_L": 1},
    "blinkRight": {"eyeBlink_R": 1},
    "squint": {"eyeSquint": 1, "cheekSquint": 0.5},
    "lookUp": {"eyeLookUp": 1},
    "lookDown": {"eyeLookDown": 1},
    "jawOpen": {"jawOpen": 1},
    "smile": {"mouthSmile": 1, "cheekSquint": 0.3},
    "browUp": {"browInnerUp": 1, "browOuterUp": 0.7},
    "browDown": {"browDown": 1},
    "strain": {"mouthStretch": 0.6, "mouthPress": 0.5, "noseSneer": 0.35},
    "blow": {"mouthFunnel": 0.7, "mouthPucker": 0.4, "cheekPuff": 0.15},
}
MULTI_PIE = [
    1225, 1888, 1052, 367, 1719, 1722, 2199, 1447, 966, 3661, 4390, 3927, 3924, 2608, 3272, 4088, 3443, 268, 493, 1914, 2044,
    1401, 3615, 4240, 4114, 2734, 2509, 978, 4527, 4942, 4857, 1140, 2075, 1147, 4269, 3360, 1507, 1542, 1537, 1528, 1518, 1511,
    3742, 3751, 3756, 3721, 3725, 3732, 5708, 5695, 2081, 0, 4275, 6200, 6213, 6346, 6461, 5518, 5957, 5841, 5702, 5711, 5533,
    6216, 6207, 6470, 5517, 5966,
]  # fmt: skip


def read_places(path):
    return np.array([line.split()[1:4] for line in open(path) if line.startswith("v ")], float)


def read_faces(path):
    faces, corners, uv = [], [], []
    for line in open(path):
        if line.startswith("vt "):
            uv.append(line.split()[1:3])
        elif line.startswith("f "):
            parts = [p.split("/") for p in line.split()[1:]]
            faces.append([int(p[0]) - 1 for p in parts])
            corners.append([int(p[1]) - 1 for p in parts])
    return faces, corners, np.array(uv, float)


def expression(neutral, recipe):
    total = np.zeros_like(neutral)
    for name, share in recipe.items():
        sides = [name] if (MODEL / f"{name}.obj").exists() else [name + "_L", name + "_R"]
        for side in sides:
            total += share * (read_places(MODEL / f"{side}.obj") - neutral)
    return total


def subdivide(quads, count):
    """One Catmull-Clark step as a matrix from old points to new ones, and the new quads."""
    n = len(quads)
    edges = np.sort(np.stack([quads, np.roll(quads, -1, 1)], -1).reshape(-1, 2), 1)
    unique, inverse = np.unique(edges, axis=0, return_inverse=True)
    inverse = inverse.reshape(-1)
    of_quad = inverse.reshape(-1, 4)
    e = len(unique)
    quad = coo_matrix((np.full(4 * n, 0.25), (np.repeat(np.arange(n), 4), quads.ravel())), (n, count)).tocsr()
    ends = coo_matrix((np.full(2 * e, 0.5), (np.repeat(np.arange(e), 2), unique.ravel())), (e, count)).tocsr()
    beside = coo_matrix((np.ones(4 * n), (inverse, np.repeat(np.arange(n), 4))), (e, n)).tocsr()
    faces_at = np.asarray(beside.sum(1)).ravel()
    inner = faces_at == 2
    edge = diags(np.where(inner, 0.5, 1.0)) @ ends + diags(np.where(inner, 0.25, 0.0)) @ (beside @ quad)
    # Points: the usual rule inside, the curve rule along an open rim.
    at_quad = coo_matrix((np.ones(4 * n), (quads.ravel(), np.repeat(np.arange(n), 4))), (count, n)).tocsr()
    at_edge = coo_matrix((np.ones(2 * e), (unique.ravel(), np.repeat(np.arange(e), 2))), (count, e)).tocsr()
    degree = np.maximum(np.asarray(at_quad.sum(1)).ravel(), 1)
    valence = np.maximum(np.asarray(at_edge.sum(1)).ravel(), 1)
    rim_edges = diags((~inner).astype(float))
    on_rim = np.asarray((at_edge @ rim_edges).sum(1)).ravel() > 0
    smooth = (
        diags(1 / degree / valence) @ (at_quad @ quad)
        + diags(2 / valence / valence) @ (at_edge @ ends)
        + diags((valence - 3) / valence)
    )
    rim = diags(np.full(count, 0.5)) + 0.25 * (at_edge @ rim_edges @ ends)
    point = diags((~on_rim).astype(float)) @ smooth + diags(on_rim.astype(float)) @ rim
    whole = vstack([point, edge, quad]).tocsr()
    middle = count + e + np.arange(n)
    new = np.stack(
        [
            np.stack([quads[:, k], count + of_quad[:, k], middle, count + of_quad[:, k - 1]], 1)
            for k in range(4)
        ],
        1,
    ).reshape(-1, 4)
    return whole, new


def split_corners(uv):
    """Texture corners of the quads `subdivide` makes, in the same order."""
    middle = uv.mean(1)
    half = (uv + np.roll(uv, -1, 1)) / 2
    return np.stack([np.stack([uv[:, k], half[:, k], middle, half[:, k - 1]], 1) for k in range(4)], 1).reshape(-1, 4, 2)


class Visage:
    """The head before it is cut into pieces."""

    def __init__(self, eyes):
        faces, corners, uv = read_faces(MODEL / "generic_neutral_mesh.obj")
        neutral = read_places(MODEL / "generic_neutral_mesh.obj")
        weights = np.random.default_rng(SEED).normal(0, STRENGTH / 0.96, 100)
        place = neutral.copy()
        for i, w in enumerate(weights):
            place += w * (read_places(MODEL / f"identity{i:03d}.obj") - neutral)
        place += expression(neutral, REST)
        shapes = [expression(neutral, recipe) for recipe in SHAPES.values()]
        turn = np.array([-0.01, 0.01, -0.01])
        self.balls = [self.ball(place[a:b] * turn) for a, b in SCLERA]
        # The eyes sit where the rig expects them, whatever the identity did to the skull.
        offset = eyes.mean(0) - np.mean([b[0] for b in self.balls], 0)
        self.place = self.uneven(place * turn + offset)
        self.balls = [(middle + offset, radius) for middle, radius in self.balls]
        self.shapes = np.stack([s * turn for s in shapes], 1)
        self.faces, self.corners, self.uv = faces, corners, uv
        self.marks = self.place[MULTI_PIE]

    @staticmethod
    def uneven(place):
        """Nobody's halves match: the nose leans, the jaw sits a little to one side and one cheek is fuller."""
        x, y, z = place.T
        front = step(0.01, -0.03, z)
        out = place.copy()
        out[:, 0] += 0.0011 * np.exp(-(((y - 0.752) / 0.016) ** 2) - (x / 0.022) ** 2) * front
        out[:, 0] -= 0.0014 * step(0.735, 0.690, y) * front
        out[:, 0] += 0.0012 * np.exp(-(((y - 0.735) / 0.025) ** 2) - ((x - 0.052) / 0.02) ** 2) * front
        out[:, 1] += 0.0009 * step(0.012, 0.040, x) * step(0.797, 0.806, y) * front
        return out

    @staticmethod
    def ball(points):
        """Middle and radius of the white of an eye, without the bulge of the cornea."""
        for _ in range(3):
            a = np.c_[2 * points, np.ones(len(points))]
            s = np.linalg.lstsq(a, (points**2).sum(1), rcond=None)[0]
            radius = np.sqrt(s[3] + s[:3] @ s[:3])
            points = points[np.linalg.norm(points - s[:3], axis=1) < radius * 1.01]
        return s[:3], radius

    def part(self, span, rounds=1):
        """Points, shapes, quads and corner UVs of a range of faces, subdivided."""
        rows = range(*span)
        quads = np.array([(self.faces[i] + self.faces[i][-1:])[:4] for i in rows])
        corner = np.array([(self.corners[i] + self.corners[i][-1:])[:4] for i in rows])
        ids, quads = np.unique(quads, return_inverse=True)
        quads = quads.reshape(-1, 4)
        place, shapes, uv = self.place[ids], self.shapes[ids], self.uv[corner]
        for _ in range(rounds):
            matrix, new = subdivide(quads, len(place))
            place = matrix @ place
            shapes = (matrix @ shapes.reshape(len(shapes), -1)).reshape(-1, *shapes.shape[1:])
            uv = split_corners(uv)
            quads = new
        return place, shapes, quads, uv
