"""Cap, short hair, brows, lashes and eyes for the seated head."""

import numpy as np
from hands import turn as rotate
from hands import unit
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree
from shapes import Piece, block, grid, join, noise, ribbon, soften, tube

CROWN = np.array([0, 0.815, 0.055])
EYE = 0.01205
AROUND = 160


def cap_line(z):
    """Height of the cap's lower edge."""
    return 0.836 - 0.17 * (z + 0.045)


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
    r[-3:] = r[-3:].mean()
    v = np.linspace(0, 1, rows)[:, None]
    front = np.exp(-((turn / 0.95) ** 2))
    # Room for hair, a stiff front that stands up, and cloth that caves in between the seams.
    lift = (
        0.0050 + 0.007 * np.sin(np.pi * np.clip(v, 0, 1) ** 0.8) + 0.009 * front * np.sin(np.pi * np.clip(v * 1.1, 0, 1))
    )
    panel = (turn / (np.pi / 3)) % 1
    gap = np.abs(panel - np.round(panel)) * (np.pi / 3) * np.cos(rise) * r
    lift -= 0.0016 * np.exp(-((gap / 0.003) ** 2)) * (v < 0.97)
    lift += 0.0032 * noise((d * 3).reshape(-1, 3), 0.55, 4).reshape(rows, AROUND) * np.sin(np.pi * v)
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
    reach = 0.070 * np.clip(np.cos(a / wide * np.pi / 2), 0, 1) ** 0.62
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


def strands(root, normal, flow, length, width, rng, curl=0.35, lift=0.3, steps=3):
    """Cards that leave the skin and bend along `flow`."""
    n = len(root)
    flow = unit(flow - normal * (flow * normal).sum(1, keepdims=True))
    across = unit(np.cross(flow, normal))
    places, uvs = [], []
    column = rng.integers(0, 8, n)
    for k in range(steps + 1):
        t = k / steps
        rise = lift * t * (1 - curl * t)
        p = root + flow * (length * t)[:, None] + normal * (length * rise + 0.0002)[:, None]
        w = across * width[:, None] * (1 - 0.8 * t**2) / 2
        places.append(np.stack([p - w, p + w], 1))
        uvs.append(
            np.stack(
                [np.stack([(column + 0.04) / 8, np.full(n, t)], 1), np.stack([(column + 0.96) / 8, np.full(n, t)], 1)], 1
            )
        )
    place, uv = np.stack(places, 1), np.stack(uvs, 1)
    one = np.concatenate([[[2 * k, 2 * k + 1, 2 * k + 3], [2 * k, 2 * k + 3, 2 * k + 2]] for k in range(steps)])
    triangles = (one[None] + (np.arange(n) * 2 * (steps + 1))[:, None, None]).reshape(-1, 3)
    # Every tuft has its own tone, carried where cloth keeps its seams.
    tone = np.repeat(rng.random(n), 2 * (steps + 1))
    card = Piece("Hair", place.reshape(-1, 3), triangles, uv.reshape(-1, 2), tone)
    # Lit like the head under it, not like a flat card.
    card.tags["normals"] = np.repeat(normal, 2 * (steps + 1), 0)
    return card


def scatter(place, normals, triangles, count, rng):
    a, b, c = (place[triangles[:, k]] for k in range(3))
    area = np.linalg.norm(np.cross(b - a, c - a), axis=1)
    pick = rng.choice(len(triangles), count, p=area / area.sum())
    u, v = rng.random(count), rng.random(count)
    u, v = np.where(u + v > 1, 1 - u, u), np.where(u + v > 1, 1 - v, v)
    w = np.stack([1 - u - v, u, v], 1)[..., None]
    return (place[triangles[pick]] * w).sum(1), unit((normals[triangles[pick]] * w).sum(1))


