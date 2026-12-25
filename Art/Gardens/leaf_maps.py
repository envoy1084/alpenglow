"""Paint what the gardens add to the leaf maps of the forest: apple, cherry laurel, thuja, hydrangea, vegetables, flowers.

Run after Art/Forest/leaves.py and bank.py. Appends the layers from GARDEN on to Assets/Forest/Leaves and Leaves.json.
"""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

sys.path[:0] = [str(Path(__file__).resolve().parents[1] / folder) for folder in ("Forest", "Models")]
from foliage import APPLE, BLOOM, FLOWER, GARDEN, HYDRANGEA, KITCHEN, LAUREL, THUJA  # noqa: E402
from leaf_sheet import DRAW, Sheet  # noqa: E402
from leaves import OUT, broad, coverage, leaf  # noqa: E402
from skins import compress  # noqa: E402

HALF = DRAW // 2


def ball(sheet, x, y, r, tone, rough=0.0, lean=(0.0, 0.0)):
    """A small lit globe: a fruit, a floret or a bud. `lean` tips it with the side of the head it sits on."""
    n = int(r) + 2
    gy, gx = np.mgrid[-n:n, -n:n] / r
    far = np.hypot(gx, gy)
    cover = np.clip((1 - far) * r + 0.5, 0, 1).astype(np.float32)
    normal = np.clip(np.dstack([gx * 0.85 + lean[0], -gy * 0.85 - lean[1]]), -0.95, 0.95).astype(np.float32)
    colour = np.asarray(tone, np.float32) * (0.62 + 0.38 * np.sqrt(np.clip(1 - far**2, 0, 1)))[..., None]
    sheet.stamp(int(x) - n, int(y) - n, cover, colour.astype(np.float32), normal, rough)


def fruiting(seed):
    """A twig of apple with two of its fruit. They hang in front of some leaves and behind others."""
    rng = np.random.default_rng(seed)
    sheet = Sheet()
    stem = [np.array([HALF + 40 * np.sin(k * 0.9), DRAW - 6 - k * 195.0]) for k in range(9)]
    for k in range(8):
        sheet.stick(stem[k], stem[k + 1], 15 - k * 1.3, 14 - k * 1.3, (0.070, 0.052, 0.036))
    back, front = [], []
    for k in range(1, 9):
        for side in (1, -1):
            if rng.random() < 0.86:
                angle = -np.pi / 2 + side * rng.uniform(0.55, 1.55)
                (back if rng.random() < 0.55 else front).append((stem[k], angle, rng.uniform(270, 420)))
    front.append((stem[8], -np.pi / 2, 460))
    for item in back:
        leaf(sheet, rng, "apple", *item, 0.72, 0.4)
    for x, y in ((HALF - 215, 1120), (HALF + 235, 700)):
        r = rng.uniform(112, 128)
        sheet.stick((x, y - r * 0.8), (HALF, y - 330), 6, 7, (0.08, 0.06, 0.03))
        ball(sheet, x, y, r, (0.25, 0.070, 0.022))
        gy, gx = np.mgrid[-120:120, -120:120] / r
        blush = np.clip(1 - np.hypot(gx + 0.35, gy - 0.3), 0, 1) * (np.hypot(gx, gy) < 0.96)
        sheet.stamp(int(x) - 120, int(y) - 120, (blush * 0.85).astype(np.float32),
                    np.broadcast_to(np.float32([0.30, 0.24, 0.035]), (240, 240, 3)), np.dstack([gx, -gy]).astype(np.float32) * 0.85, 0.0)
    for item in front:
        leaf(sheet, rng, "apple", *item, 1.0, 0.4)
    return sheet.finish()


def laurel(seed):
    """Long leaves like leather that stand up along a green shoot. Their wax throws back the sky."""
    color, relief = broad("laurel", seed, True)
    surface = np.asarray(relief).copy()
    surface[..., 2] = (surface[..., 2] * 0.42).astype(np.uint8)
    surface[..., 3] = (surface[..., 3] * 0.62).astype(np.uint8)
    return color, Image.fromarray(surface, "RGBA")


