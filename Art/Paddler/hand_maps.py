"""Paint the hands, and make the pores and the diffusion table that all skin shares.

python Art/Paddler/hand_maps.py FOLDER    writes Assets/Skins/Paddler_Hands.*.ktx, Pores and Diffusion

Made from noise and from places on the body. The left hand has the left half of the texture, the right hand the right half.
"""

import sys
from pathlib import Path

import numpy as np
from assemble import hands_layout
from complexion import MEAN
from PIL import Image
from pigment import OUT, chart, compress, enlarged, grain, slopes, tint, write
from portrait import smooth_normals
from shapes import noise
from skeleton import step

SIDE = 4096


def paint(folder):
    seated = np.load(folder / "seated.npz")
    rng = np.random.default_rng(11)
    low = SIDE // 2
    standing = seated["standing"]
    quads, uv = hands_layout(seated)
    fields = chart(np.c_[standing, smooth_normals(standing, seated["quads"])], quads, uv, low)
    q, n = fields[..., :3], fields[..., 3:]

    def cloud(size, seed):
        return noise(q.reshape(-1, 3), size, seed).reshape(low, low)

    blood = 0.16 + 0.11 * cloud(0.022, 1) + 0.12 * cloud(0.007, 2) + 0.05 * cloud(0.0025, 3)
    pigment = 0.10 + 0.05 * cloud(0.030, 4) + 0.02 * cloud(0.006, 5)
    nail, rim, folds = np.zeros((low, low)), np.zeros((low, low)), np.zeros((low, low))
    for middle, ahead, out, second, last in seated["nails"]:
        d = q - middle
        a, o = d @ ahead, d @ out
        b = np.linalg.norm(d - a[..., None] * ahead - o[..., None] * out, axis=-1)
        facing = step(0.15, 0.45, n @ out)
        shape = ((np.abs(a) / 0.0062) ** 4 + (b / 0.0056) ** 4) ** 0.25
        mine = facing * (np.linalg.norm(d, axis=-1) < 0.016)
        nail = np.maximum(nail, mine * step(1.06, 0.94, shape))
        rim = np.maximum(rim, mine * np.exp(-(((shape - 1.04) / 0.07) ** 2)))
        for joint, size in ((second, 0.010), (last, 0.007)):
            e = q - joint
            near = np.exp(-(((e @ ahead) / (size * 0.6)) ** 2)) * (np.linalg.norm(e, axis=-1) < size * 2.2)
            folds = np.maximum(folds, near * step(0.0, 0.5, n @ out))
        blood += 0.18 * np.exp(-((np.linalg.norm(q - middle, axis=-1) / 0.012) ** 2))
    # Redder at knuckles and tips, with pale veins.
    blood += folds * 0.24 + rim * 0.18
    pigment += folds * 0.10
    veins = np.exp(-(((cloud(0.017, 21) + 0.35 * cloud(0.008, 22)) / 0.07) ** 2)) * (1 - nail)
    color = MEAN * 1.02 * tint(blood * (1 - 0.6 * nail), pigment * (1 - 0.6 * nail))
    color *= 1 - veins[..., None] * np.array([0.11, 0.055, 0.02])

    color = np.stack([enlarged(color[..., k]) for k in range(3)], -1)
    nail, folds, fingers = map(enlarged, (nail, folds, step(0.912, 0.840, q[..., 1])))
    freckle = step(2.0, 2.6, grain(rng, 4.0, SIDE)) * (1 - nail)
    color *= 1 - freckle[..., None] * np.array([0.16, 0.24, 0.30])
    pore = np.minimum(grain(rng, 1.7, SIDE) + 0.6, 0) * 0.55
    net = -np.abs(grain(rng, (1.1, 4.0), SIDE)) * 0.48 - np.abs(grain(rng, (4.0, 1.1), SIDE)) * 0.48
    height = pore + net + grain(rng, 7, SIDE) * 0.72
    creased = -np.abs(grain(rng, (1.3, 16), SIDE)) - np.abs(grain(rng, (16, 1.3), SIDE))
    height = (height + folds * creased * 1.3) * (1 - 0.93 * nail)
    color *= (1 + 0.06 * np.clip(height / 1.5, -1.5, 1))[..., None]
    rough = 0.58 - 0.24 * nail + 0.035 * grain(rng, 24, SIDE)
    return color, slopes(height, 0.36), rough, np.clip(1 + 0.10 * np.minimum(height, 0), 0.6, 1), 0.07 + 0.48 * fingers


def microstructure():
    """Repeatable 24 mm patch of fine pores and crossing creases."""
    rng = np.random.default_rng(58)
    size = 2048
    relief = 3.7 * np.minimum(grain(rng, 7.2, size) + 1.0, 0)
    relief -= 0.89 * abs(grain(rng, (4.0, 36.0), size)) + 0.80 * abs(grain(rng, (28.0, 4.4), size))
    relief += 0.15 * grain(rng, 1.3, size) + 0.30 * grain(rng, 2.6, size)
    gy, gx = np.gradient(relief)
    return np.stack([0.5 - gx * 0.22, 0.5 - gy * 0.22, 0.54 + relief * 0.041, np.ones_like(gx)], -1)


def diffusion():
    """Preintegrate diffuse irradiance over a circular skin section for each curvature and light angle."""
    angle = np.arccos(np.linspace(-1, 1, 256))
    curvature = np.linspace(0, 160, 64)[:, None]
    result = np.zeros((64, 256, 3))
    for k, width in enumerate([0.0032, 0.00155, 0.00085]):
        for sigma, amount in [(width, 0.63), (width * 0.3, 0.37)]:
            offsets = np.linspace(-3, 3, 71)
            weights = np.exp(-0.5 * offsets**2)
            for t, w in zip(offsets, weights / weights.sum()):
                result[:, :, k] += amount * w * np.maximum(0, np.cos(angle + t * sigma * curvature))
    return np.dstack([result, np.ones((64, 256))])


def main(folder):
    OUT.mkdir(parents=True, exist_ok=True)
    for name, values in (("Pores", microstructure()), ("Diffusion", diffusion())):
        pixels = np.rint(255 * np.clip(values, 0, 1)).astype(np.uint8)
        compress(Image.fromarray(pixels), OUT / f"Paddler_{name}.surface.ktx", False)
    write("Hands", *paint(folder), preview=folder / "hands.jpg")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
