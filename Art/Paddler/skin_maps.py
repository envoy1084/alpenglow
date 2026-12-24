"""Paint skin for the head and hands: blood, melanin, stubble, pores, creases, nails and oil.

python Art/Paddler/skin_maps.py FOLDER    writes Assets/Skins/Paddler_Skin.*.ktx

The atlas holds four squares: left and right hands above, the two sides of the head below. Everything is made here from noise and
from places on the body. No photograph is used.
"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter, zoom

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Models"))
from assemble import SKIN_ATLAS, normals_of
from body import tiles
from head import brow_offset, scalp
from shapes import noise
from skins import OUT, compress

SIDE = 4096
# What a unit of blood or pigment takes out of red, green and blue.
BLOOD = np.array([0.10, 0.74, 0.62])
PIGMENT = np.array([0.38, 0.72, 1.02])
BASE = np.array([0.392, 0.208, 0.151])


def spread_out(seated, side):
    """Where each texel lies on the seated and on the standing body, and which way it faces."""
    quads, uv, tile = seated["quads"], seated["uv"], tiles(seated["uv"])
    normals = normals_of(seated["standing"], np.vstack([quads[:, [0, 1, 2]], quads[:, [0, 2, 3]]]))
    fields = np.concatenate([seated["place"], seated["standing"], normals], 1).astype(np.float32)
    out = np.zeros((side, side, 9), np.float32)
    known = np.zeros((side, side), bool)
    n = 20
    s, t = np.meshgrid((np.arange(n) + 0.5) / n, (np.arange(n) + 0.5) / n)
    w = np.stack([(1 - s) * (1 - t), s * (1 - t), s * t, (1 - s) * t], -1).reshape(-1, 4)
    for key, cell in SKIN_ATLAS.items():
        mine = np.nonzero((tile == key).all(1))[0]
        for part in np.array_split(mine, max(1, len(mine) // 2500)):
            spot = ((uv[part] - key) * 0.98 + 0.01 + cell) / 2
            at = np.einsum("kc,qcd->qkd", w, spot) * side
            x = np.clip(at[..., 0].astype(int), 0, side - 1)
            y = np.clip((side - at[..., 1]).astype(int), 0, side - 1)
            out[y, x] = np.einsum("kc,qcd->qkd", w, fields[quads[part]])
            known[y, x] = True
    near = distance_transform_edt(~known, return_distances=False, return_indices=True)
    return out[near[0], near[1]]


def blob(p, centre, size):
    return np.exp(-(((p - centre) / size) ** 2).sum(-1))


def step(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def grain(rng, blur, side=SIDE):
    n = gaussian_filter(rng.standard_normal((side, side)).astype(np.float32), blur, mode="wrap")
    return n / n.std()


def paint(folder):
    seated = np.load(folder / "seated.npz")
    rng = np.random.default_rng(11)
    low = SIDE // 2
    spots = spread_out(seated, low)
    p, q, n = spots[..., :3], spots[..., 3:6], spots[..., 6:]
    x = np.abs(p[..., 0])
    y, z = p[..., 1], p[..., 2]
    flat = q.reshape(-1, 3)

    def cloud(size, seed):
        return noise(flat, size, seed).reshape(low, low)

    head = np.zeros((low, low), bool)
    # Rows run down, and the head's squares are at the bottom of UV space.
    head[low // 2 :] = True
    m = np.stack([x, y, z], -1)
    face = head * step(0.02, -0.02, z)

    blood = 0.23 + 0.095 * cloud(0.022, 1) + 0.101 * cloud(0.007, 2) + 0.03 * cloud(0.0025, 3)
    pigment = 0.19 + 0.04 * cloud(0.030, 4) + 0.015 * cloud(0.006, 5)
    # Sun and wind on the nose, cheeks, ears and chin.
    blood += head * (
        0.23 * blob(m, [0.0, 0.747, -0.066], [0.016, 0.014, 0.02])
        + 0.46 * blob(m, [0.045, 0.756, -0.028], [0.020, 0.018, 0.03])
        + 0.12 * blob(m, [0.0, 0.672, -0.045], [0.02, 0.012, 0.02])
        + 0.36 * step(0.080, 0.090, x) * step(0.72, 0.74, y)
        + 0.10 * blob(m, [0.018, 0.735, -0.05], [0.006, 0.010, 0.02])
    )
    pigment += head * 0.10 * blob(m, [0.0, 0.83, -0.04], [0.05, 0.03, 0.03])
    pigment -= head * 0.06 * step(0.70, 0.66, y)
    # Thin skin round the eyes.
    ring = blob(m, [0.034, 0.777, -0.03], [0.018, 0.008, 0.03])
    blood += head * 0.29 * ring
    pigment += head * 0.22 * ring
    lid = blob(m, [0.034, 0.794, -0.03], [0.017, 0.006, 0.03])
    blood += head * 0.31 * lid
    pigment += head * 0.29 * lid
    inner = blob(m, [0.0185, 0.7835, -0.033], [0.004, 0.004, 0.015])
    blood += head * 0.5 * inner

    # The lip margins follow the resculpted mouth.
    upper = np.interp(x, [0, 0.005, 0.012, 0.022, 0.0275], [0.7134, 0.7151, 0.7148, 0.7112, 0.7092])
    lower = np.interp(x, [0, 0.010, 0.020, 0.0275], [0.6950, 0.6960, 0.7011, 0.7090])
    lips = (
        head
        * step(-0.036, -0.044, z)
        * step(0.0275, 0.0245, x)
        * step(0.0012, -0.0012, y - upper)
        * step(-0.0014, 0.0014, y - lower)
    )
    blood += lips * (0.49 + 0.19 * cloud(0.004, 8))
    pigment += lips * (0.235 + 0.22 * step(0.705, 0.711, y))
    crack = (
        head
        * step(-0.03, -0.044, z)
        * np.exp(-(((y - 0.7052 - 0.0040 * step(0.006, 0.026, x)) / 0.0011) ** 2))
        * step(0.030, 0.026, x)
    )
    blood += crack * 1.2
    pigment += crack * 1.40

    # Beard area, two days old.
    beard = head * step(0.695 + 0.030, 0.700, y - 0.30 * np.clip(x - 0.035, 0, 1) * 1.6) * step(0.075, 0.040, z)
    moustache = head * blob(m, [0.012, 0.7225, -0.055], [0.020, 0.0065, 0.03]) * 1.2
    jaw = step(0.62, 0.655, y)
    beard = (
        np.clip(np.maximum(beard * jaw, moustache), 0, 1)
        * (1 - lips)
        * (1 - 0.6 * blob(m, [0.0, 0.690, -0.05], [0.014, 0.003, 0.02]))
    )
    hair = head * scalp(p.reshape(-1, 3)).reshape(low, low)

    # Lines a face earns outdoors: brow, corners of the eyes, under them, and beside the mouth.
    waver = 0.0016 * cloud(0.02, 31)
    lines = np.zeros((low, low))
    for height, width, depth in ((0.829, 0.040, 0.8), (0.8375, 0.044, 1.0), (0.846, 0.040, 0.8)):
        lines += (
            head
            * depth
            * np.exp(-(((y + waver - height) / 0.0006) ** 2))
            * step(width, width * 0.4, x)
            * step(0, -0.02, z)
        )
    for tilt in (-0.55, -0.18, 0.16, 0.5):
        along, up = x - 0.0475, y - 0.785 + 0.5 * waver
        lines += (
            head
            * 0.5
            * np.exp(-(((up - tilt * along) / 0.00045) ** 2))
            * step(0, 0.004, along)
            * step(0.020, 0.008, along)
            * step(0.03, 0, z)
        )
    for drop in (0.0125, 0.0165):
        sag = 0.7835 - drop + 0.35 * np.abs(x - 0.034) ** 1.5 * 6
        lines += (
            head
            * 0.35
            * np.exp(-(((y + 0.4 * waver - sag) / 0.0006) ** 2))
            * step(0.018, 0.008, np.abs(x - 0.034))
            * step(0.01, -0.01, z)
        )
    side = np.interp(y, [0.695, 0.715, 0.735, 0.748], [0.0350, 0.0315, 0.0245, 0.0180])
    lines += (
        head
        * 0.35
        * np.exp(-(((x + waver - side) / 0.0014) ** 2))
        * step(0.692, 0.712, y)
        * step(0.750, 0.738, y)
        * step(-0.01, -0.03, z)
    )
    lines = np.clip(lines, 0, 1.2)
    blood += lines * 0.16
    pigment += lines * 0.12

    # Hands: redder at knuckles and tips, pale veins.
    hands = ~head
    nail = np.zeros((low, low))
    rim = np.zeros((low, low))
    folds = np.zeros((low, low))
    for middle, ahead, out, second, last in seated["nails"]:
        d = q - middle
        a, o = d @ ahead, d @ out
        b = np.linalg.norm(d - a[..., None] * ahead - o[..., None] * out, axis=-1)
        facing = step(0.15, 0.45, n @ out)
        shape = ((np.abs(a) / 0.0062) ** 4 + (b / 0.0056) ** 4) ** 0.25
        mine = hands * facing * (np.linalg.norm(d, axis=-1) < 0.016)
        nail = np.maximum(nail, mine * step(1.06, 0.94, shape))
        rim = np.maximum(rim, mine * np.exp(-(((shape - 1.04) / 0.07) ** 2)))
        for joint, size in ((second, 0.010), (last, 0.007)):
            e = q - joint
            folds = np.maximum(
                folds,
                hands
                * np.exp(-(((e @ ahead) / (size * 0.6)) ** 2))
                * (np.linalg.norm(e, axis=-1) < size * 2.2)
                * step(0.0, 0.5, n @ out),
            )
        blood += hands * 0.16 * np.exp(-((np.linalg.norm(q - middle, axis=-1) / 0.012) ** 2))
    blood += folds * 0.20 + rim * 0.18 + hands * 0.05
    pigment += folds * 0.10 + hands * 0.05
    veins = hands * np.exp(-(((cloud(0.017, 21) + 0.35 * cloud(0.008, 22)) / 0.07) ** 2))
    blood = blood * (1 - 0.45 * nail) + nail * 0.10
    pigment = pigment * (1 - 0.45 * nail)

    color = BASE * np.exp(-(np.clip(blood, 0, 3)[..., None] * BLOOD + np.clip(pigment, 0, 3)[..., None] * PIGMENT))
    color *= 1 - veins[..., None] * np.array([0.11, 0.055, 0.02])
    color *= 1 - beard[..., None] * np.array([0.42, 0.37, 0.33])
    color = color * (1 - 0.95 * hair[..., None]) + 0.95 * hair[..., None] * np.array([0.052, 0.033, 0.021])

    # Clipped hair has dark roots even where the individual tips are smaller than one pixel.
    large_hair = zoom(hair, 2, order=1)
    brow_hair = (
        head
        * step(1.55, 0.22, np.abs(brow_offset(p)))
        * step(0.060, 0.054, x)
        * step(0.010, 0.014, x)
        * step(0, -0.02, z)
    )
    color *= 1 - brow_hair[..., None] * np.array([0.78, 0.79, 0.80])

    def large(a):
        return zoom(a, 2, order=1)

    color = np.stack([large(color[..., k]) for k in range(3)], -1)
    beard, lips, nail, folds, face, big_head = (
        large(a.astype(np.float32)) for a in (beard, lips, nail, folds, face, head)
    )
    nose = large(blob(m, [0.0, 0.752, -0.06], [0.030, 0.024, 0.03]) * head)
    brow = large(blob(m, [0.0, 0.825, -0.04], [0.05, 0.022, 0.03]) * head)

    # Freckles and a few moles.
    speck = grain(rng, 3.2)
    freckle = (
        step(1.84, 2.53, speck)
        * (0.25 + large(blob(m, [0.03, 0.758, -0.04], [0.04, 0.025, 0.05]) * head))
        * (1 - lips)
        * (1 - nail)
    )
    color *= 1 - freckle[..., None] * np.array([0.26, 0.39, 0.48])
    hair_tone = np.clip(0.68 + 0.21 * grain(rng, (3.1, 1.1)) + 0.13 * grain(rng, 7.5), 0.22, 1.34)
    color *= (1 + large_hair * (hair_tone - 1))[..., None]
    stubble = step(1.0, 1.6, grain(rng, 1.0)) * beard
    color *= 1 - stubble[..., None] * np.array([0.52, 0.48, 0.42])

    # Relief in units of slope: pores, then the fine net of lines between them.
    pore = np.minimum(grain(rng, 1.7) + 0.6, 0) * 1.3
    net = -np.abs(grain(rng, (1.1, 4.0))) * 0.5 - np.abs(grain(rng, (4.0, 1.1))) * 0.5
    bump = grain(rng, 7) * 0.9
    height = (
        pore * (0.42 + 0.46 * nose + 0.21 * face) + net * (0.45 + 0.5 * (1 - big_head)) + bump * 0.8 - large(lines) * 7
    )
    creased = -np.abs(grain(rng, (1.3, 16))) - np.abs(grain(rng, (16, 1.3)))
    height += folds * creased * 1.3
    # Lips crease from top to bottom.
    height = height * (1 - 0.8 * lips) + lips * -np.abs(grain(rng, (12, 1.8))) * 0.74
    height = height * (1 - 0.93 * nail)
    height += stubble * 0.7
    color *= (1 + 0.07 * np.clip(height / 1.5, -1.5, 1))[..., None]
    gy, gx = np.gradient(gaussian_filter(height, 0.5))
    gain = 0.36
    slope = np.stack([-gx, gy], -1) * gain
    slope /= np.sqrt(1 + (slope**2).sum(-1, keepdims=True))

    rough = 0.60 - 0.07 * nose - 0.07 * brow - 0.05 * lips + 0.05 * beard - 0.24 * nail + 0.035 * grain(rng, 24)
    open_ = np.clip(1 + 0.10 * np.minimum(height, 0), 0.6, 1)
    surface = np.stack([slope[..., 0] * 0.5 + 0.5, slope[..., 1] * 0.5 + 0.5, np.clip(rough, 0.2, 0.9), open_], -1)
    # Approximate transmission lengths on thin tissue. Normal incidence thickness comes from the ray bake.
    ear = head * step(0.066, 0.081, x) * step(0.724, 0.752, y)
    fingers = hands * step(0.912, 0.840, q[..., 1])
    transmission = large(0.07 + 0.75 * ear + 0.48 * fingers + 0.21 * inner + 0.17 * lid)
    # The mouth lining samples a constant texel in the unused border of the atlas.
    color[:18, :18] = [0.033, 0.006, 0.004]
    surface[:18, :18] = [0.5, 0.5, 0.69, 0.13]
    transmission[:18, :18] = 0
    return color, surface, transmission


def microstructure():
    """Repeatable 24 mm patch of fine pores and crossing creases."""
    rng = np.random.default_rng(58)
    size = 2048
    relief = 3.7 * np.minimum(grain(rng, 7.2, size) + 1.0, 0)
    relief -= 0.89 * abs(grain(rng, (4.0, 36.0), size)) + 0.80 * abs(grain(rng, (28.0, 4.4), size))
    relief += 0.15 * grain(rng, 1.3, size) + 0.30 * grain(rng, 2.6, size)
    gy, gx = np.gradient(relief)
    tile = np.stack([0.5 - gx * 0.22, 0.5 - gy * 0.22, 0.54 + relief * 0.041, np.ones_like(gx)], -1)
    return tile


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
    color, surface, transmission = paint(folder)
    c = np.clip(color, 0, 1)
    srgb = np.where(c < 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)
    image = Image.fromarray(np.round(srgb * 255).astype(np.uint8), "RGB")
    image.resize((1024, 1024)).save(folder / "skin.jpg")
    image.putalpha(Image.fromarray(np.rint(transmission * 255).astype(np.uint8)))
    compress(image, OUT / "Paddler_Skin.color.ktx", True, True)
    compress(Image.fromarray(np.round(surface * 255).astype(np.uint8), "RGBA"), OUT / "Paddler_Skin.surface.ktx", False)
    print("SKIN mean", (srgb.mean((0, 1)) * 255).round())


if __name__ == "__main__":
    main(Path(sys.argv[1]))
