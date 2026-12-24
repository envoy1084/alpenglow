"""What skin paint is mixed from: blood, melanin, grain and relief, and how a texture is written."""

import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter, zoom

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Models"))
from skins import OUT, compress

# What a unit of blood or pigment takes out of red, green and blue.
BLOOD = np.array([0.10, 0.74, 0.62])
PIGMENT = np.array([0.38, 0.72, 1.02])


def tint(blood, pigment):
    return np.exp(-(np.clip(blood, -1, 3)[..., None] * BLOOD + np.clip(pigment, -1, 3)[..., None] * PIGMENT))


def blob(p, centre, size):
    return np.exp(-(((p - centre) / size) ** 2).sum(-1))


def grain(rng, blur, side):
    n = gaussian_filter(rng.standard_normal((side, side)).astype(np.float32), blur, mode="wrap")
    return n / n.std()


def enlarged(a, times=2):
    return zoom(a.astype(np.float32), times, order=1)


def slopes(height, gain):
    """Relief as slopes along U and V."""
    gy, gx = np.gradient(gaussian_filter(height, 0.5))
    slope = np.stack([-gx, gy], -1) * gain
    return slope / np.sqrt(1 + (slope**2).sum(-1, keepdims=True))


def chart(fields, quads, uv, side):
    """`fields` of a mesh laid out over its texture. Texels past the edge of the skin repeat the nearest one."""
    out = np.zeros((side, side, fields.shape[1]), np.float32)
    known = np.zeros((side, side), bool)
    reach = np.abs(uv - np.roll(uv, -1, 1)).max((1, 2)) * side
    steps = np.clip(np.ceil(reach * 1.5), 2, 96).astype(int)
    for n in np.unique(steps):
        s, t = np.meshgrid((np.arange(n) + 0.5) / n, (np.arange(n) + 0.5) / n)
        w = np.stack([(1 - s) * (1 - t), s * (1 - t), s * t, (1 - s) * t], -1).reshape(-1, 4)
        mine = np.nonzero(steps == n)[0]
        for part in np.array_split(mine, max(1, len(mine) * n * n // 1_000_000)):
            at = np.einsum("kc,qcd->qkd", w, uv[part]) * side
            x = np.clip(at[..., 0].astype(int), 0, side - 1)
            y = np.clip((side - at[..., 1]).astype(int), 0, side - 1)
            out[y, x] = np.einsum("kc,qcd->qkd", w, fields[quads[part]])
            known[y, x] = True
    near = distance_transform_edt(~known, return_distances=False, return_indices=True)
    return out[near[0], near[1]]


def write(name, color, slope, rough, hollow, transmission, preview=None):
    """The two textures of a look: colour with transmission, and slopes with roughness and hollows."""
    c = np.clip(color, 0, 1)
    srgb = np.where(c < 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)
    image = Image.fromarray(np.round(srgb * 255).astype(np.uint8), "RGB")
    if preview:
        image.resize((1024, 1024)).save(preview)
    image.putalpha(Image.fromarray(np.rint(np.clip(transmission, 0, 1) * 255).astype(np.uint8)))
    surface = np.stack([slope[..., 0] * 0.5 + 0.5, slope[..., 1] * 0.5 + 0.5, np.clip(rough, 0.2, 0.9), hollow], -1)
    compress(image, OUT / f"Paddler_{name}.color.ktx", True, True)
    pixels = Image.fromarray(np.round(np.clip(surface, 0, 1) * 255).astype(np.uint8), "RGBA")
    compress(pixels, OUT / f"Paddler_{name}.surface.ktx", False)
