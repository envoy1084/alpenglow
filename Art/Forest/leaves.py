"""Paint the leaf sprays and gather the bark for the trees.

Each spray grows as twigs, then every leaf or needle is laid on it with its own tilt, veins and colour.
Writes two strips with one square per layer, in the order of SEEDS: colour with cut-out,
and normal XY, light let through, roughness.
"""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

from bark import SIZE, bark, smooth_bark

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Models"))
from skins import compress  # noqa: E402

OUT = Path(__file__).resolve().parents[2] / "Assets/Forest"
DRAW = 2048
# Mirrors the order in foliage.py. Two sets of twigs follow the sprays.
SEEDS = {"spruce": 3, "beech": 5, "maple": 8, "hazel": 13, "ash": 17, "willow": 19, "alder": 23, "fir": 29, "larch": 31,
         "lime": 41, "whitebeam": 47, "yew": 53}


class Sheet:
    def __init__(self):
        self.color = np.zeros((DRAW, DRAW, 3), np.float32)
        self.alpha = np.zeros((DRAW, DRAW), np.float32)
        self.normal = np.zeros((DRAW, DRAW, 2), np.float32)
        self.glow = np.zeros((DRAW, DRAW), np.float32)

    def stamp(self, x0, y0, cover, color, normal, glow):
        h, w = cover.shape
        ax, ay = max(0, x0), max(0, y0)
        bx, by = min(DRAW, x0 + w), min(DRAW, y0 + h)
        if ax >= bx or ay >= by:
            return
        cut = np.s_[ay - y0 : by - y0, ax - x0 : bx - x0]
        here = np.s_[ay:by, ax:bx]
        c = cover[cut]
        # What lies under a leaf is in its shade.
        shade = 1 - 0.45 * ndimage.uniform_filter(c, 13)
        self.color[here] *= shade[..., None]
        self.color[here] += (color[cut] - self.color[here]) * c[..., None]
        self.normal[here] += (normal[cut] - self.normal[here]) * c[..., None]
        transmission = glow[cut] if isinstance(glow, np.ndarray) else glow
        self.glow[here] += (transmission - self.glow[here]) * c
        self.alpha[here] = np.maximum(self.alpha[here], c)

    def stick(self, a, b, wa, wb, color):
        a, b = np.array(a, float), np.array(b, float)
        pad = int(max(wa, wb)) + 3
        x0, y0 = (np.minimum(a, b) - pad).astype(int)
        x1, y1 = (np.maximum(a, b) + pad).astype(int)
        gx, gy = np.meshgrid(np.arange(x0, x1), np.arange(y0, y1))
        d = b - a
        t = np.clip(((gx - a[0]) * d[0] + (gy - a[1]) * d[1]) / max(1e-6, d @ d), 0, 1)
        ex, ey = gx - (a[0] + d[0] * t), gy - (a[1] + d[1] * t)
        width = wa + (wb - wa) * t
        r = np.hypot(ex, ey) / width
        cover = np.clip((1 - r) * width + 0.5, 0, 1).astype(np.float32)
        side = np.clip(r, 0, 1)[..., None] * np.dstack([ex, -ey]) / np.maximum(np.hypot(ex, ey), 1e-3)[..., None]
        tone = np.broadcast_to(np.array(color, np.float32) * (0.7 + 0.5 * (1 - r[..., None]).clip(0, 1)), (*r.shape, 3))
        self.stamp(x0, y0, cover, tone.astype(np.float32), side.astype(np.float32) * 0.8, 0)

    def finish(self):
        # Carry colour past the edges so that small mip levels do not turn dark.
        solid = self.alpha > 0.5
        near = ndimage.distance_transform_edt(~solid, return_distances=False, return_indices=True)
        fill = ~solid
        for grid in (self.color, self.normal, self.glow):
            grid[fill] = grid[tuple(near)][fill]
        encode = lambda v: np.round(np.clip(v, 0, 1) * 255).astype(np.uint8)
        color = np.dstack([np.clip(self.color, 0, 1) ** (1 / 2.2), self.alpha])
        relief = np.dstack([self.normal * 0.5 + 0.5, self.glow, 0.66 - self.glow * 0.27 + self.normal[..., 0] * 0.08])
        fit = lambda v: Image.fromarray(encode(v), "RGBA").resize((SIZE, SIZE), Image.BOX)
        return fit(color), fit(relief)


