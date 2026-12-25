"""Paint the hands and arms, and make the pores and the diffusion table that all skin shares.

python Art/Paddler/hand_maps.py FOLDER    writes Assets/Skins/Paddler_Hands.*.ktx, Arms, Pores and Diffusion

Made from noise and from places on the body. The left hand has the left half of the texture, the right hand the right half.
"""

import sys
from pathlib import Path

import arm_hair
import arms
import numpy as np
import skeleton as sk
import tailor
from complexion import MEAN
from PIL import Image
from pigment import OUT, chart, compress, enlarged, grain, slopes, tint, write
from portrait import smooth_normals
from scipy.ndimage import gaussian_filter
from shapes import noise
from skeleton import step

SIDE = 4096
# Lines across the back of a finger: how many each joint has, how far apart, and how far they reach from it.
WRINKLES = ((5, 0.0021, 0.0100), (3, 0.0015, 0.0066))


def paint(figure, column, nails, heads):
    """Colour, slopes, roughness, hollows and transmission of the hands or the arms."""
    rng = np.random.default_rng(11 + column)
    low = SIDE // 2
    quads, uv = arms.layout(figure.quads, figure.uv, figure.tile, column)
    fields = np.c_[figure.rest, smooth_normals(figure.rest, figure.quads), figure.along]
    fields = chart(fields, quads, uv, low)
    q, n, along = fields[..., :3], fields[..., 3:6], fields[..., 6]

    def cloud(size, seed, points=None):
        return noise((q if points is None else points).reshape(-1, 3), size, seed).reshape(low, low)

    # Hands are blotchy, arms far less.
    calm = 1 - 0.62 * step(0.60, 0.50, along)
    blood = 0.02 + (0.07 * cloud(0.022, 1) + 0.09 * cloud(0.007, 2) + 0.05 * cloud(0.0025, 3)) * calm
    pigment = 0.13 + 0.03 * cloud(0.030, 4) + 0.04 * cloud(0.006, 5)
    # Summers on the water: the outside of the forearm is tanned, the inside and the skin under the sleeve are not.
    outside = step(-0.7, 0.6, np.sign(q[..., 0]) * n[..., 0] + 0.4 * n[..., 2])
    pigment += 0.16 * outside * step(0.19, 0.34, along) - 0.07 * step(0.24, 0.17, along)
    # The elbow is rough and red.
    elbow = np.exp(-(((along - sk.UPPER_LENGTH) / 0.026) ** 2)) * step(0.1, 0.8, n[..., 2])
    blood += 0.22 * elbow * (1 + 0.5 * cloud(0.004, 8))
    nail, rim, folds, wrinkles = (np.zeros((low, low)) for _ in range(4))
    wander, broken = 0.0011 * cloud(0.0045, 31) + 0.0005 * cloud(0.0016, 32), cloud(0.0030, 33)
    for middle, ahead, out, second, last in nails:
        d = q - middle
        a, o = d @ ahead, d @ out
        b = np.linalg.norm(d - a[..., None] * ahead - o[..., None] * out, axis=-1)
        facing = step(0.15, 0.45, n @ out)
        shape = ((np.abs(a) / 0.0062) ** 4 + (b / 0.0056) ** 4) ** 0.25
        mine = facing * (np.linalg.norm(d, axis=-1) < 0.016)
        nail = np.maximum(nail, mine * step(1.06, 0.94, shape))
        rim = np.maximum(rim, mine * np.exp(-(((shape - 1.04) / 0.07) ** 2)))
        for (joint, size), (count, apart, reach) in zip(((second, 0.010), (last, 0.007)), WRINKLES):
            e = q - joint
            near = np.exp(-(((e @ ahead) / (size * 0.6)) ** 2)) * (np.linalg.norm(e, axis=-1) < size * 2.2)
            folds = np.maximum(folds, near * step(0.0, 0.5, n @ out))
            # Loose skin over a joint lies in lines that bow round it. The middle ones are the deepest.
            across = np.linalg.norm(e - (e @ ahead)[..., None] * ahead, axis=-1)
            for k in range(count):
                lie = k - (count - 1) / 2
                middle_line = lie * apart * (1 + 14 * across * abs(lie) / count) + wander
                line = np.exp(-(((e @ ahead - middle_line) / 0.00030) ** 2)) * step(-0.35, 0.30, n @ out)
                line *= step(reach * 1.25, reach * 0.7, across) * (1 - 0.22 * abs(lie)) * step(-1.2, 0.1, broken)
                wrinkles = np.maximum(wrinkles, line)
        blood += 0.18 * np.exp(-((np.linalg.norm(q - middle, axis=-1) / 0.012) ** 2))
    for joint, ahead, out in heads:
        # Taut over the bone, so the blood is pressed out there and shows round it.
        e = q - joint
        a = e @ ahead
        b = np.linalg.norm(e - a[..., None] * ahead - (e @ out)[..., None] * out, axis=-1)
        away = np.hypot(a / 0.0080, b / 0.0062)
        back = step(0.1, 0.6, n @ out)
        round_it = back * np.exp(-(((away - 1.7) / 0.75) ** 2))
        blood += 0.17 * round_it * (1 + 0.35 * cloud(0.004, 34)) - 0.30 * back * np.exp(-(away**2))
        folds = np.maximum(folds, 0.55 * back * step(2.4, 1.0, away))
    # Redder at knuckles and tips, with pale veins.
    blood += folds * 0.42 + rim * 0.18
    pigment += folds * 0.16
    # Veins branch over the back of the hand and run long down the forearm.
    branching = cloud(0.017, 21) + 0.35 * cloud(0.008, 22)
    long = q * [1, 0.34, 1]
    running = cloud(0.023, 23, long) + 0.25 * cloud(0.010, 24, long)
    share = step(0.60, 0.54, along)
    veins = np.exp(-(((branching + (running - branching) * share) / 0.07) ** 2)) * (1 - nail)
    veins *= 1 - share * (1 - 0.8 * step(0.20, 0.36, along))
    # None shows on the fingers.
    veins *= 1 - 0.92 * step(0.850, 0.825, q[..., 1])
    color = MEAN * 1.02 * tint(blood * (1 - 0.6 * nail), pigment * (1 - 0.6 * nail))
    color *= 1 - veins[..., None] * np.array([0.120, 0.045, 0.005])

    color = np.stack([enlarged(color[..., k]) for k in range(3)], -1)
    # The chart is stretched along the arm, so its freckles are laid out in space.
    spots = step(1.9, 2.7, cloud(0.0017, 41)) * share * outside
    fields = (nail, folds, wrinkles, step(0.912, 0.840, q[..., 1]), veins * share, share, spots)
    nail, folds, wrinkles, fingers, raised, share, spots = map(enlarged, fields)
    color *= 1 - wrinkles[..., None] * np.array([0.20, 0.34, 0.36])
    hairs = arm_hair.painted(figure, q, n, along, rng)
    color *= 1 - hairs[..., None] * np.array([0.52, 0.58, 0.64])
    freckle = np.maximum(step(2.0, 2.6, grain(rng, 4.0, SIDE)) * (1 - nail) * (1 - share), spots)
    color *= 1 - freckle[..., None] * np.array([0.16, 0.24, 0.30])
    pore = np.minimum(grain(rng, 1.7, SIDE) + 0.6, 0) * 0.55
    net = -np.abs(grain(rng, (1.1, 4.0), SIDE)) * 0.48 - np.abs(grain(rng, (4.0, 1.1), SIDE)) * 0.48
    height = pore + net + grain(rng, 7, SIDE) * 0.72
    creased = -np.abs(grain(rng, (1.3, 16), SIDE)) - np.abs(grain(rng, (16, 1.3), SIDE))
    height += 7 * gaussian_filter(raised, 14)
    height = (height + folds * creased * 2.4 - 8 * wrinkles) * (1 - 0.93 * nail)
    color *= (1 + 0.06 * np.clip(height / 1.5, -1.5, 1))[..., None]
    rough = 0.62 - 0.24 * nail + 0.035 * grain(rng, 24, SIDE)
    return color, slopes(height, 0.46), rough, np.clip(1 + 0.12 * np.minimum(height, 0), 0.6, 1), 0.07 + 0.48 * fingers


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
    figure = tailor.load(folder)
    seated = np.load(folder / "seated.npz")
    write("Hands", *paint(figure, arms.HAND, seated["nails"], seated["heads"]), preview=folder / "hands.jpg")
    write("Arms", *paint(figure, arms.ARM, [], []), preview=folder / "arms.jpg")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
