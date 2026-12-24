"""Mark the ground that stands under leaves, once everything is planted, in the red of Cover.png and FallsCover.png, and the
forest floor between the trunks in their blue.

Run Art/Lake/falls.py and plant.py first. Without this the ground, the stones and the moss under shrubs on the bank would
be lit by the whole sky.
"""

import numpy as np
from PIL import Image
from scipy import ndimage

import grow
from plant import KIND, OUT, RECORD, WIDE, bake

# Shrubs spread wide for their height.
SHRUBS = {"Hazel": 0.42, "Overhang": 0.62, "Thicket": 0.55}


def spread(name):
    return next(v for k, v in {**WIDE, **SHRUBS}.items() if name.startswith(k))


def under_leaves(plants, size, spacing, centre):
    shade = np.zeros((size, size), np.float32)
    wide = np.array([spread(name) for name in grow.KINDS])[plants["kind"]] * plants["height"] / spacing
    cells = ((plants["place"][:, [2, 0]] - np.array(centre)[::-1]) / spacing + size / 2).astype(int)
    inside = ((cells >= 0) & (cells < size)).all(1) & (plants["height"] > 0.8)
    for reach in range(1, 8):
        here = inside & (np.clip(np.round(wide), 1, 7) == reach)
        seeds = np.zeros((size, size), bool)
        seeds[tuple(cells[here].T)] = True
        y, x = np.mgrid[-reach:reach + 1, -reach:reach + 1]
        disc = x * x + y * y <= reach * reach + 0.5
        shade = np.maximum(shade, ndimage.binary_dilation(seeds, disc))
    return ndimage.gaussian_filter(shade, 0.6)


def main():
    plants = np.fromfile(OUT / "Plants.bin", RECORD)
    plants = plants[plants["kind"] < len(KIND)]
    for name, spacing, centre in [("Cover.png", 2.0, (0.0, 0.0)), ("FallsCover.png", 1.0, (3650.0, -2050.0))]:
        file = bake.OUT / name
        cover = np.array(Image.open(file).convert("RGB"))
        shade = under_leaves(plants, len(cover), spacing, centre)
        cover[..., 0] = np.maximum(cover[..., 0], np.round(shade * 230).astype(np.uint8))
        # Under a loose stand the floor is still litter and fern. Meadows with a few trees stay meadow.
        stand = ndimage.gaussian_filter(np.maximum(shade, cover[..., 0] / 255), 7 / spacing)
        cover[..., 2] = np.round(np.clip((stand - 0.14) / 0.16, 0, 1) * 255).astype(np.uint8)
        Image.fromarray(cover).save(file)
        print(name, f"{shade.mean():.0%} under leaves")


if __name__ == "__main__":
    main()
