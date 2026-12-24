"""The cap, built over the skull that wears it."""

import numpy as np
from hands import unit
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree
from shapes import Piece, block, grid, join, noise, ribbon
from skeleton import step

CROWN = np.array([0, 0.815, 0.055])
AROUND = 160


def cap_line(z):
    """Height of the cap's lower edge."""
    return 0.8265 - 0.20 * (z + 0.045)


class Skull:
    """Distance from the middle of the head to the skin by direction."""

    def __init__(self, place):
        q = place - CROWN
        r = np.linalg.norm(q, axis=1)
        turn = np.arctan2(q[:, 0], -q[:, 2])
        rise = np.arcsin(q[:, 1] / r)
        tree = cKDTree(np.stack([np.cos(rise) * np.sin(turn), np.sin(rise), -np.cos(rise) * np.cos(turn)], 1))
        self.tree, self.r = tree, r

    def radius(self, direction):
        away, near = self.tree.query(unit(direction), k=12)
        w = 1 / (away + 0.01) ** 2
        return (self.r[near] * w).sum(-1) / w.sum(-1)


def dome(direction, radius):
    """The smoothest surface near these radii: a polynomial of the direction, even from left to right."""
    x, y, z = np.moveaxis(direction, -1, 0)
    terms = np.stack([x ** (2 * a) * y**b * z**c for a in range(3) for b in range(4) for c in range(4) if 2 * a + b + c < 4], -1)
    share = np.linalg.lstsq(terms.reshape(-1, terms.shape[-1]), radius.ravel(), rcond=None)[0]
    return terms @ share


def cap(skull):
    turn = np.arange(AROUND) / AROUND * 2 * np.pi - np.pi
    flat = np.stack([np.sin(turn), np.zeros(AROUND), -np.cos(turn)], 1)
    low = np.zeros(AROUND)
    for _ in range(12):
        d = flat * np.cos(low)[:, None] + [0, 1, 0] * np.sin(low)[:, None]
        p = CROWN + d * skull.radius(d)[:, None]
        low = np.arctan2(cap_line(p[:, 2]) - CROWN[1], np.hypot(p[:, 0], p[:, 2] - CROWN[2]))
    rows = 34
    rise = low + (np.pi / 2 - low) * np.linspace(0, 1, rows)[:, None] ** 0.92
    d = flat * np.cos(rise)[..., None] + np.array([0, 1, 0]) * np.sin(rise)[..., None]
    r = skull.radius(d.reshape(-1, 3)).reshape(rows, AROUND)
    r = gaussian_filter(r, (2, 3), mode=("nearest", "wrap"))
    v = np.linspace(0, 1, rows)[:, None]
    # Six sewn panels make a dome, whatever bumps and crown the skull has.
    r += (dome(d, r) - r) * step(0.05, 0.45, v)
    front = np.exp(-((turn / 0.95) ** 2))
    # Room for hair, a stiff front that stands up, and cloth that caves in between the seams.
    lift = (
        0.0032 + (0.0022 + 0.0014 * np.abs(np.sin(turn))) * np.sin(np.pi * np.clip(v, 0, 1) ** 0.8) + 0.0065 * front * np.sin(np.pi * np.clip(v * 1.1, 0, 1))
    )
    panel = (turn / (np.pi / 3)) % 1
    gap = np.abs(panel - np.round(panel)) * (np.pi / 3) * np.cos(rise) * r
    lift -= 0.0016 * np.exp(-((gap / 0.003) ** 2)) * step(1, 0.86, v)
    lift += 0.0022 * noise((d * 3).reshape(-1, 3), 0.55, 4).reshape(rows, AROUND) * np.sin(np.pi * v)
    place = CROWN + d * (r + lift)[..., None]
    seam = np.minimum(gap, np.abs(v - 0.0) * 0.12 - 0.030 + 0.03)
    # Turn the edge under so the cap has a hem.
    hem = [
        CROWN + d[0] * (r[0] + lift[0] - t)[:, None] + [0, h, 0]
        for t, h in ((0.0015, -0.0012), (0.003, 0.0), (0.004, 0.006))
    ]
    whole = np.concatenate([np.array(hem[::-1]), place])
    uv = np.stack(
        [
            np.broadcast_to(turn * 0.09, whole.shape[:2]),
            np.broadcast_to(np.arange(len(whole))[:, None] * 0.0035, whole.shape[:2]),
        ],
        -1,
    )
    gap = np.vstack([gap[:1]] * 3 + [seam])
    shell = Piece("Cap", whole.reshape(-1, 3), grid(len(whole), AROUND, True)[:, ::-1], uv.reshape(-1, 2), gap.ravel())
    button = block(
        "Cap",
        place[-1].mean(0) + [0, 0.001, 0],
        np.array([[1, 0, 0], [0, 0, -1], [0, 1, 0]]),
        (0.013, 0.013, 0.007),
        0.9,
    )

    # The peak: a curved board that grows out of the front edge.
    wide = 1.02
    a = np.linspace(-wide, wide, 49)
    root = np.stack([np.interp(a, turn, place[1][:, k]) for k in range(3)], 1)
    reach = 0.074 * np.clip(np.cos(a / wide * np.pi / 2), 0, 1) ** 0.62
    top, seams = [], []
    steps = np.linspace(-0.06, 1, 16)
    for t in steps:
        ahead = np.stack([np.sin(a) * 0.30, np.full(len(a), -0.17), -np.ones(len(a))], 1)
        p = root + unit(ahead) * (reach * t)[:, None]
        p[:, 1] -= 0.14 * np.clip(t, 0, 1) * p[:, 0] ** 2 / 0.07 * np.sin(np.pi * reach / 0.14)
        top.append(p)
        seams.append(np.abs(((1 - t) * reach + 0.002) % 0.0085 - 0.00425) + 0.0002)
    top = np.array(top)
    under = top - [0, 0.0028, 0]
    lip = (top[-1:] + under[-1:]) / 2 + unit(np.stack([np.sin(a) * 0.4, a * 0, -np.ones(len(a))], 1)) * 0.0013
    sheet = np.concatenate([top, lip, under[::-1]])
    uv = np.stack(
        [
            np.broadcast_to(root[:, 0], sheet.shape[:2]),
            np.broadcast_to(np.arange(len(sheet))[:, None] * 0.0045, sheet.shape[:2]),
        ],
        -1,
    )
    seams = np.vstack([seams, seams[-1:], seams[::-1]])
    peak = Piece("Peak", sheet.reshape(-1, 3), grid(len(sheet), len(a)), uv.reshape(-1, 2), seams.ravel())
    # A webbing adjustment band with a low plastic slider at the nape.
    back = np.linspace(-0.59, 0.59, 35)
    direction = np.stack([np.sin(back), np.zeros(len(back)), np.cos(back)], 1)
    edge = np.stack([np.interp((np.pi - back + np.pi) % (2 * np.pi) - np.pi, turn, place[3, :, k]) for k in range(3)], 1)
    band = ribbon("Peak", edge + direction * 0.0018, direction, 0.014, 0.0024)
    slider = block(
        "Peak",
        edge[9] + direction[9] * 0.004,
        np.stack([np.cross([0, 1, 0], direction[9]), [0, 1, 0], direction[9]]),
        (0.018, 0.018, 0.005),
        0.3,
    )
    return [join([shell, button]), peak, band, slider]

