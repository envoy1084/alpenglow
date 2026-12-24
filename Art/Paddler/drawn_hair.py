"""Short hairs drawn into a skin texture, so stubble and roots stay even where single cards get thinner than a pixel."""

import numpy as np


def texel_flow(place, row, column, flow):
    """How far a step of one metre along `flow` moves over the texture, as rows and columns."""
    down = (place[np.minimum(row + 1, len(place) - 1), column] - place[np.maximum(row - 1, 0), column]) / 2
    across = (place[row, np.minimum(column + 1, len(place) - 1)] - place[row, np.maximum(column - 1, 0)]) / 2
    a, b, c = (down * down).sum(1), (down * across).sum(1), (across * across).sum(1)
    p, q = (down * flow).sum(1), (across * flow).sum(1)
    whole = a * c - b * b
    # At an edge of the chart the places repeat or jump.
    good = (whole > 1e-20) & (np.maximum(a, c) < 9e-7)
    whole = np.where(good, whole, 1)
    return np.stack([(c * p - b * q) / whole, (a * q - b * p) / whole], 1), good


def drawn(place, share, count, flow, length, rng, dark=1.0, fine=2):
    """Coverage, 0 to 1, of `count` hairs strewn where `share` is high, `fine` times as sharp as `place`.

    `flow` gives their directions from their roots, `length` how long they are.
    """
    side = len(place)
    odds = np.cumsum(share.ravel().astype(float))
    row, column = np.divmod(np.searchsorted(odds, rng.random(count) * odds[-1]), side)
    root = place[row, column]
    ahead = flow(root) + rng.normal(0, 0.22, root.shape)
    ahead /= np.linalg.norm(ahead, axis=1, keepdims=True)
    step, good = texel_flow(place, row, column, ahead)
    reach = length(root) * rng.uniform(0.55, 1.15, count)
    step, row, column, reach = step[good], row[good], column[good], reach[good]
    path = step * reach[:, None] * fine
    # Where the chart is stretched, one hair would be drawn over half the texture.
    long = np.linalg.norm(path, axis=1)
    fit = long < 4 * np.median(long)
    path, row, column = path[fit], row[fit], column[fit]
    bend = np.stack([-path[:, 1], path[:, 0]], 1) * rng.normal(0, 0.16, len(path))[:, None]
    tone = dark * rng.uniform(0.45, 1.0, len(path))
    out = np.zeros((side * fine, side * fine), np.float32)
    texels = int(np.ceil(np.linalg.norm(path, axis=1).max())) + 1
    start = np.stack([row, column], 1) + rng.random((len(path), 2))
    start *= fine
    for t in (np.arange(texels) + 0.5) / texels:
        at = start + path * t + bend * t * t
        base = np.floor(at).astype(int)
        part = at - base
        ink = tone * np.linalg.norm(path, axis=1) / texels * (1 - 0.6 * t)
        for dr in (0, 1):
            for dc in (0, 1):
                w = (part[:, 0] if dr else 1 - part[:, 0]) * (part[:, 1] if dc else 1 - part[:, 1])
                r, c = np.clip(base[:, 0] + dr, 0, len(out) - 1), np.clip(base[:, 1] + dc, 0, len(out) - 1)
                out += np.bincount(r * len(out) + c, ink * w, out.size).reshape(out.shape).astype(np.float32)
    return 1 - np.exp(-out)