def outline(kind, u, v):
    """Leaf half width along its length, then vein strength, for u in 0..1 and v across."""
    s = np.sign(v) + (v == 0)
    a = np.abs(v)
    if kind == "maple":
        # Five lobes around the stalk.
        x, y = u - 0.22, v
        angle, r = np.arctan2(y, x), np.hypot(x, y)
        reach = np.zeros_like(r)
        vein = np.zeros_like(r)
        for centre, size, wide in [(0, 0.76, 0.50), (0.88, 0.68, 0.50), (-0.88, 0.68, 0.50), (1.85, 0.44, 0.60), (-1.85, 0.44, 0.60)]:
            d = (angle - centre + np.pi) % (2 * np.pi) - np.pi
            tooth = 1 + 0.035 * np.sin(np.abs(d) * 46)
            reach = np.maximum(reach, size * tooth * np.clip(1 - 0.62 * (np.abs(d) / wide) ** 1.15, 0.30, 1))
            vein = np.maximum(vein, np.exp(-((d * r) / 0.011) ** 2) * (r < size * 0.95))
            branch = np.abs((r * 7 - np.abs(d) * r * 5) % 1 - 0.5)
            vein = np.maximum(vein, 0.45 * np.exp(-((branch / 0.09) ** 2)) * (np.abs(d) < wide * 0.6))
        return reach - r, vein, np.sin(r * 22) * 0.25
    if kind == "lime":
        # Unequal heart lobes and a long point, teeth angled towards the tip.
        half = 0.48 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.64) ** 0.75
        half *= (1 + s * 0.08) * (1 + 0.035 * np.sin(u * 128 + 3 * a))
        tilt, count = 0.65, 8
    elif kind == "whitebeam":
        # Prominent parallel ribs end at double teeth.
        half = 0.355 * np.sin(np.pi * np.clip(u, 0, 1) ** 1.17) ** 0.70
        half *= 1 + 0.046 * np.sin(u * 81) + 0.025 * np.sin(u * 162)
        tilt, count = 0.48, 13
    elif kind == "hazel":
        half = 0.46 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.86) ** 0.62 * (1 + 0.05 * np.sin(u * 95))
        tilt, count = 0.62, 9
    elif kind == "willow":
        half = 0.105 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.93) ** 0.86
        tilt, count = 1.28, 18
    elif kind == "alder":
        # Broadest past the middle, with a notch at the tip.
        half = 0.39 * np.sin(np.pi * np.clip(u, 0, 1) ** 1.38) ** 0.54 * (1 + 0.034 * np.sin(u * 116))
        half -= np.clip(u - 0.94, 0, 1) * np.exp(-(a / 0.1)**2) * 6
        tilt, count = 0.53, 7
    elif kind == "ash":
        half = 0.19 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.82) ** 0.85 * (1 + 0.03 * np.sin(u * 80))
        tilt, count = 0.9, 11
    else:
        half = 0.33 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.90) ** 0.80 * (1 + 0.02 * np.sin(u * 60))
        tilt, count = 0.80, 11
    # Secondary veins curve towards the tip, in alternate pairs from the midrib.
    wave = (u - a * (tilt + 0.38 * a) + 0.008 * np.sin(22 * u + 3 * s)) * count + 0.11 * s
    vein = 0.6 * np.exp(-(((wave % 1 - 0.5) / 0.075) ** 2)) * (u > 0.04)
    vein = np.maximum(vein, np.exp(-((a / (0.018 - 0.010 * np.clip(u, 0, 1))) ** 2)))
    return half - a, vein, np.sin(wave * 2 * np.pi) * s * 0.11


