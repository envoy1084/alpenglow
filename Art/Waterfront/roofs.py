"""Tiled roofs and boarded walls for boathouses and landing stages."""

import numpy as np

from mesh import shift, spin, unit

RAFTER = (0.55, 0.5, 0.45)


def tiled(m, ridge_z0, ridge_z1, x0, x1, eave, ridge, thick=0.05):
    """One slope from an eave at x0 up to the ridge at x1, running along Z. Plain clay tiles laid in courses."""
    length = abs(ridge_z1 - ridge_z0)
    low, high = np.array([x0, eave]), np.array([x1, ridge])
    slope = np.linalg.norm(high - low)
    along = unit(high - low)
    out = np.array([-along[1], along[0]]) * (1 if along[0] > 0 else -1)
    middle = (ridge_z0 + ridge_z1) / 2
    # Boarding under the tiles.
    c = (low + high) / 2 - out * 0.035
    m.beam("Siding", (*(low - out * 0.035), middle), (*(high - out * 0.035), middle), length - 0.06, 0.022, RAFTER)
    if m.far:
        corner = [[*low, ridge_z0], [*low, ridge_z1], [*high, ridge_z1], [*high, ridge_z0]]
        corner = np.array(corner) + [*(out * 0.02), 0]
        m.add("Tile", corner, [[*out, 0]] * 4, np.array([[0, 0], [length, 0], [length, slope], [0, slope]]) / 1.3,
              [0, 1, 2, 0, 2, 3])
        return c
    wide, show = 0.172, 0.155
    rows, columns = int(slope / show), int(length / wide)
    wide, show = length / columns, slope / rows
    rng = m.rng
    j, i = np.meshgrid(np.arange(columns + 1), np.arange(rows), indexing="xy")
    n = i.size
    z = ridge_z0 + np.sign(ridge_z1 - ridge_z0) * np.clip((j + 0.5 * (i % 2)) * wide - wide / 2, -0.01, length)
    s = i * show - 0.03 + rng.normal(0, 0.004, i.shape)
    lift = 0.022 + rng.exponential(0.0022, i.shape)
    half = wide / 2 - 0.0025
    # Each tile: four cross points over its width at the drip edge and at its head, plus the drop at the front.
    t = np.array([-1, -0.55, 0.55, 1.0])
    drip = np.array([0.028, 0.004, 0.004, 0.028])
    zz = z[..., None] + t * half
    zz = np.clip(zz, min(ridge_z0, ridge_z1), max(ridge_z0, ridge_z1))
    front, back = s[..., None] + drip, np.repeat((s + show + 0.05)[..., None], 4, 2)
    lower, upper = np.repeat(lift[..., None], 4, 2), np.full_like(zz, 0.004)

    def world(along_, out_, z_):
        p = low + along_[..., None] * along + out_[..., None] * out
        return np.concatenate([p, z_[..., None]], -1)

    a, b, d = world(front, lower, zz), world(back, upper, zz), world(front, lower - 0.016, zz)
    points = np.stack([a, b, a, d], 2).reshape(-1, 3)
    normal = np.zeros((n, 4, 4, 3))
    tilt = unit(np.array([*(out * 1.0 - along * 0.10), 0]))
    normal[:, :2] = tilt
    normal[:, 2:] = [*(-along), 0]
    cell = rng.integers(0, 8, (n, 2))
    u = (cell[:, :1] + 0.08 + 0.84 * (t + 1) / 2) / 8
    v0, v1 = (cell[:, 1:] + 0.08) / 8, (cell[:, 1:] + 0.92) / 8
    uv = np.stack([np.stack([u, np.repeat(v0, 4, 1)], 2), np.stack([u, np.repeat(v1, 4, 1)], 2)] * 2, 1)
    uv[:, 3] = uv[:, 2] + [0, 0.012]
    k = np.arange(3)
    strip = lambda p, q: np.stack([p + k, p + k + 1, q + k, q + k, p + k + 1, q + k + 1], 1).reshape(-1)  # noqa: E731
    one = np.concatenate([strip(0, 4), strip(8, 12)])
    m.add("Tile", points, normal.reshape(-1, 3), uv.reshape(-1, 2), one + 16 * np.arange(n)[:, None])
    return c


