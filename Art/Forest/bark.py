"""Bark, its relief and height in the same array as the leaf surfaces."""

import os
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

LIBRARY = Path(os.environ.get("KAYAK_ASSETS", Path.home() / "Projects/kayak-assets")) / "Poly Haven"
SIZE = 2048


def bark(folder, tone):
    base = LIBRARY / "Bark and soil" / folder
    find = lambda name: next(p for p in base.iterdir() if p.stem.lower() == name)
    fit = lambda name, mode: Image.open(find(name)).convert(mode).resize((SIZE, SIZE), Image.LANCZOS)
    color = np.asarray(fit("diffuse", "RGB")).astype(float) / 255
    linear = color**2.2
    grey = linear.mean(2, keepdims=True)
    linear = (grey + (linear - grey) * 0.25) / linear.mean() * np.array(tone)
    color = np.dstack([np.clip(linear, 0, 1) ** (1 / 2.2), np.ones((SIZE, SIZE))])
    normal = np.asarray(fit("nor_gl", "RGB")).astype(float) / 255
    # Blue holds the scan depth where a leaf map would hold transmission.
    relief = np.dstack([normal[..., :2], np.asarray(fit("displacement", "L")) / 255, np.asarray(fit("arm", "RGB"))[..., 1] / 255])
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
    tone = 1 + 0.10 * broad_ + 0.055 * rings + 0.05 * grain
    color = np.array([0.205, 0.205, 0.185])[None, None] * tone[..., None]
    color += (np.array([0.135, 0.165, 0.095]) - color) * (lichen * 0.75)[..., None]
    color += (np.array([0.40, 0.41, 0.37]) - color) * (pale * 0.6)[..., None]
    height = rings * 0.5 + grain * 0.35 + lichen * 1.6 + broad_
    slope = lambda axis: np.gradient(np.pad(height, 1, mode="wrap"), axis=axis)[1:-1, 1:-1]
    relief = np.dstack([0.5 - slope(1) * 0.22, 0.5 + slope(0) * 0.22, 0.5 + height * 0.12, 0.78 + lichen * 0.15])
    color = np.dstack([np.clip(color, 0, 1) ** (1 / 2.2), np.ones((SIZE, SIZE))])
    return [Image.fromarray(np.round(np.clip(v, 0, 1) * 255).astype(np.uint8), "RGBA") for v in (color, relief)]