def leaf(sheet, rng, kind, at, angle, length, light, curl=0.0):
    """`curl` bends the blade: the halves fold up from the midrib and the tip sinks."""
    pad = int(length * 0.75)
    cx, cy = at[0] + np.cos(angle) * length / 2, at[1] + np.sin(angle) * length / 2
    x0, y0 = int(cx) - pad, int(cy) - pad
    gx, gy = np.meshgrid(np.arange(2 * pad), np.arange(2 * pad))
    px, py = gx + x0 - at[0], gy + y0 - at[1]
    squash = rng.uniform(0.72, 1.0)
    u = (px * np.cos(angle) + py * np.sin(angle)) / length
    v = (-px * np.sin(angle) + py * np.cos(angle)) / length / squash
    v = v + 0.10 * rng.uniform(-1, 1) * np.sin(np.pi * np.clip(u, 0, 1))
    inside, vein, ripple = outline(kind, u, v)
    # A few old leaves have a torn edge, often with a dry margin around it.
    if length > 300 and np.sin(length * 0.3 + angle) > 0.36:
        gap = 0.47 + 0.29 * np.sin(angle * 8)
        bite = np.hypot((u - gap) * 0.7, inside - 0.012) - 0.027
        inside = np.where(v * np.cos(length) > 0, np.minimum(inside, bite), inside)
    cover = np.clip(inside * length + 0.5, 0, 1).astype(np.float32) * ((u > 0) & (u < 1) | (kind == "maple"))
    base = {"beech": (0.055, 0.112, 0.024), "maple": (0.054, 0.102, 0.026), "hazel": (0.053, 0.102, 0.026),
            "willow": (0.077, 0.125, 0.055), "alder": (0.041, 0.087, 0.020), "ash": (0.068, 0.116, 0.024),
            "lime": (0.045, 0.099, 0.021), "whitebeam": (0.054, 0.102, 0.046)}[kind]
    base = np.array(base) * light * rng.uniform(0.74, 1.26) * np.array([rng.uniform(0.84, 1.2), 1, rng.uniform(0.75, 1.25)])
    if kind == "whitebeam" and rng.random() < 0.23:
        base = np.array([0.132, 0.158, 0.112]) * light
    # Small cross veins fork to either side of each rib. Chlorophyll thins at the rim.
    fork = np.sin(71 * u + 141 * np.abs(v) + 1.6 * np.sin(63 * v + 21 * u))
    fine = np.sin(161 * u - 82 * v + 1.7 * np.sin(48 * u + 18 * v))
    vein = np.maximum(vein, 0.28 * np.exp(-54 * fork**2) + 0.13 * np.exp(-32 * fine**2))
    grain = rng.normal(0, 1, (2 * pad, 2 * pad)).astype(np.float32)
    mottle = 1 + 0.08 * grain + 0.33 * ndimage.uniform_filter(grain, 8) + 0.15 * np.exp(-inside.clip(0) * 34)
    # Small patches of chlorosis collect at the tip and along the thinner tissue.
    flecks = ndimage.uniform_filter(grain, 13) * 13
    wear = np.clip((flecks - 1.8) * 0.47, 0, 1) * (0.23 + 0.77 * np.clip(u, 0, 1))
    mottle += 0.07 * np.clip(flecks, -1.5, 1.5)
    tone = base[None, None] * (mottle * (1 + 0.70 * vein))[..., None]
    tone[..., 0] *= 1 + wear * 1.7
    brown = np.clip(1 - inside * 60, 0, 1) * 0.25 + wear * 0.26
    tone = tone * (1 - brown[..., None]) + np.array([0.09, 0.075, 0.02]) * brown[..., None]
    lean = rng.normal(0, 0.34, 2)
    across = ripple - np.tanh(v * 24) * (0.16 + 0.5 * curl)
    along = curl * (np.clip(u, 0, 1) - 0.35)
    normal = np.dstack([lean[0] - np.sin(angle) * across + np.cos(angle) * along,
                        lean[1] - np.cos(angle) * across - np.sin(angle) * along])
    # Veins stand proud of the blade, including in reflected light.
    dy, dx = np.gradient(vein)
    normal[..., 0] -= dx * 0.57
    normal[..., 1] += dy * 0.57
    thickness = 0.61 * vein + 0.18 * np.exp(-np.abs(v) * 12)
    transmission = np.clip(rng.uniform(0.72, 0.96) * mottle - thickness, 0.1, 1)
    sheet.stamp(x0, y0, cover, tone.astype(np.float32), normal.astype(np.float32), transmission)


