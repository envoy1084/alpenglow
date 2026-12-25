"""Small mesh kit for the paddler's gear. A piece has places, triangles, UVs in metres and a seam distance."""

from dataclasses import dataclass, field

import numpy as np
from hands import unit


@dataclass
class Piece:
    look: str
    place: np.ndarray
    triangles: np.ndarray
    uv: np.ndarray
    # Signed metres to the nearest sewn edge. Its sign also picks between the look's two colours.
    seam: np.ndarray = None
    weights: np.ndarray = None
    tags: dict = field(default_factory=dict)

    def __post_init__(self):
        if self.seam is None:
            self.seam = np.full(len(self.place), 0.3)


def join(pieces):
    first = pieces[0]
    base = np.cumsum([0] + [len(p.place) for p in pieces[:-1]])
    whole = Piece(first.look, np.vstack([p.place for p in pieces]),
                 np.vstack([p.triangles + b for p, b in zip(pieces, base)]), np.vstack([p.uv for p in pieces]),
                 np.concatenate([p.seam for p in pieces]),
                 None if first.weights is None else np.vstack([p.weights for p in pieces]))
    for tag in ("normals", "shapes", "turns", "poses", "pose_turns", "grip", "hang"):
        if all(tag in p.tags for p in pieces):
            whole.tags[tag] = np.concatenate([p.tags[tag] for p in pieces])
    return whole


def grid(rows, columns, closed=False):
    """Triangles of a rows x columns sheet. `closed` joins the last column to the first."""
    r, c = np.meshgrid(np.arange(rows - 1), np.arange(columns if closed else columns - 1), indexing="ij")
    a, b = r * columns + c, r * columns + (c + 1) % columns
    d, e = a + columns, b + columns
    return np.stack([np.stack([a, b, e], -1), np.stack([a, e, d], -1)], 2).reshape(-1, 3)


def along(path):
    return np.r_[0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]


def resample(path, step):
    path = np.asarray(path, float)
    s = along(path)
    n = max(2, int(np.ceil(s[-1] / step)) + 1)
    return np.stack([np.interp(np.linspace(0, s[-1], n), s, path[:, k]) for k in range(path.shape[1])], 1)


def soften(path, rounds, closed=False):
    path = path.copy()
    for _ in range(rounds):
        if closed:
            path = 0.5 * path + 0.25 * (np.roll(path, 1, 0) + np.roll(path, -1, 0))
        else:
            path[1:-1] = 0.5 * path[1:-1] + 0.25 * (path[:-2] + path[2:])
    return path


def ribbon(look, path, normals, width, thick, round_=0.35, closed=False, sides=8):
    """A strap along `path`, its face looking along `normals`."""
    path, normals = np.asarray(path, float), unit(np.asarray(normals, float))
    ahead = unit(np.roll(path, -1, 0) - np.roll(path, 1, 0) if closed else np.gradient(path, axis=0))
    size = np.ones(len(path))
    if not closed:
        # The ends are closed too.
        path, normals, ahead = (np.vstack([a[:1], a, a[-1:]]) for a in (path, normals, ahead))
        size = np.r_[0.02, size, 0.02]
    across = unit(np.cross(ahead, normals))
    normals = np.cross(across, ahead)
    turn = (np.arange(sides * 2) + 0.5) / (sides * 2) * 2 * np.pi
    power = round_
    u = np.sign(np.cos(turn)) * np.abs(np.cos(turn)) ** power
    v = np.sign(np.sin(turn)) * np.abs(np.sin(turn)) ** power
    ring = path[:, None] + size[:, None, None] * (across[:, None] * (u * width / 2)[None, :, None] + normals[:, None] * (
        v * thick / 2)[None, :, None])
    s = along(path)
    uv = np.stack([np.broadcast_to(u * width / 2, (len(path), len(u))), np.broadcast_to(s[:, None], (
        len(path), len(u)))], -1)
    seam = np.broadcast_to(width / 2 - np.abs(u * width / 2), uv.shape[:2]) - 0.0
    rows = len(path)
    triangles = grid(rows + 1 if closed else rows, len(u), True)
    if closed:
        triangles = np.where(triangles >= rows * len(u), triangles - rows * len(u), triangles)
    return Piece(look, ring.reshape(-1, 3), triangles[:, ::-1], uv.reshape(-1, 2).copy(), seam.ravel().copy())


def tube(look, path, radius, closed=False, sides=8):
    path = np.asarray(path, float)
    ahead = unit(np.roll(path, -1, 0) - np.roll(path, 1, 0) if closed else np.gradient(path, axis=0))
    guide = np.where(np.abs(ahead[:, 1:2]) < 0.9, [[0, 1, 0]], [[1, 0, 0]])
    return ribbon(look, path, np.cross(np.cross(ahead, guide), ahead), radius * 2, radius * 2, 1.0, closed, sides // 2)


def block(look, centre, axes, size, round_=0.25, detail=10):
    """A rounded box: `axes` are its right, up and out directions."""
    a, b = np.meshgrid(np.linspace(-np.pi / 2, np.pi / 2, detail), np.arange(detail * 2) / (detail * 2) * 2 * np.pi,
                       indexing="ij")

    def curve(x):
        return np.sign(x) * np.abs(x) ** round_

    local = np.stack([curve(np.cos(a)) * curve(np.cos(b)), curve(np.cos(a)) * curve(np.sin(b)), curve(np.sin(a))], -1)
    local = local.reshape(-1, 3) * np.asarray(size) / 2
    return Piece(look, np.asarray(centre) + local @ np.asarray(axes), grid(detail, detail * 2, True), local[:, :2])


def distance(points, outline):
    """Signed distance to a closed outline, positive inside, and how far round it the nearest point is."""
    a, b = outline, np.roll(outline, -1, 0)
    d = b - a
    t = np.clip(((points[:, None] - a) * d).sum(2) / (d * d).sum(1), 0, 1)
    gap = points[:, None] - a - t[..., None] * d
    far = np.linalg.norm(gap, axis=2)
    k = far.argmin(1)
    i = np.arange(len(points))
    cross = (a[:, 1] > points[:, 1:2]) != (b[:, 1] > points[:, 1:2])
    with np.errstate(divide="ignore", invalid="ignore"):
        x = a[:, 0] + (points[:, 1:2] - a[:, 1]) / d[:, 1] * d[:, 0]
    inside = (cross & (points[:, :1] < x)).sum(1) % 2 == 1
    start = along(np.vstack([outline, outline[:1]]))
    return np.where(inside, far[i, k], -far[i, k]), start[k] + t[i, k] * np.linalg.norm(d[k], axis=1), a[k] + t[
        i, k, None] * d[k]


def smooth_outline(points, step=0.004, rounds=10):
    points = np.asarray(points, float)
    path = resample(np.vstack([points, points[:1]]), step)[:-1]
    return soften(path, rounds, closed=True)


def noise(points, size, seed):
    """Smooth value noise in any number of dimensions."""
    p = np.asarray(points) / size + 1000.0
    cell = np.floor(p).astype(np.int64)
    t = p - cell
    t = t * t * (3 - 2 * t)
    out = np.zeros(len(p))
    primes = np.array([73856093, 19349663, 83492791])[: p.shape[1]]
    for corner in np.ndindex(*(2,) * p.shape[1]):
        c = np.array(corner)
        key = ((cell + c) * primes).sum(1) + seed * 2654435761
        key = (key ^ (key >> 13)) * 1274126177 & 0xFFFFFFFF
        key = (key ^ (key >> 16)) & 0xFFFF
        out += key / 65535 * np.prod(np.where(c, t, 1 - t), 1)
    return out * 2 - 1
