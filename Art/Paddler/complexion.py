"""The colour of the skin, taken from MakeHuman's public-domain skin of a middle-aged man.

The two heads differ, so a smooth warp through a few landmarks brings one onto the other and each point takes the nearest colour.
"""

import os
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.interpolate import RBFInterpolator
from scipy.ndimage import gaussian_filter, map_coordinates
from scipy.spatial import cKDTree
from visage import read_faces, read_places

HUMAN = Path(os.environ.get("MAKEHUMAN", "research/scratchpad/human/mh"))
SKIN = HUMAN / "b/skins/middleage_caucasian_male/middleage_lightskinned_male_diffuse.png"
# The same landmarks on both heads: which mark of the visage lies where on MakeHuman's base mesh, in its decimetres.
LANDMARKS = {
    8: (0.0, 6.287, 1.487),
    57: (0.0, 6.487, 1.523),
    48: (-0.259, 6.613, 1.424),
    54: (0.259, 6.613, 1.424),
    51: (0.0, 6.698, 1.596),
    31: (-0.150, 6.850, 1.480),
    35: (0.150, 6.850, 1.480),
    30: (0.0, 6.967, 1.668),
    27: (0.0, 7.300, 1.507),
    39: (-0.176, 7.278, 1.389),
    42: (0.176, 7.278, 1.389),
    36: (-0.472, 7.294, 1.330),
    45: (0.472, 7.294, 1.330),
}
EAR = (0.720, 7.105, 0.550)
# What the skin reflects on average, in linear light.
MEAN = np.array([0.365, 0.212, 0.146])


def base_head():
    """Points thick on the head of the base mesh, and where each lies in the texture."""
    faces, corners, uv = read_faces(HUMAN / "base.obj")
    place = read_places(HUMAN / "base.obj")
    quads = np.array([(f + f[-1:])[:4] for f in faces])
    corners = np.array([(c + c[-1:])[:4] for c in corners])
    head = (place[quads][:, :, 1].min(1) > 5.4) & (quads.max(1) < 13380)
    quads, corners = quads[head], corners[head]
    s = (np.arange(12) + 0.5) / 12
    a, b = np.meshgrid(s, s)
    w = np.stack([(1 - a) * (1 - b), a * (1 - b), a * b, (1 - a) * b], -1).reshape(-1, 4)
    return (np.einsum("kc,qcd->qkd", w, v[c]).reshape(-1, v.shape[1]) for v, c in ((place, quads), (uv, corners)))


def complexion(points, marks, ear):
    """The colour at each of `points`, an image of places on the visage, in linear light."""
    place, spot = base_head()
    # MakeHuman faces +Z.
    here = [marks[k] * [-1, 1, -1] for k in LANDMARKS] + [np.array([s * 0.078, *ear]) * [1, 1, -1] for s in (-1, 1)]
    there = list(LANDMARKS.values()) + [np.array(EAR) * [s, 1, 1] for s in (-1, 1)]
    swap = np.array(there)
    # Marks name the paddler's right side first, which is at MakeHuman's -X after the turn.
    order = np.sign(np.array(here)[:, 0]) * np.sign(swap[:, 0]) < 0
    swap[order, 0] *= -1
    warp = RBFInterpolator(np.array(here), swap, kernel="linear", degree=1)
    flat = points.reshape(-1, 3) * [-1, 1, -1]
    ids = cKDTree(place).query(warp(flat), k=3)
    w = 1 / (ids[0] + 0.002)
    uv = (spot[ids[1]] * w[..., None]).sum(1) / w.sum(1)[:, None]
    # Neighbours over a seam of the texture must not be averaged.
    torn = np.ptp(spot[ids[1]], axis=1).max(1) > 0.02
    uv[torn] = spot[ids[1][torn, 0]]
    image = np.asarray(Image.open(SKIN).convert("RGB"), float) / 255
    image = np.where(image < 0.04045, image / 12.92, ((image + 0.055) / 1.055) ** 2.4)
    side = image.shape[0]
    at = [(1 - uv[:, 1]) * side - 0.5, uv[:, 0] * side - 0.5]
    color = np.stack([map_coordinates(image[..., k], at, order=1, mode="nearest") for k in range(3)], -1)
    color = color.reshape(points.shape)
    return np.stack([gaussian_filter(color[..., k], 1.0) for k in range(3)], -1)
