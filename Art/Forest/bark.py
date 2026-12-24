"""Bark, its relief and height in the same array as the leaf surfaces."""

from functools import lru_cache

import numpy as np
from PIL import Image
from scipy import ndimage

from scans import CACHE, SCANS

SIZE = 2048


@lru_cache(maxsize=8)
def trunk_height(index):
    # Shape the coarse fissures in the silhouette. Smaller relief stays in the normal map.
    directory = CACHE / SCANS[index if index == 0 else index - 1]
    height = next(path for path in directory.iterdir() if path.stem.lower() == "displacement")
    with Image.open(height) as image:
        field = np.asarray(image.convert("L").resize((128, 128), Image.BOX), dtype=np.float32)
    return np.clip((field - field.mean()) / max(1, field.std()), -2.5, 2.5)


def bark(folder, tone):
    base = CACHE / folder
    find = lambda name: next(p for p in base.iterdir() if p.stem.lower() == name)
    fit = lambda name, mode: Image.open(find(name)).convert(mode).resize((SIZE, SIZE), Image.LANCZOS)
    color = np.asarray(fit("diffuse", "RGB")).astype(float) / 255
    linear = color**2.2
    grey = linear.mean(2, keepdims=True)
    linear = (grey + (linear - grey) * 0.25) / linear.mean() * np.array(tone)
    color = np.dstack([np.clip(linear, 0, 1) ** (1 / 2.2), np.ones((SIZE, SIZE))])
    normal = np.asarray(fit("nor_gl", "RGB")).astype(float) / 255
    # Blue holds the scan depth where a leaf map would hold transmission.
    depth = np.asarray(fit("displacement", "L")) / 255
    roughness = np.asarray(fit("arm", "RGB"))[..., 1] / 255
    relief = np.dstack([normal[..., :2], depth, np.clip(roughness, 0.42, 1)])
    return [Image.fromarray(np.round(v * 255).astype(np.uint8), "RGBA") for v in (color, relief)]


def smooth_bark(seed):
    """Beech: silver grey skin with faint rings, darker eyes and patches of lichen."""
    rng = np.random.default_rng(seed)

    def cloud(tall, wide):
        field = ndimage.gaussian_filter(rng.normal(size=(SIZE, SIZE)), (tall, wide), mode="wrap")
        return field / field.std()

    broad_, rings, grain = cloud(60, 40), cloud(2.2, 46), cloud(1.2, 2.5)
    lichen = np.clip((cloud(16, 14) + 0.5 * cloud(4, 4)) * 0.9 - 0.75, 0, 1)
    pale = np.clip((cloud(24, 18) + 0.4 * cloud(3, 3)) * 0.9 - 0.8, 0, 1)
    # Pores in young bark stretch into horizontal lenticels as the branch thickens.
    pores = np.clip(cloud(1.0, 6) - 1.85, 0, 1)
    scars = np.zeros_like(pores)
    y, x = np.ogrid[:SIZE, :SIZE]
    for cx, cy, size in rng.uniform((0, 0, 18), (SIZE, SIZE, 78), (13, 3)):
        u = ((x - cx + SIZE / 2) % SIZE - SIZE / 2) / size
        v = ((y - cy + SIZE / 2) % SIZE - SIZE / 2) / size
        rim = np.hypot(u, (v - 0.32 * u**2) * 1.45)
        scars += np.exp(-((rim - 0.68) / 0.14)**2) + np.exp(-6 * rim**2)
    tone = 1 + 0.10 * broad_ + 0.055 * rings + 0.05 * grain - 0.38 * pores - 0.39 * scars
    color = np.array([0.205, 0.205, 0.185])[None, None] * tone[..., None]
    color += (np.array([0.135, 0.165, 0.095]) - color) * (lichen * 0.75)[..., None]
    color += (np.array([0.40, 0.41, 0.37]) - color) * (pale * 0.6)[..., None]
    height = rings * 0.5 + grain * 0.35 + lichen * 1.6 + broad_ - 2.3 * pores - 2.7 * scars
    slope = lambda axis: np.gradient(np.pad(height, 1, mode="wrap"), axis=axis)[1:-1, 1:-1]
    relief = np.dstack([0.5 - slope(1) * 0.22, 0.5 + slope(0) * 0.22, 0.5 + height * 0.12, 0.78 + lichen * 0.15])
    color = np.dstack([np.clip(color, 0, 1) ** (1 / 2.2), np.ones((SIZE, SIZE))])
    return [Image.fromarray(np.round(np.clip(v, 0, 1) * 255).astype(np.uint8), "RGBA") for v in (color, relief)]
