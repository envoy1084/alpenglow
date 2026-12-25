"""Paint the head: a warped skin colour, then blood, sun, stubble, brows, lines, pores and oil.

python Art/Paddler/face_maps.py FOLDER    writes Assets/Skins/Paddler_Face.*.ktx and Paddler_Scalp.*.ktx
"""

import sys
from pathlib import Path

import numpy as np
import visage as vs
from complexion import MEAN, complexion
from drawn_hair import drawn
from pigment import blob, chart, enlarged, grain, slopes, tint, write
from portrait import beard_share, brow_offset, ear_middle, scalp, smooth_normals
from scipy.ndimage import gaussian_filter
from shapes import distance, noise, resample
from skeleton import step


def outline(p, points, reach):
    """Signed metres inside an outline seen from the front, and -`reach` far from it."""
    line = resample(np.vstack([points, points[:1]])[:, :2], 0.0015)[:-1]
    out = np.full(p.shape[:2], -reach)
    low, high = line.min(0) - reach, line.max(0) + reach
    near = ((p[..., :2] > low) & (p[..., :2] < high)).all(-1) & (p[..., 2] < 0.0)
    spots = p[near][:, :2]
    out[near] = np.concatenate([distance(part, line)[0] for part in np.array_split(spots, len(spots) // 60000 + 1)])
    return out


def crease(away, width):
    return np.exp(-((away / width) ** 2))


class Canvas:
    """Fields over the texture that everything below is painted from."""

    def __init__(self, visage, span, shift, side):
        place, _, quads, uv = visage.part(span)
        fields = chart(np.c_[place, smooth_normals(place, quads)], quads, uv - [shift, 0], side)
        self.p, self.n = fields[..., :3].astype(float), fields[..., 3:]
        self.marks, self.ear = visage.marks, ear_middle(visage)
        self.x, self.y, self.z = np.abs(self.p[..., 0]), self.p[..., 1], self.p[..., 2]
        self.m = np.stack([self.x, self.y, self.z], -1)

    def cloud(self, size, seed):
        return noise(self.p.reshape(-1, 3), size, seed).reshape(self.x.shape)


def wear(c):
    """Lines that weather and squinting leave."""
    x, y, z, marks = c.x, c.y, c.z, c.marks
    waver = 0.0018 * c.cloud(0.02, 31) + 0.0006 * c.cloud(0.006, 32)
    front = step(0.0, -0.02, z)
    brow = marks[17:27, 1].max()
    lines = np.zeros_like(x)
    for rise, width, depth in ((0.013, 0.034, 0.5), (0.0205, 0.042, 0.8), (0.029, 0.038, 0.6)):
        bow = 0.10 * np.maximum(x - 0.018, 0) - 0.0015 * step(0.012, 0, x)
        lines += depth * crease(y + waver - brow - rise + bow, 0.00075) * step(width, width * 0.4, x) * front
    # Two short ones between the brows.
    frown = marks[21:23, 1].mean()
    slant = 0.0062 + 0.22 * (y - frown) + 1.3 * waver
    lines += 0.34 * crease(x - slant, 0.0009) * crease(y - frown - 0.001, 0.0055) * step(-0.004, 0.004, c.p[..., 0]) * front
    lines += 0.20 * crease(x - slant - 0.0008, 0.0009) * crease(y - frown, 0.0045) * step(0.004, -0.004, c.p[..., 0]) * front
    corner = np.abs(marks[[36, 45]]).mean(0)
    for tilt in (-0.50, -0.16, 0.16, 0.48):
        along, up = x - corner[0] - 0.004, y - corner[1] + 0.5 * waver
        fan = crease(up - tilt * along, 0.0005) * step(0, 0.004, along) * step(0.019, 0.007, along)
        lines += 0.55 * fan * step(0.03, 0, z)
    lid = np.abs(marks[[40, 41, 46, 47]]).mean(0)
    for drop in (0.0055, 0.0100):
        sag = lid[1] - drop + 2.0 * np.abs(x - lid[0]) ** 1.5
        lines += 0.40 * crease(y + 0.4 * waver - sag, 0.0007) * step(0.016, 0.007, np.abs(x - lid[0])) * front
    wing, mouth = np.abs(marks[[31, 35]]).mean(0), np.abs(marks[[48, 54]]).mean(0)
    side = np.interp(y, [mouth[1] - 0.004, mouth[1] + 0.008, wing[1], wing[1] + 0.008],
                     [mouth[0] + 0.008, mouth[0] + 0.006, wing[0] + 0.010, wing[0] + 0.0045])  # fmt: skip
    fold = crease(x + waver - side, 0.0030) * step(mouth[1] - 0.006, mouth[1] + 0.008, y)
    lines += 0.14 * fold * step(wing[1] + 0.010, wing[1] + 0.002, y) * step(-0.01, -0.03, z)
    throat = marks[8, 1]
    for drop in (0.026, 0.040):
        lines += 0.5 * crease(y + 1.4 * waver - throat + drop - 0.12 * np.maximum(z, 0), 0.0008) * step(0.07, 0.0, z)
    return np.clip(lines, 0, 1.2)


def tones(c, color, lips, eyes):
    """Blood under thin skin, and what sun and wind add to it."""
    m, x, y, z, marks = c.m, c.x, c.y, c.z, c.marks
    blood = 0.08 * c.cloud(0.022, 1) + 0.08 * c.cloud(0.007, 2) + 0.07 * c.cloud(0.0025, 3)
    pigment = 0.04 * c.cloud(0.030, 4) + 0.04 * c.cloud(0.008, 5)
    tip, eye = marks[30], np.abs(marks[36:48]).mean(0) * [1, 1, -1]
    blood += 0.17 * blob(m, [0.0, tip[1] - 0.001, tip[2]], [0.014, 0.012, 0.02])
    blood += 0.22 * blob(m, [0.046, eye[1] - 0.028, -0.030], [0.019, 0.016, 0.03])
    blood += 0.14 * blob(m, [0.0, marks[8, 1] + 0.004, marks[8, 2]], [0.016, 0.010, 0.02])
    blood += 0.30 * step(0.077, 0.086, x) * step(c.ear[0] - 0.05, c.ear[0] - 0.03, y)
    blood += 0.10 * blob(m, [0.013, marks[33, 1] + 0.004, -0.055], [0.006, 0.009, 0.02])
    # A cap keeps the sun off the brow. The shaded throat stays pale.
    pigment += 0.16 * blob(m, [0.0, tip[1] + 0.012, -0.05], [0.055, 0.022, 0.04])
    pigment -= 0.10 * step(marks[8, 1] + 0.004, marks[8, 1] - 0.012, y)
    ring = np.exp(-((np.maximum(-eyes, 0) / 0.0060) ** 2)) * step(0.0, -0.01, z)
    blood += 0.03 * ring
    pigment += 0.05 * ring
    rim = np.exp(-((eyes / 0.0011) ** 2)) * step(0.0, -0.01, z)
    blood += 0.20 * rim
    # The roots of the upper lashes darken the edge of the lid.
    pigment += 0.45 * rim * step(eye[1] - 0.001, eye[1] + 0.003, y)
    color = color * tint(blood, pigment)
    lip = np.array([0.300, 0.138, 0.108]) * tint(0.16 * c.cloud(0.003, 8), 0.10 * c.cloud(0.005, 9))
    upper = step(marks[62, 1] - 0.001, marks[62, 1] + 0.002, y)
    lip = lip * (1 - 0.16 * upper[..., None])
    return color * (1 - lips[..., None]) + lip * lips[..., None], ring, rim


# Small moles: where, how large, and how dark.
MOLES = (
    (np.array([0.0365, 0.7425, -0.0465]), 0.0011, 0.75), (np.array([-0.0530, 0.7560, -0.0290]), 0.0009, 0.60),
    (np.array([-0.0215, 0.6965, -0.0520]), 0.0008, 0.65), (np.array([0.0610, 0.7930, -0.0110]), 0.0008, 0.55),
    (np.array([0.0470, 0.6560, -0.0080]), 0.0013, 0.70),
)  # fmt: skip


def stubble(p, marks, share, rng):
    """A few days without a razor: hairs lie down and back along the jaw, and down on the lip and the chin."""

    def flow(root):
        away = np.clip(np.abs(root[:, 0]) / 0.05, 0, 1)
        throat = step(marks[8, 1] - 0.002, marks[8, 1] - 0.014, root[:, 1])
        return np.stack([np.sign(root[:, 0]) * 0.25 * (1 - away), 0.75 * throat - 1, 0.5 * away + 0.5 * throat], 1)

    return drawn(p, share, 46000, flow, lambda root: np.full(len(root), 0.0018), rng, 1.9)


def cropped(p, ear, thick, rng):
    """Short hair under the cards, combed back and down."""

    def flow(root):
        back = np.clip((root[:, 2] - ear[1]) / 0.06, 0, 1)[:, None]
        return np.array([0, -0.85, 0.55]) * (1 - back) + np.array([0, -1.0, 0.02]) * back

    return drawn(p, thick**1.4, 60000, flow, lambda root: np.full(len(root), 0.0055), rng, 1.3)


def paint_face(visage, side=4096, bearded=1.0):
    rng = np.random.default_rng(11)
    c = Canvas(visage, vs.FACE, 0, side // 2)
    p, x, y, z, marks = c.p, c.x, c.y, c.z, c.marks
    raw = complexion(p, marks, c.ear)
    whole = raw * MEAN / np.array([0.62, 0.335, 0.215])
    # The other head's ear has its seams elsewhere. The brows and shaded sockets give way to our own.
    off, along = brow_offset(p, marks)
    front = step(0.0, -0.02, z)
    smudge = np.clip(step(3.4, 1.4, np.abs(off + 0.6)) * step(0.066, 0.056, x) * front, 0, 1)
    cheek = np.stack([gaussian_filter(whole[..., k], 60) for k in range(3)], -1)
    whole += (cheek - whole) * (0.8 * smudge)[..., None]
    # The photograph holds the shade of its own sockets, and patches of colour that the clouds below put back.
    inner = np.abs(marks[36:48]).mean(0) * [1, 1, -1]
    socket = blob(c.m, inner + [0.0, 0.004, 0.0], [0.030, 0.018, 0.04])
    whole += (cheek - whole) * (0.75 * np.clip(1.3 * socket, 0, 1))[..., None]
    light = whole.mean(-1, keepdims=True)
    hue = np.stack([gaussian_filter((whole / light)[..., k], 40) for k in range(3)], -1)
    whole += (light * hue - whole) * 0.7
    shell = step(0.068, 0.078, x) * step(c.ear[0] - 0.05, c.ear[0] - 0.03, y)
    whole += (MEAN * [1.05, 1.0, 1.0] - whole) * shell[..., None]
    lips = np.clip(0.9 * step(-0.0006, 0.0026, outline(p, marks[48:60], 0.01)) * step(-0.030, -0.040, z), 0, 1)
    eyes = np.maximum(outline(p, marks[36:42], 0.02), outline(p, marks[42:48], 0.02))
    color, ring, rim = tones(c, whole, lips, eyes)
    lines = wear(c)
    color *= tint(0.20 * lines, 0.16 * lines)
    beard = bearded * beard_share(p, marks) * (0.85 + 0.25 * c.cloud(0.012, 83))
    hair = scalp(p, c.ear)
    share, thick = np.clip(beard, 0, 1), hair
    brow = step(1.7, 0.2, np.abs(off)) * along * front
    pores = blob(c.m, [0.0, marks[30, 1], marks[30, 2]], [0.020, 0.018, 0.03])
    pores += 0.8 * blob(c.m, [0.026, marks[30, 1] + 0.004, -0.04], [0.016, 0.016, 0.03])
    pores += 0.4 * blob(c.m, [0.0, marks[19, 1] + 0.012, -0.05], [0.04, 0.02, 0.03])
    ears = step(0.074, 0.084, x) * step(c.ear[0] - 0.05, c.ear[0] - 0.03, y)
    shine = blob(c.m, [0.0, marks[28, 1], -0.07], [0.014, 0.03, 0.03])
    shine += 0.8 * blob(c.m, [0.0, marks[19, 1] + 0.016, -0.05], [0.04, 0.018, 0.03])

    color = np.stack([enlarged(color[..., k]) for k in range(3)], -1)
    beard, hair, brow, lips, pores, lines, ring, rim, shine, thin = map(
        enlarged, (beard, hair, brow, lips, pores, lines, ring, rim, shine, 0.02 + 0.8 * ears)
    )
    color *= (1 - 0.45 * hair)[..., None]
    color *= 1 - brow[..., None] * np.array([0.46, 0.50, 0.52])
    speck = step(1.9, 2.6, grain(rng, 5.0, side)) * step(0.05, 0.5, pores + 0.35) * (1 - lips)
    color *= 1 - speck[..., None] * np.array([0.16, 0.25, 0.32])
    for spot, size, dark in MOLES:
        away = enlarged(np.minimum(np.linalg.norm(p - spot, axis=-1) / size, 9))
        color *= 1 - step(1.15, 0.75, away)[..., None] * dark * np.array([0.62, 0.78, 0.86])
    # Cut hairs show one by one, and as a cool shadow under the skin.
    color *= 1 - beard[..., None] * np.array([0.34, 0.27, 0.19])
    dots = stubble(p, marks, share, rng) if bearded else np.zeros_like(beard)
    color *= 1 - dots[..., None] * np.array([0.86, 0.88, 0.90])
    roots = cropped(p, c.ear, thick, rng)
    color *= 1 - roots[..., None] * np.array([0.80, 0.83, 0.86])

    pit = np.minimum(grain(rng, 4.6, side) + 1.0, 0) * 1.6 * (0.25 + 1.3 * pores)
    fine = np.minimum(grain(rng, 2.6, side) + 0.6, 0) * 0.45
    net = -np.abs(grain(rng, (2.2, 9.0), side)) * 0.4 - np.abs(grain(rng, (9.0, 2.2), side)) * 0.4
    swell = grain(rng, 14, side) * 0.9 + grain(rng, 34, side) * 1.2
    height = pit + fine + net * (0.7 + 0.8 * ring) + swell - lines * 13
    plump = -np.abs(grain(rng, (30, 5.0), side)) * 4.2 - np.abs(grain(rng, (12, 2.6), side)) * 1.2 + 0.3 * swell
    height = height * (1 - lips) + lips * plump
    height += dots * 0.8
    color *= (1 + 0.045 * np.clip(height / 1.6, -2, 1))[..., None]
    rough = 0.53 - 0.10 * shine - 0.05 * pores - 0.13 * lips + 0.05 * beard - 0.22 * rim + 0.04 * grain(rng, 40, side)
    hollow = np.clip(1 + 0.09 * np.minimum(height, 0), 0.55, 1)
    return color, slopes(height, 0.36), rough, hollow, thin


def paint_scalp(visage, side=1024):
    """The nape and the back of the ears. The mouth and the sockets are lined with the same sheet."""
    rng = np.random.default_rng(12)
    c = Canvas(visage, vs.BACK, 1, side)
    color = complexion(c.p, c.marks, c.ear) * MEAN / np.array([0.62, 0.335, 0.215])
    hair = scalp(c.p, c.ear)
    ears = step(0.074, 0.084, c.x) * step(c.ear[0] - 0.05, c.ear[0] - 0.03, c.y)
    color = color * tint(0.08 * c.cloud(0.012, 1) + 0.25 * ears, 0.05 * c.cloud(0.03, 4))
    color *= 1 - hair[..., None] * np.array([0.84, 0.80, 0.77])
    inside = (np.linalg.norm(c.p - [0, 0.75, 0.02], axis=-1) < 0.075) & (c.z < 0.035) & (c.x < 0.055)
    color[inside] = [0.16, 0.035, 0.03]
    height = np.minimum(grain(rng, 1.4, side) + 0.6, 0) + grain(rng, 6, side) * 0.6
    rough = np.where(inside, 0.35, 0.55) + 0.03 * grain(rng, 20, side)
    return color, slopes(height, 0.30), rough, np.where(inside, 0.4, 1.0), 0.05 + 0.8 * ears


def main(folder):
    visage = vs.Visage(np.load(folder / "seated.npz")["eyes"])
    write("Face", *paint_face(visage), preview=folder / "face.jpg")
    # Lena, who is never close: a smaller picture, and no beard.
    write("LenaFace", *paint_face(visage, side=1024, bearded=0.0), preview=folder / "lena.jpg")
    write("Scalp", *paint_scalp(visage), preview=folder / "scalp.jpg")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