def thuja(seed):
    """Flat sprays of scales: a stem with side shoots left and right, each lined with short tips. Daylight shows between them."""
    rng = np.random.default_rng(seed)
    sheet = Sheet()
    shoots = []

    def grow(at, angle, length, width, depth):
        steps = max(3, int(length / 34))
        spots = [np.array(at, float)]
        for _ in range(steps):
            # Side shoots bend back towards the tip of the spray.
            angle += rng.normal(0, 0.04) - 0.035 * np.sin(angle + np.pi / 2) * (depth == 1)
            spots.append(spots[-1] + np.array([np.cos(angle), np.sin(angle)]) * length / steps)
        count = int(length / (88, 52)[depth < 2]) if depth else 0
        for i in range(1, count + 1):
            t = i / (count + 1)
            side = 1 if i % 2 else -1
            reach = length * 0.50 * (1.10 - t) ** 0.8 * rng.uniform(0.55, 1.15) if depth > 1 else rng.uniform(70, 125) * (1.15 - 0.6 * t)
            grow(spots[int(t * steps)], angle + side * rng.uniform(0.62, 0.86), reach + 20, width * (0.80, 0.92)[depth < 2], depth - 1)
        shoots.append((spots, width, depth, rng.uniform(0.72, 1.22)))

    grow((HALF, DRAW - 6), -np.pi / 2, DRAW * 0.92, 27, 2)
    for spots, width, depth, light in sorted(shoots, key=lambda s: -s[2]):
        fresh = 1 - depth / 2
        for i, (a, b) in enumerate(zip(spots, spots[1:])):
            t = i / len(spots)
            tone = np.array([0.030, 0.069, 0.020]) * light * (0.80 + 0.5 * fresh * t) * [1 + 0.3 * fresh * t, 1, 1]
            # Scales overlap like tiles, so a shoot is a string of short swellings.
            for k in range(2):
                p, q = a + (b - a) * k / 2, a + (b - a) * (k + 1.25) / 2
                sheet.stick(p, q, width * (0.80 - 0.2 * t), width * (0.52 - 0.2 * t), tone * (1 + 0.12 * k))
    sheet.glow[:] = np.clip(sheet.color[..., 1] * 3, 0, 0.35)
    return sheet.finish()


def quarter(sheet, column, row):
    """Middle of the foot of a quarter, with a margin so that small mip levels do not mix neighbours."""
    return np.array([(column + 0.5) * HALF, (row + 1) * HALF - 40.0])


def keep_inside(sheet):
    """Clear a gutter between the quarters."""
    for axis in range(2):
        at = [slice(None)] * 2
        for low, high in ((0, 14), (HALF - 14, HALF + 14), (DRAW - 14, DRAW)):
            at[axis] = slice(low, high)
            sheet.alpha[tuple(at)] = 0


HEADS = [((0.50, 0.165, 0.29), (0.62, 0.36, 0.44)), ((0.46, 0.47, 0.33), (0.25, 0.34, 0.13)),
         ((0.20, 0.23, 0.55), (0.40, 0.38, 0.62)), ((0.46, 0.030, 0.045), (0.55, 0.08, 0.07))]


