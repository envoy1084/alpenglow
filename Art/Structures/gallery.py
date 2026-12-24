"""The four horizontal strips of the middle-distance joinery atlas, built at the same scale as the close mesh."""

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt, gaussian_filter

LOUVRES, CROSS, SAWN, BLOOMS = range(4)
SKIN = "Built_Gallery"


def rect(row, length, start=0):
    low, high = -(row + 0.98) / 4, -(row + 0.02) / 4
    return [[start, low], [start + length, low], [start + length, high], [start, high]]


def railing(wall, u, v, deep, style, ends):
    # A full bay has four crossed panels or eighteen sawn boards.
    a, b = u
    crossed = style.railing == "crossed"
    row = CROSS if crossed else SAWN

    def span(start, end, length):
        repeats = max(1, round(length / (0.62 if crossed else 0.146))) / (4 if crossed else 18)
        height = np.array([0, 0.94, 0])
        wall.mesh.quads(SKIN, [[start, end, end + height, start + height]], [rect(row, repeats)], tint=style.balcony)

    span(wall.at(a, v, deep), wall.at(b, v, deep), b - a)
    if ends:
        span(wall.at(a, v, 0), wall.at(a, v, deep), deep)
        span(wall.at(b, v, deep), wall.at(b, v, 0), deep)
    wall.box(style.balcony_skin, u, (v + 0.92, v + 0.98), (deep - 0.055, deep + 0.055), "", tint=style.balcony)


def flowers(size, rng):
    image = Image.new("RGBA", (size * 4, size), (54, 72, 27, 0))
    draw = ImageDraw.Draw(image)
    for layer in range(3):
        for _ in range(95):
            x, y = rng.uniform(0, 4), rng.uniform(0.21, 0.6)
            drop = rng.uniform(0.05, 0.38)
            for i in range(15):
                leaf = i > 4 or layer == 0
                radius = rng.uniform(0.017, 0.046) if leaf else rng.uniform(0.011, 0.032)
                tone = [84, 107, 35] if leaf else rng.choice([[208, 15, 30], [218, 44, 79], [250, 121, 139], [166, 9, 28]])
                rgb = tuple(np.clip(np.array(tone) * rng.uniform(0.52 + 0.1 * layer, 1.09), 0, 255).astype(int))
                px = x + rng.normal(0, 0.031)
                py = y + (i / 15 * drop if leaf else rng.normal(0, 0.035))
                for off in (-4, 0, 4):
                    box = np.array([px + off - radius, py - radius * 0.9, px + off + radius, py + radius]) * size
                    draw.ellipse(tuple(box), fill=rgb)
    return np.asarray(image)


def atlas(profile, size=512):
    rng = np.random.default_rng(713)
    y, x = np.meshgrid((np.arange(size) + 0.5) / size, (np.arange(size * 4) + 0.5) / (size * 4), indexing="ij")
    u = (x * 8) % 1
    border = (u < 0.105) | (u > 0.895) | (y < 0.08) | (y > 0.92) | (abs(y - 0.5) < 0.031)
    slat = ((y * 18) % 1) * 0.84
    shutters = np.where(border, 1.0, 0.19 + slat)
    u = abs((x * 4) % 1 - 0.5)
    rail = (y < 0.11) | ((y > 0.85) & (y < 0.955))
    cross = rail | (abs(2 * u - abs(y - 0.48) * 2.6) < 0.105) | (u < 0.036) | (u > 0.456)
    width = np.interp(np.clip((y - 0.09) / 0.8, 0, 1), *np.array(profile).T)
    sawn = rail | ((abs((x * 18) % 1 - 0.5) * 0.146 < width) & (y < 0.91))
    petals = flowers(size, rng)
    alpha = np.vstack([np.ones_like(x), cross, sawn, petals[..., 3] > 0])
    height = np.vstack([shutters, cross, sawn, petals[..., 1] / 128])
    height += 0.034 * rng.normal(size=height.shape)
    dy, dx = np.gradient(gaussian_filter(height, 1.5, mode="wrap"))
    rim = np.minimum(1, distance_transform_edt(alpha) / 6)
    light = 152 + 76 * height + 12 * rim
    rgba = np.dstack([light, light, light * 0.98, 255 * alpha])
    rgba[-size:] = petals
    surface = np.dstack([128 - dx * 420, 128 + dy * 420, 155 + 32 * height, 164 + 91 * rim])
    return [Image.fromarray(np.clip(k, 0, 255).astype(np.uint8)) for k in (rgba, surface)]