def gable(m, half, eave, ridge, z0, z1, over=0.45, barge=True):
    """Both slopes with ridge caps, rafters, bargeboards and gutters. The ridge runs along Z over X = 0."""
    a, b = min(z0, z1) - over, max(z0, z1) + over
    rise = (ridge - eave) / half
    x, y = half + over, eave - rise * over
    for side in (-1, 1):
        tiled(m, a, b, side * x, side * 0.02, y, ridge)
        count = max(2, round((b - a) / 0.75))
        for i in range(count + 1):
            z = a + 0.1 + (b - a - 0.2) * i / count
            if not m.far:
                m.beam("Timber", (side * (x - 0.06), y - 0.115, z), (side * 0.03, ridge - 0.12, z), 0.08, 0.12, RAFTER)
        if barge:
            for z in (a, b):
                m.beam("Siding", (side * x, y - 0.03, z), (0, ridge - 0.015, z), 0.03, 0.2, (0.8, 0.75, 0.7), board=2)
        t = np.linspace(-np.pi, 0, 7)
        gutter = np.stack([np.stack([side * (x + 0.055) + 0.062 * np.cos(t), y - 0.02 + 0.062 * np.sin(t),
                                     np.full(7, z)], 1) for z in (a, b)])
        m.grid("SteelZinc", gutter, (0.5, 0.42, 0.36), flip=True)
    caps = 1 if m.far else round((b - a) / 0.36)
    for i in range(caps):
        z = a + (b - a) * np.array([i, i + 1.12]) / caps
        t = np.linspace(-0.15, np.pi + 0.15, 9)
        r = np.array([[0.105], [0.092]])
        points = np.stack(np.broadcast_arrays(r * np.cos(t), ridge - 0.02 + r * np.sin(t), z[:, None]), 2)
        u, v = m.rng.integers(0, 8, 2) / 8
        m.grid("Tile", points, uv=np.stack(np.broadcast_arrays(u + 0.01 + t / np.pi * 0.09, v + np.array([[0.01], [0.11]])), 2))


def boarded(m, a, b, low, high, top=None, tint=(1, 1, 1), width=0.17, gap=0.004, battens=True, holes=()):
    """Upright boards with cover strips from a to b (XZ), outside to the right of a → b.

    `top` gives the height at a place 0..1 along it, for gables. Holes are (from, to, sill, head) in metres.
    """
    a, b = np.asarray(a, float), np.asarray(b, float)
    length = np.linalg.norm(b - a)
    turn = np.degrees(np.arctan2(-(b - a)[1], (b - a)[0]))
    # Make a board joint at each jamb. Otherwise the size of the opening depends on the board pitch.
    cuts = sorted([0, length, *(x for hole in holes for x in hole[:2])])
    with m.at(shift(a[0], 0, a[1]), spin(turn)):
        boards = []
        for start, end in zip(cuts, cuts[1:]):
            count = max(1, round((end - start) / width)) if not m.far else max(2, round((end - start) / 0.9))
            wide = (end - start) / count
            boards.extend((start + (i + 0.5) * wide, wide) for i in range(count))
        for x, wide in boards:
            peak = high if top is None else top(x / length)
            spans = [(low + m.rng.uniform(-0.015, 0.015), peak)]
            for start, end, sill, head in holes:
                if start < x < end:
                    spans = [(low, sill), (head, peak)]
            shade = np.array(tint) * m.rng.uniform(0.82, 1.14)
            for bottom, end in spans:
                if end - bottom > 0.03:
                    m.board("Siding", x, (bottom + end) / 2, 0, wide - gap, end - bottom, 0.022, shade, 0.4)
                    if battens and not m.far:
                        m.board("Siding", x + wide / 2, (bottom + end) / 2, 0.02, 0.045, end - bottom, 0.02, shade * 0.9, 0.4)
