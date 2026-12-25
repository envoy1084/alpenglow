"""Weaves for the paddler's clothes and the strands of the hair cards.

python Art/Paddler/cloth_maps.py    writes Assets/Skins/Paddler_*.surface.ktx: normal XY, roughness, light between threads
"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Models"))
from skins import OUT, compress

SIDE = 1024


def field(rng, blur):
    n = gaussian_filter(rng.standard_normal((SIDE, SIDE)), blur, mode="wrap")
    return n / n.std()


def plain(x, y, count):
    """Over and under threads of a plain weave."""
    u, v = x * count, y * count
    over = (np.floor(u) + np.floor(v)) % 2 == 0
    a, b = u % 1 - 0.5, v % 1 - 0.5
    warp = np.sqrt(np.clip(1 - (2 * a) ** 2, 0, 1)) * (0.6 + 0.4 * np.cos(b * np.pi))
    weft = np.sqrt(np.clip(1 - (2 * b) ** 2, 0, 1)) * (0.6 + 0.4 * np.cos(a * np.pi))
    return np.where(over, warp, weft)


def weaves():
    rng = np.random.default_rng(2)
    x, y = np.meshgrid((np.arange(SIDE) + 0.5) / SIDE, (np.arange(SIDE) + 0.5) / SIDE)
    crease = field(rng, 34)
    rib = np.maximum(np.exp(-(((x * 22) % 1 - 0.5) / 0.09) ** 2), np.exp(-(((y * 22) % 1 - 0.5) / 0.09) ** 2))
    yield "Ripstop", crease * 3 + rib * 1.6 + plain(x, y, 256) * 0.5, 0.35
    # A light shell crumples: flat facets that meet in soft ridges.
    crumple = sum(size * np.abs(field(rng, blur)) for size, blur in ((1.5, 34), (0.4, 13), (0.08, 5)))
    yield "Shell", gaussian_filter(crumple, 1.6, mode="wrap") + plain(x, y, 256) * 0.55, 0.4
    yield "Cordura", plain(x, y, 64) * 5 * (1 + 0.12 * field(rng, 5)) + field(rng, 40) * 1.5, 0.9
    slope = np.abs((y * 24) % 2 - 1)
    yield "Webbing", np.abs(np.sin((x * 24 + slope * 0.5) * np.pi)) * 7 + plain(x, y, 96) * 1.2, 0.9
    loops = np.abs(np.sin(x * 64 * np.pi)) * (0.6 + 0.4 * np.abs(np.sin((y * 64 + 0.25 * np.cos(x * 128 * np.pi)) * np.pi)))
    yield "Jersey", loops * 3.4 + field(rng, 30) * 1.6, 0.6
    yield "Twill", np.abs(np.sin((x * 48 + y * 48) * np.pi)) * 4.5 + plain(x, y, 96) * 1.5 + field(rng, 24) * 1.2, 0.8


def hair():
    """Eight tufts side by side. Colour shift in X, coverage in W. V runs from root to tip."""
    rng = np.random.default_rng(5)
    shade, cover = np.full((SIDE, SIDE), 0.5), np.zeros((SIDE, SIDE))
    rows = np.arange(SIDE)
    t = rows / SIDE
    wide = SIDE // 8
    for tuft in range(8):
        for _ in range(15):
            start = rng.uniform(0.08, 0.92)
            wave = rng.normal(0, 0.05)
            ends = rng.uniform(0.45, 1.0)
            # Strands of a tuft lean together towards its tip.
            middle = (tuft + np.clip(0.5 + (start - 0.5) * (1 - 0.8 * t) + wave * np.sin(t * 5 + start * 9), 0.03, 0.97)) * wide
            half = wide * 0.034 * np.clip(1 - t / ends, 0, 1) ** 0.7 * np.clip(0.2 + (t + 0.12 * start) * 6, 0, 1) * rng.uniform(0.8, 1.3)
            tone = rng.uniform(0.25, 0.85)
            for k in rows[t < ends]:
                a, b = int(middle[k] - half[k] - 1), int(middle[k] + half[k] + 2)
                for c in range(max(a, tuft * wide), min(b, (tuft + 1) * wide)):
                    full = np.clip(half[k] + 0.5 - abs(c + 0.5 - middle[k]), 0, 1)
                    if full > cover[k, c]:
                        cover[k, c], shade[k, c] = full, tone
    return shade, cover


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, height, dark in weaves():
        gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / 2
        gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) / 2
        length = np.sqrt(1 + gx**2 + gy**2)
        low, high = np.percentile(height, [2, 98])
        level = np.clip((height - low) / (high - low), 0, 1)
        maps = np.stack([-gx / length * 0.5 + 0.5, -gy / length * 0.5 + 0.5, 0.75 - 0.35 * level,
                         1 - dark * (1 - level) * 0.6], -1)
        compress(Image.fromarray(np.round(np.clip(maps, 0, 1) * 255).astype(np.uint8), "RGBA"),
                 OUT / f"Paddler_{name}.surface.ktx", False)
        print(name, "slope", round(float(np.hypot(gx, gy).mean()), 2), flush=True)
    shade, cover = hair()
    maps = np.stack([shade, shade, shade, cover], -1)
    compress(Image.fromarray(np.round(maps * 255).astype(np.uint8), "RGBA"), OUT / "Paddler_Hair.surface.ktx", False)


if __name__ == "__main__":
    main()
