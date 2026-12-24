"""Hair as narrow cards."""

import numpy as np
from hands import unit
from shapes import Piece


def cards(look, path, facing, width, rng):
    """Cards along `path`, which holds steps x hairs x 3, wide across `facing`."""
    steps, n = path.shape[0] - 1, path.shape[1]
    ahead = unit(np.gradient(path, axis=0))
    across = unit(np.cross(ahead, facing))
    column = rng.integers(0, 8, n)
    t = np.linspace(0, 1, steps + 1)[:, None]
    w = across * (width * (1 - 0.8 * t**2) / 2)[..., None]
    place = np.stack([path - w, path + w], 2).transpose(1, 0, 2, 3)
    sides = np.stack([(column + 0.04) / 8, (column + 0.96) / 8], 1)[:, None]
    uv = np.stack(np.broadcast_arrays(sides, t[None]), -1)
    one = np.concatenate([[[2 * k, 2 * k + 1, 2 * k + 3], [2 * k, 2 * k + 3, 2 * k + 2]] for k in range(steps)])
    triangles = (one[None] + (np.arange(n) * 2 * (steps + 1))[:, None, None]).reshape(-1, 3)
    # Every hair has its own tone, carried where cloth keeps its seams.
    tone = np.repeat(rng.random(n), 2 * (steps + 1))
    card = Piece(look, place.reshape(-1, 3), triangles, uv.reshape(-1, 2), tone)
    lit = np.broadcast_to(facing, (n, 3))
    card.tags["normals"] = np.repeat(unit(lit), 2 * (steps + 1), 0)
    card.tags["roots"] = np.repeat(path[0], 2 * (steps + 1), 0)
    return card


def strands(look, root, normal, flow, length, width, rng, curl=0.35, lift=0.3, steps=3):
    """Hairs that leave the skin and bend along `flow`."""
    flow = unit(flow - normal * (flow * normal).sum(1, keepdims=True))
    t = np.linspace(0, 1, steps + 1)[:, None]
    rise = lift * t * (1 - curl * t)
    path = root + flow * (length * t)[..., None] + normal * (length * rise + 0.0001)[..., None]
    # Lit like the head under it, not like a flat card.
    return cards(look, path, normal, width, rng)


def scatter(place, normals, triangles, count, rng):
    """Random spots on a surface, and which way it faces there."""
    a, b, c = (place[triangles[:, k]] for k in range(3))
    area = np.linalg.norm(np.cross(b - a, c - a), axis=1)
    pick = rng.choice(len(triangles), count, p=area / area.sum())
    u, v = rng.random(count), rng.random(count)
    u, v = np.where(u + v > 1, 1 - u, u), np.where(u + v > 1, 1 - v, v)
    w = np.stack([1 - u - v, u, v], 1)[..., None]
    return (place[triangles[pick]] * w).sum(1), unit((normals[triangles[pick]] * w).sum(1))
