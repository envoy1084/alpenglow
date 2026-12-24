"""The simulated shirt as a piece to draw: folded hems, seams, weave and the folds of every key pose."""

import numpy as np
import skeleton as sk
from correctives import residual
from hands import unit
from portrait import corner_cut, smooth_normals
from scipy.sparse import coo_matrix, diags
from shapes import Piece, grid
from skeleton import step

NECK_BAND, SLEEVE_BAND = 0.017, 0.021


def border(quads):
    """Directed edges that only one quad has."""
    ends = np.stack([quads, np.roll(quads, -1, 1)], -1).reshape(-1, 2)
    known = set(map(tuple, ends))
    return np.array([e for e in map(tuple, ends) if e[::-1] not in known])


class Hems:
    """Turns the cloth in along its open edges, whatever pose it is in."""

    # How far in from the edge and how far under the cloth each row of the fold lies.
    ROWS = np.array([[-0.0004, 0.0007], [0.0002, 0.0014], [0.0040, 0.0017], [0.0090, 0.0017]])

    def __init__(self, quads, count):
        self.quads, self.count = quads, count
        self.edge = border(quads)
        self.rim, flat = np.unique(self.edge, return_inverse=True)
        flat = flat.reshape(-1, 2)
        n = len(self.rim)
        rows = [self.rim[flat]] + [count + n * k + flat for k in range(len(self.ROWS))]
        self.turned = np.vstack([np.stack([b[:, 0], b[:, 1], a[:, 1], a[:, 0]], 1)[:, ::-1] for a, b in zip(rows, rows[1:])])
        self.source = np.r_[np.arange(count), np.tile(self.rim, len(self.ROWS))]
        self.flat = flat
        # Which quad and which corners of it each edge belongs to.
        found = {(q[k], q[k - 3]): (i, k, k - 3) for i, q in enumerate(quads) for k in range(4)}
        self.sides = np.array([found[tuple(e)] for e in self.edge])

    def pattern(self, uv):
        """Texture corners of the cloth and its folds, which go on past the edge."""
        quad, a, b = self.sides.T
        first, second = uv[quad, a], uv[quad, b]
        ahead = second - first
        out = np.stack([ahead[:, 1], -ahead[:, 0]], 1)
        out *= np.sign((out * (first - uv[quad].mean(1))).sum(1, keepdims=True))
        out = unit(out)
        rows = [0.0, *np.cumsum([0.0009, 0.0009, 0.0038, 0.0050])]
        strips = [
            np.stack([first + out * p, second + out * p, second + out * q, first + out * q], 1)[:, ::-1]
            for p, q in zip(rows, rows[1:])
        ]
        return np.vstack([uv, *strips])

    def fold(self, place):
        normal = smooth_normals(place, self.quads)
        ahead = np.zeros((len(self.rim), 3))
        step_ = place[self.edge[:, 1]] - place[self.edge[:, 0]]
        for k in range(2):
            np.add.at(ahead, self.flat[:, k], step_)
        n = normal[self.rim]
        inward = np.cross(n, unit(ahead + 1e-12))
        rings = [place[self.rim] + inward * a - n * b for a, b in self.ROWS]
        return np.vstack([place, *rings])


def evened(place, quads, neck, rounds=1):
    """Takes the jitter of single threads out of a simulated pose. The elastic neckband lies in one smooth curve."""
    ends = np.stack([quads, np.roll(quads, -1, 1)], -1).reshape(-1, 2)
    ends = np.vstack([ends, ends[:, ::-1]])
    link = coo_matrix((np.ones(len(ends)), ends.T), (len(place),) * 2).tocsr()
    link = link.multiply(1 / np.asarray(link.sum(1))).tocsr()
    for _ in range(rounds):
        for share in (0.5, -0.52):
            place = place + share * (link @ place - place)
    rim = np.unique(border(quads))
    tight = step(0.024, 0.010, neck)[:, None]
    # Along the rim only the rim counts, or the hole would grow.
    ring = np.zeros(len(place), bool)
    ring[rim] = True
    alone = diags(ring.astype(float)) @ link @ diags(ring.astype(float))
    alone = diags(1 / np.maximum(np.asarray(alone.sum(1)).ravel(), 1e-9)) @ alone
    mixed = diags((~ring).astype(float)) @ link + alone
    for _ in range(24):
        for share in (0.5, -0.51):
            place = place + share * tight * (mixed @ place - place)
    return place


def seams(lines):
    """Signed metres to the nearest sewn edge, negative on the ribbed neckband."""
    neck, sleeve, armhole, shoulder = lines.T
    ribbed = neck - NECK_BAND
    others = np.abs(np.stack([sleeve - SLEEVE_BAND, armhole, shoulder]))
    away = np.minimum(others.min(0), np.abs(ribbed))
    return np.where(ribbed < 0, -np.minimum(away, -ribbed), away)


def build(figure, data, draped):
    quads, count = data["quads"], len(data["place"])
    hems = Hems(quads, count)
    poses = [hems.fold(evened(p.astype(float), quads, data["lines"][:, 0])) for p in draped[1:]]
    whole = np.vstack([quads, hems.turned])
    lines, weights = data["lines"][hems.source], data["weights"][hems.source]
    # A band of double cloth stands out from the rest, and its seam draws it in.
    ribbed = lines[:, 0] - NECK_BAND
    band = 0.0012 * step(0.0005, -0.0030, ribbed) - 0.0007 * np.exp(-((ribbed / 0.0025) ** 2))
    band += 0.0006 * step(0.001, -0.001, lines[:, 1] - SLEEVE_BAND)
    band[count:] = 0
    poses = [p + smooth_normals(p, whole) * band[:, None] for p in poses]
    normals = [smooth_normals(p, whole) for p in poses]
    moves, turns = residual(weights, figure.joints, poses[0], normals[0], poses[1:], normals[1:])
    uv = hems.pattern(data["uv"])
    piece, ids = corner_cut(poses[0], whole, uv, "Shirt")
    piece.uv[:, 1] = 1 - piece.uv[:, 1]
    piece.weights = weights[ids]
    piece.seam = seams(lines)[ids]
    edge = np.zeros(len(weights))
    edge[hems.rim] = 1
    piece.tags["edge"] = edge[ids]
    piece.tags.update(normals=normals[0][ids], poses=moves[ids], pose_turns=turns[ids])
    return piece


def collar_floor(shirt):
    """Closes the neckline, which is only seen with the head left out."""
    rim = shirt.place[(shirt.seam < 0) & (shirt.tags["edge"] > 0)]
    middle = rim.mean(0)
    order = np.argsort(np.arctan2(rim[:, 0] - middle[0], middle[2] - rim[:, 2]))
    rim = rim[order][:: max(1, len(rim) // 48)]
    rings = np.array([middle + (rim - middle) * share - [0, 0.008, 0] for share in (0.96, 0.5, 0.02)])
    count = len(rim)
    floor = Piece("Floor", rings.reshape(-1, 3), grid(3, count, True), rings.reshape(-1, 3)[:, [0, 2]].copy())
    return sk.rigid(floor, sk.NECK)