def scalp(p):
    """How thick hair grows here, 0 to 1. Also used to shade the skin under it."""
    x, y, z = np.abs(p[:, 0]), p[:, 1], p[:, 2]

    def step(a, b, v):
        t = np.clip((v - a) / (b - a), 0, 1)
        return t * t * (3 - 2 * t)

    ear = np.exp(-(((z - 0.070) / 0.028) ** 4) - ((y - 0.770) / 0.037) ** 4) * step(0.053, 0.063, x)
    front = np.where(y > 0.845, -0.02, np.interp(y, [0.755, 0.79, 0.815, 0.845], [0.030, 0.026, 0.016, -0.02]))
    side = step(front - 0.007, front + 0.010, z) * step(0.754, 0.786, y)
    nape = step(0.716, 0.765, y) * step(0.088, 0.102, z)
    return np.maximum(np.where(z < 0.098, side, 0), nape) * (1 - np.clip(ear * 1.6, 0, 1))


def hair(place, normals, triangles, rng):
    middle = place[triangles].mean(1)
    grows = (scalp(middle) > 0.15) & (middle[:, 1] < cap_line(middle[:, 2]) + 0.006)
    root, normal = scatter(place, normals, triangles[grows], 17200, rng)
    thick = scalp(root)
    keep = rng.random(len(root)) < thick
    root, normal, thick = root[keep], normal[keep], thick[keep]
    high = np.clip((root[:, 1] - 0.735) / 0.08, 0, 1)
    back = np.clip((root[:, 2] - 0.05) / 0.08, 0, 1)[:, None]
    flow = np.array([0, -0.75, 0.65]) * (1 - back) + np.array([0, -1.0, 0.05]) * back
    flow = flow + rng.normal(0, 0.26, root.shape)
    length = (0.0024 + 0.005 * high) * rng.uniform(0.75, 1.2, len(root)) * (0.5 + 0.5 * thick)
    return strands(root, normal, flow, length, rng.uniform(0.00027, 0.00081, len(root)), rng, lift=0.16)


def brow_offset(p):
    """Where a point lies across a brow: 0 on its line, 1 and -1 at its edges. Also used to shade the skin under it."""
    x = np.abs(p[..., 0])
    line = np.interp(x, [0.012, 0.022, 0.038, 0.048, 0.058], [0.8003, 0.8015, 0.8034, 0.8026, 0.7986])
    wide = np.interp(x, [0.011, 0.016, 0.036, 0.050, 0.059], [0.0018, 0.0039, 0.0042, 0.0028, 0.0004])
    return (p[..., 1] - line - 0.001 * np.sign(p[..., 0])) / wide


def brows(place, normals, triangles, rng):
    middle = place[triangles].mean(1)
    near = (middle[:, 2] < 0.0) & (abs(middle[:, 1] - 0.808) < 0.016) & (abs(middle[:, 0]) < 0.07)
    root, normal = scatter(place, normals, triangles[near & (normals[triangles[:, 0]][:, 2] < 0.2)], 6800, rng)
    x, off = np.abs(root[:, 0]), brow_offset(root)
    keep = (np.abs(off) < 1) & (x > 0.011) & (x < 0.059) & (rng.random(len(root)) < 1.05 - np.abs(off) * 0.75)
    root, normal, off, x = root[keep], normal[keep], off[keep], x[keep]
    side = np.sign(root[:, 0])
    up = np.interp(x, [0.012, 0.020, 0.040, 0.058], [1.5, 0.75, 0.25, -0.35]) - off * 0.35
    flow = np.stack([side, up, 0 * up], 1) + rng.normal(0, 0.12, root.shape)
    length = rng.uniform(0.0035, 0.007, len(root))
    return strands(root, normal, flow, length, rng.uniform(0.00029, 0.00039, len(root)), rng, lift=0.12)