def blooms(seed):
    """Four heads of hydrangea, each a dome of florets with four petals: pink, white, blue and red."""
    rng = np.random.default_rng(seed)
    sheet = Sheet()
    for index, (tone, other) in enumerate(HEADS):
        middle = np.array([(index % 2 + 0.5) * HALF, (index // 2 + 0.5) * HALF])
        spots = []
        for _ in range(2600):
            a, r = rng.uniform(0, 2 * np.pi), np.sqrt(rng.random()) * 415
            # Heads are flattened and never quite round.
            p = np.array([np.cos(a) * r * (1 + 0.10 * np.sin(2 * a + index)), np.sin(a) * r * (0.88 + 0.08 * np.sin(3 * a + index))])
            if all(np.hypot(*(p - q)) > 58 for q in spots):
                spots.append(p)
        for p in sorted(spots, key=lambda q: -np.hypot(*q)):
            deep = np.hypot(*p) / 430
            own = np.array(tone) + (np.array(other) - tone) * rng.random() ** 1.5
            own = own * rng.uniform(0.55, 1.15) * (1.05 - 0.55 * deep**2)
            lean = p / 430 * 0.6
            turn, size = rng.uniform(0, np.pi / 2), rng.uniform(27, 34)
            for k in range(4):
                a = turn + k * np.pi / 2
                ball(sheet, *(middle + p + np.array([np.cos(a), np.sin(a)]) * size * 0.82), size * 0.86, own * rng.uniform(0.82, 1.1), 0.55, lean)
            ball(sheet, *(middle + p), 9, own * 0.45, 0.3)
    keep_inside(sheet)
    return sheet.finish()


def kitchen(seed):
    """A head of lettuce from above, a leaf of cabbage, a shoot of beans and a tuft of leeks."""
    rng = np.random.default_rng(seed)
    sheet = Sheet()
    middle = np.array([0.5, 0.5]) * HALF
    for ring, (count, size, light) in enumerate(((13, 400, 0.8), (11, 340, 1.1), (8, 250, 1.45), (5, 160, 1.9))):
        for k in range(count):
            a = 2 * np.pi * k / count + ring * 0.4 + rng.normal(0, 0.12)
            leaf(sheet, rng, "hydrangea", middle + np.array([np.cos(a), np.sin(a)]) * 14, a, size * rng.uniform(0.88, 1.06), light, 0.7)
    foot = quarter(sheet, 1, 0)
    sheet.stick(foot, foot - [0, 170], 20, 13, (0.16, 0.20, 0.10))
    leaf(sheet, rng, "bean", foot - [0, 150], -np.pi / 2, 800, 0.95, 0.5)
    foot = quarter(sheet, 0, 1)
    for k in range(6):
        a, b = foot - [18 * np.sin(k), k * 125], foot - [18 * np.sin(k + 1), (k + 1) * 125]
        sheet.stick(a, b, 7, 6, (0.07, 0.10, 0.03))
        for side in (-1, 1):
            root = b + np.array([side * 90, -45])
            sheet.stick(b, root, 4, 3, (0.07, 0.11, 0.03))
            for turn in (-0.95, 0.0, 0.95):
                leaf(sheet, rng, "bean", root, -np.pi / 2 + side * 0.95 + turn, rng.uniform(170, 225), rng.uniform(0.8, 1.15), 0.4)
    foot = quarter(sheet, 1, 1)
    for k in range(17):
        lean = (k - 8) * 0.052 + rng.normal(0, 0.03)
        spots = [foot + np.array([(k - 8) * 4.0, 0])]
        for i in range(8):
            lean *= 1.18
            spots.append(spots[-1] + np.array([np.sin(lean), -np.cos(lean)]) * rng.uniform(85, 112))
        for i in range(8):
            tone = np.array([0.050, 0.098, 0.052]) * rng.uniform(0.8, 1.2) * (0.8 + i * 0.05)
            sheet.stick(spots[i], spots[i + 1], 17 - i * 1.7, 15 - i * 1.7, tone)
    keep_inside(sheet)
    return sheet.finish()


def flowers(seed):
    """Stems of the border in bloom: rudbeckia, phlox, daisies and lavender."""
    rng = np.random.default_rng(seed)
    sheet = Sheet()
    for index in range(4):
        foot = quarter(sheet, index % 2, index // 2)
        for k in range(15 if index == 3 else 9):
            lean = rng.normal(0, 0.24)
            tall = rng.uniform(560, 900) if k else 900
            spots = [foot + np.array([rng.normal(0, 26), 0])]
            for i in range(6):
                spots.append(spots[-1] + np.array([np.sin(lean * (0.6 + i * 0.15)), -np.cos(lean)]) * tall / 6)
            for i in range(6):
                sheet.stick(spots[i], spots[i + 1], 6, 5, (0.055, 0.095, 0.03))
                if index != 3 and i < 5:
                    for side in (-1, 1):
                        leaf(sheet, rng, "laurel" if index else "apple", spots[i], -np.pi / 2 + side * rng.uniform(0.5, 1.2), rng.uniform(150, 240),
                             rng.uniform(1.0, 1.5), 0.3)
            x, y = np.clip(spots[-1], [index % 2 * HALF + 90, index // 2 * HALF + 90], None)
            if index in (0, 2):
                petal, heart = (((0.62, 0.30, 0.012), (0.05, 0.022, 0.012)), ((0.68, 0.68, 0.62), (0.50, 0.30, 0.02)))[index // 2]
                for a in np.linspace(0, 2 * np.pi, 14)[:-1]:
                    way = np.array([np.cos(a), np.sin(a) * 0.74])
                    sheet.stick((x, y) + way * 16, (x, y) + way * 62, 10, 11, np.array(petal) * rng.uniform(0.8, 1.1))
                ball(sheet, x, y, 21, heart)
            elif index == 1:
                for _ in range(26):
                    p = rng.normal(0, 1, 2) * [36, 28]
                    ball(sheet, x + p[0], y + 24 + p[1], 17, np.array([0.50, 0.13, 0.34]) * rng.uniform(0.75, 1.2), 0.5)
            else:
                for i in range(17):
                    p = spots[-1] + (spots[-3] - spots[-1]) * i / 17
                    ball(sheet, max(p[0], HALF + 40) + rng.normal(0, 6), p[1] + 30, 14, np.array([0.17, 0.11, 0.40]) * rng.uniform(0.75, 1.25), 0.4)
    keep_inside(sheet)
    return sheet.finish()


# In the order of the layers.
PAINTERS = {APPLE: lambda: fruiting(61), APPLE + 1: lambda: fruiting(62), LAUREL: lambda: laurel(67), THUJA: lambda: thuja(71),
            HYDRANGEA: lambda: broad("hydrangea", 73, True), BLOOM: lambda: blooms(79), KITCHEN: lambda: kitchen(83), FLOWER: lambda: flowers(89)}


def main(only):
    table = OUT / "Leaves.json"
    rows = json.loads(table.read_text())
    # One row for each spray and twig of the forest, and one for the single blades of the bank.
    first = GARDEN - 9
    old, rows = rows[first:], rows[:first]
    for index, (layer, paint) in enumerate(PAINTERS.items()):
        if only and str(layer) not in only:
            rows.append(old[index])
            continue
        color, relief = paint()
        rows.append(coverage(color))
        compress(color, OUT / f"Leaves.{layer}.ktx", True, True)
        compress(relief, OUT / f"LeavesRelief.{layer}.ktx", False, True)
        alpha = ndimage.zoom((np.asarray(color)[..., 3] > 127).astype(float), 0.125, order=1) > 0.5
        across = np.flatnonzero(alpha.any(0)) / alpha.shape[1]
        print(layer, "covers", round(float(alpha.mean()), 2), "from", round(float(across[0]), 2), "to", round(float(across[-1]), 2), flush=True)
    table.write_text(json.dumps(rows))


if __name__ == "__main__":
    main(sys.argv[1:])