# Leaf length in pixels, gap between leaves along a twig, spread of a side twig, how full the outline is.
HABIT = {
    "willow": (292, 78, 0.62, 0.27),
    "lime": (267, 122, 0.90, 0.49),
    "whitebeam": (222, 100, 0.85, 0.42),
    "alder": (198, 100, 0.87, 0.49),
    "beech": (196, 84, 0.86, 0.40),
    "maple": (310, 128, 0.90, 0.46),
    "hazel": (262, 112, 0.90, 0.42),
    "ash": (190, 330, 0.92, 0.66),
}
# The same for single twigs seen from close by, about a third of a metre long.
TWIG = {
    "willow": (555, 142, 0.61, 0.23),
    "lime": (562, 264, 0.86, 0.42),
    "whitebeam": (485, 226, 0.85, 0.38),
    "alder": (472, 212, 0.85, 0.52),
    "beech": (500, 215, 0.86, 0.34),
    "maple": (640, 330, 0.90, 0.40),
    "hazel": (570, 260, 0.90, 0.36),
    "ash": (330, 330, 0.92, 0.66),
}


def broad(kind, seed, close=False):
    """One flat spray, stalk at the bottom middle, tip at the top. Side twigs fill an egg-shaped outline.
    `close` paints a single twig of it instead."""
    rng = np.random.default_rng(seed)
    sheet = Sheet()
    size, gap, spread, full = (TWIG if close else HABIT)[kind]
    curl = 0.45 if close else 0.0
    twigs, leaves, taken = [], [], []

    def add(spot, angle, length):
        middle = spot + np.array([np.cos(angle), np.sin(angle)]) * length / 2
        # Leaves of one spray turn aside from each other to share the light.
        if any(np.hypot(*(middle - other)) < size * full for other in taken):
            return
        reach = spot + np.array([np.cos(angle), np.sin(angle)]) * length
        if not (30 < reach[0] < DRAW - 30 and 30 < reach[1] < DRAW - 10):
            return
        taken.append(middle)
        # Slender petioles are visible against the sky on the close twigs.
        if close:
            stalk = length * (0.18 if kind in ("lime", "maple") else 0.085)
            base = spot + np.array([np.cos(angle), np.sin(angle)]) * stalk
            twigs.append((spot, base, 4.8, 2.9))
            spot, length = base, length - stalk
        leaves.append((spot, angle, length))

    def leaflets(spot, angle, length):
        """An ash leaf: pairs of leaflets along a stalk, one at the end."""
        steps = 6
        if close:
            length *= 0.8
        spots = [spot + np.array([np.cos(angle + 0.05 * i), np.sin(angle + 0.05 * i)]) * length * i / steps for i in range(steps + 1)]
        for i in range(steps):
            twigs.append((spots[i], spots[i + 1], 3.5, 2.5))
        for i in range(2, steps + 1):
            for side in (1, -1):
                leaves.append((spots[i], angle + side * rng.uniform(0.85, 1.15), size * rng.uniform(0.85, 1.1)))
        leaves.append((spots[-1], angle + 0.2, size * 1.1))

    def twig(at, angle, length, width, depth):
        steps = max(3, int(length / 40))
        home, spots = angle, [np.array(at, float)]
        for i in range(steps):
            angle += rng.normal(0, 0.06) + (home - angle) * 0.25 + 0.05 * (-1) ** (i // 2)
            spots.append(spots[-1] + np.array([np.cos(angle), np.sin(angle)]) * length / steps)
        for i in range(steps):
            twigs.append((spots[i], spots[i + 1], width * (1 - i / steps * 0.7), width * (1 - (i + 1) / steps * 0.7)))
        place = lambda t: spots[min(steps, int(round(t * steps)))]
        if kind == "ash":
            # Leaves stand in pairs, crowded towards the tip.
            pairs = [(0.5, 0.85, 2.8)] if close else [(0.42, 1.25, 3.4), (0.62, 1.0, 4.0), (0.80, 0.72, 4.2), (0.96, 0.36, 3.8)]
            for t, turn, long in pairs:
                for s in (1, -1):
                    leaflets(place(t), home + s * turn * rng.uniform(0.92, 1.08), size * long * rng.uniform(0.85, 1.05))
            leaflets(spots[-1], home, size * 3.4)
            return
        if depth:
            count = max(2, round(length / (gap * (2.1 if kind == "beech" else 1.35))))
            for i in range(count):
                t = 0.10 + 0.80 * i / count
                side = 1 if i % 2 else -1
                outline = np.sin(np.pi * (0.16 + 0.80 * t) ** 0.85) ** 0.7
                reach = length * (0.50 if depth == 2 or kind != "beech" else 0.42) * outline * rng.uniform(0.85, 1.1)
                for s in ([side, -side] if kind == "maple" else [side]):
                    twig(place(t), home + s * spread * rng.uniform(0.8, 1.1), reach, width * 0.6, depth - 1)
        add(spots[-1], home + rng.normal(0, 0.12), size * rng.uniform(0.9, 1.1))
        count = max(1, int(length / gap))
        for i in range(count, 0, -1):
            t = i / (count + 0.4)
            side = 1 if i % 2 else -1
            for s in ([side, -side] if kind == "maple" else [side]):
                add(place(t), home + s * rng.uniform(0.65, 1.05), size * rng.uniform(0.72, 1.05))

    if close:
        twig([DRAW / 2, DRAW - 6], -np.pi / 2, DRAW * (0.34 if kind == "ash" else 0.66), 15, 0)
    else:
        twig([DRAW / 2, DRAW - 6], -np.pi / 2, DRAW * (0.52 if kind == "ash" else 0.86), 9, 2 if kind == "beech" else 1)
    order = rng.permutation(len(leaves))
    low = len(order) // 3
    for i in order[:low]:
        leaf(sheet, rng, kind, *leaves[i], 0.74, curl)
    for a, b, wa, wb in twigs:
        sheet.stick(a, b, wa, wb, (0.075, 0.055, 0.035))
    for i in order[low:]:
        leaf(sheet, rng, kind, *leaves[i], 1.0, curl)
    print(kind, len(leaves), "leaves", round(float((sheet.alpha > 0.5).mean()), 2), "covered", flush=True)
    return sheet.finish()


def needles_on(kind, seed, close):
    """A spray of Norway spruce, about 0.6 m long, with every needle drawn. `close` paints one shoot of it, half as long."""
    rng = np.random.default_rng(seed)
    sheet = Sheet()
    fir, larch, yew = kind == "fir", kind == "larch", kind == "yew"
    shoots = []
    big = 2.0 if close else 1.0

    def shoot(at, angle, length, width, depth):
        steps = max(4, int(length / 30))
        spots = [np.array(at, float)]
        for _ in range(steps):
            angle += rng.normal(0, 0.035)
            spots.append(spots[-1] + np.array([np.cos(angle), np.sin(angle)]) * length / steps)
        shoots.append((spots, width, depth))
        if depth:
            count = int(length / (205 if depth == 2 else 175) / big)
            for i in range(1, count + 1):
                t = i / (count + 0.8)
                spot = spots[int(t * steps)]
                for side in (1, -1):
                    if rng.random() < 0.93:
                        shoot(spot, angle + side * rng.uniform(0.72, 0.98), length * (1.02 - t) * rng.uniform(0.40, 0.58) + 60,
                              width * 0.62, depth - 1)

    shoot([DRAW / 2, DRAW - 6], -np.pi / 2, DRAW * 0.93, 8 * big, 1 if close else 2)
    needles = 0
    for layer in (0, 1):
        for spots, width, depth in shoots:
            fresh = depth == 0
            if layer:
                for i in range(len(spots) - 1):
                    sheet.stick(spots[i], spots[i + 1], width * 0.8, width * 0.7, (0.085, 0.05, 0.024))
            for i in range(len(spots) - 1):
                a, b = spots[i], spots[i + 1]
                way = np.arctan2(*(b - a)[::-1])
                for j in range(int(np.hypot(*(b - a)) / 3.1 / big ** 0.6)):
                    side = rng.choice([-1, 1])
                    root = a + (b - a) * rng.random()
                    turn = way + side * rng.uniform(0.35, 1.15) * (0.7 if layer else 1)
                    length = rng.uniform(34, 50) * (1 if fresh else 0.9) * big
                    if fir:
                        turn = way + side * rng.uniform(0.95, 1.35)
                        length *= 1.32
                    if yew:
                        turn = way + side * rng.uniform(1.02, 1.43)
                        length *= 1.6
                    if larch:
                        # Needles radiate in tufts on short spurs.
                        root = a + (b - a) * (0.27 if j % 2 else 0.85)
                        turn = way + side * rng.uniform(0.1, 1.85)
                        length *= 1.26
                    tip = root + np.array([np.cos(turn), np.sin(turn)]) * length
                    tone = np.array([0.026, 0.060, 0.017]) * (0.55 if layer == 0 else rng.uniform(0.75, 1.35))
                    if fresh and i > len(spots) * 0.6:
                        tone = tone * np.array([1.6, 1.45, 1.1])
                    if fir:
                        tone *= [0.9, 1.04, 1.6]
                    if larch:
                        tone *= [2.2, 1.95, 1.4]
                    if yew:
                        tone *= [0.62, 0.58, 0.82]
                    sheet.stick(root, tip, (4.6 if yew else 2.7) * big, (2.2 if fir else 1.5) * big, tone)
                    needles += 1
    sheet.glow[:] = np.clip(sheet.color[..., 1] * 5, 0, 0.62)
    print(kind, needles, "needles", round(float((sheet.alpha > 0.5).mean()), 2), "covered", flush=True)
    return sheet.finish()


def coverage(color):
    """Scale the alpha test to keep the area of a spray as its mip level changes."""
    alpha = np.asarray(color)[..., 3].astype(float) / 255
    whole, row = (alpha > 0.5).mean(), []
    while True:
        row.append(round(float(0.5 / np.clip(np.quantile(alpha, 1 - whole), 0.12, 0.5)), 3))
        if len(alpha) == 1:
            return row
        alpha = alpha.reshape(len(alpha) // 2, 2, -1, 2).mean((1, 3))


def layers():
    for variant in range(3):
        for kind, seed in SEEDS.items():
            paint = needles_on if kind in ("spruce", "fir", "larch", "yew") else broad
            yield paint(kind, seed + variant, variant != 0)
    yield bark("pine_bark", (0.098, 0.086, 0.076))
    yield smooth_bark(6)
    yield bark("bark_brown_02", (0.13, 0.12, 0.10))
    yield bark("knotted_pine_bark", (0.145, 0.143, 0.133))
    yield bark("bark_brown_01", (0.124, 0.117, 0.105))
    yield bark("bark_willow_02", (0.103, 0.092, 0.077))
    yield bark("tree_bark_03", (0.162, 0.147, 0.130))
    yield bark("bark_willow", (0.075, 0.069, 0.059))
    yield bark("moss_wood", (0.19, 0.17, 0.14))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    table = []
    for i, (color, relief) in enumerate(layers()):
        if i < 3 * len(SEEDS):
            table.append(coverage(color))
        compress(color, OUT / f"Leaves.{i}.ktx", True, True)
        compress(relief, OUT / f"LeavesRelief.{i}.ktx", False, True)
    (OUT / "Leaves.json").write_text(json.dumps(table))


if __name__ == "__main__":
    sys.exit(main())