def lashes(place, eyes, rng):
    """Follow the rim of each eye's opening."""
    pieces, tears = [], []
    for eye in eyes:
        q = place - eye
        r = np.linalg.norm(q, axis=1)
        lid = (r > EYE * 0.99) & (r < EYE * 1.16) & (q[:, 2] < 0)
        q = q[lid]
        for upper, count, size in ((True, 130, 0.0036), (False, 60, 0.0018)):
            rim = []
            for x in np.linspace(-0.0107, 0.0107, count):
                # Restrict each search to its lid, including at the corners of the eye.
                near = q[np.abs(q[:, 0] - x) < 0.0009]
                half = near[near[:, 1] > -0.0015] if upper else near[near[:, 1] < -0.0015]
                if len(half):
                    rim.append(half[half[:, 1].argmin() if upper else half[:, 1].argmax()])
            rim = soften(np.array(rim), 8) * 1.015
            out = unit(np.stack([rim[:, 0], np.full(len(rim), 0.008 if upper else -0.012), 0 * rim[:, 0]], 1))
            normal = unit(np.stack([out[:, 0] * 0.4, out[:, 1] * (0.1 if upper else 0.3), -np.ones(len(rim))], 1))
            flow = np.stack([out[:, 0] * 0.8, np.full(len(rim), 0.42 if upper else -0.5), np.zeros(len(rim))], 1)
            flow += rng.normal(0, 0.10, flow.shape)
            length = size * rng.uniform(0.75, 1.1, len(rim)) * (0.7 + 0.3 * np.sin(np.linspace(0.2, 2.9, len(rim))))
            card = strands(
                eye + rim,
                normal,
                flow,
                length,
                np.full(len(rim), 0.00054),
                rng,
                curl=0.45,
                lift=2.6 if upper else 1.8,
                steps=4,
            )
            pieces.append(card)
            if not upper:
                tears.append(tube("Tear", eye + rim + [0, 0.00016, -0.00014], 0.00031, sides=6))
    return pieces, tears


def eyeballs(eyes):
    """Spheres whose UV is the angle from the line of sight, so the shader can draw the iris."""
    pieces = []
    for eye in eyes:
        rows, columns = 40, 48
        polar = np.linspace(0, 1, rows)[:, None] ** 1.3 * 2.1
        turn = np.arange(columns) / columns * 2 * np.pi
        d = np.stack([np.sin(polar) * np.cos(turn), np.sin(polar) * np.sin(turn), -np.cos(polar) * np.ones(columns)], -1)
        cornea = 0.00072 * np.clip(1 - (polar / 0.50) ** 2, 0, 1) ** 1.2
        uv = np.stack([polar * np.cos(turn), polar * np.sin(turn)], -1)
        # The axis of the opening sits below the centre of the globe.
        d = d @ rotate([1, 0, 0], -0.102).T
        pieces.append(
            Piece(
                "Eye", (eye + d * (EYE + cornea[..., None])).reshape(-1, 3), grid(rows, columns, True), uv.reshape(-1, 2)
            )
        )
    return pieces


def beard(place, normals, triangles, rng):
    """Short, irregular tufts follow the jaw and the upper lip."""
    height = place[triangles, 1].mean(1)
    front = place[triangles, 2].mean(1)
    grows = (height < 0.759) & (height > 0.647) & (front < 0.031) & (normals[triangles, 2].mean(1) < 0.45)
    root, n = scatter(place, normals, triangles[grows], 36000, rng)
    x, y = abs(root[:, 0]), root[:, 1]
    variation = noise(root, 0.011, 83)
    jaw = np.clip((0.686 + 0.84 * x - y + variation * 0.006) / 0.018 + 0.5, 0, 1)
    lip = np.exp(-(((y - 0.721 + 0.002 * variation + 0.25 * (x - 0.01)) / 0.0042) ** 2) - ((x - 0.013) / 0.012) ** 4)
    mouth = np.exp(-(((y - 0.704) / 0.011) ** 4) - (x / 0.027) ** 8)
    density = np.maximum(jaw, lip) * (1 - mouth) * np.clip((y - 0.649) / 0.015, 0, 1)
    keep = rng.random(len(x)) < density * (0.82 + 0.22 * variation)
    root, n = root[keep], n[keep]
    flow = np.stack([root[:, 0] * 9, np.full(len(root), -1.0), np.full(len(root), 0.55)], 1)
    flow += rng.normal(0, 0.38, flow.shape)
    return strands(
        root,
        n,
        flow,
        rng.uniform(0.00065, 0.00215, len(root)),
        rng.uniform(0.00015, 0.00032, len(root)),
        rng,
        lift=0.66,
        steps=1,
    )
