"""Bake the lake basin for the engine: heights, colour and the real trees of the shore.

Run fetch.py and survey.py first. Writes to Assets/Lake. Heights are little-endian UInt16 over a stated range.
"""

import json
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

import survey

OUT = survey.ROOT / "Assets/Lake"
# Trees are drawn one by one inside this radius of the origin. Beyond it woods seen from afar are raised by Woods.png.
GROVE = 1550.0


def holes(grid):
    """Fill missing cells from the nearest known one."""
    missing = np.isnan(grid)
    if missing.any():
        near = ndimage.distance_transform_edt(missing, return_distances=False, return_indices=True)
        grid = grid[tuple(near)]
    return grid


def axes(size, spacing):
    line = ((np.arange(size) + 0.5) - size / 2) * spacing
    return line[None, :], line[:, None]


def write_height(name, grid, spacing):
    low, high = float(grid.min()), float(grid.max())
    packed = np.round((grid - low) / (high - low) * 65535).astype("<u2")
    with (OUT / name).open("wb") as sink:
        sink.write(struct.pack("<4sIfff", b"AHGT", grid.shape[0], spacing, low, high - low))
        sink.write(packed.tobytes())
    print(name, grid.shape, f"{low:.1f} to {high:.1f} m", flush=True)


def shoreline(ground, bed):
    """Join bed and bank. Both surveys agree near the waterline, so the lower one wins there."""
    lake = ~np.isnan(bed)
    level = np.where(lake & (bed < 0.6), np.fmin(bed, np.where(ground < 0.4, bed, ground)), ground)
    # The ground model holds the lake as a flat plate. Cells of it without a depth sink with distance from shore.
    plate = (~lake) & (np.abs(ground) < 0.35)
    depth = ndimage.distance_transform_edt(plate) * 0.12
    return np.where(plate, np.minimum(ground, -np.minimum(depth, 2.0)), level)


def delight(photo):
    """Lift the shade that the survey flight baked into north slopes, keeping hue and local contrast."""
    linear = (photo / 255.0) ** 2.2
    luma = linear @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    broad = ndimage.gaussian_filter(luma, 14)
    target = np.clip(broad, 0.045, 0.30)
    gain = np.clip((target / np.maximum(broad, 0.004)) ** 0.75, 1.0, 4.0)
    lifted = linear * gain[..., None]
    # The aerial camera's blue cast sits mostly in the shade.
    shade = np.clip((gain - 1) / 2, 0, 1)[..., None]
    lifted *= 1 - shade * np.array([0.0, 0.02, 0.30], np.float32)
    return np.clip(lifted, 0, 1)


def verdant(albedo):
    """Haze below the survey aircraft greys the grass. Give it the reflectance measured on meadows."""
    red, green, blue = np.moveaxis(albedo, -1, 0)
    lush = np.clip(((2 * green - red - blue) / (red + green + blue + 1e-4) - 0.03) / 0.15, 0, 1)[..., None]
    return albedo * (1 - lush * np.array([0.50, 0.36, 0.72], np.float32))


def built(size, spacing):
    """Cells under buildings, which Art/Structures models, so that the lidar must not raise the ground there."""
    file = survey.CACHE / "buildings/clearings.json"
    mask = Image.new("1", (size, size))
    draw = ImageDraw.Draw(mask)
    for ring in json.loads(file.read_text()) if file.exists() else []:
        draw.polygon([(x / spacing + size / 2 - 0.5, z / spacing + size / 2 - 0.5) for x, z in ring], fill=1, outline=1)
    return np.asarray(mask)


def in_shade(red, green, blue):
    """Where the photograph is dark and blue: the shade of trees, which is not green although they are. 0 to 255."""
    luma = ndimage.uniform_filter(0.21 * red + 0.72 * green + 0.07 * blue, 3)
    return (luma < 64) & (ndimage.uniform_filter(blue - red, 3) > -4)


def woods(ground, spacing):
    """Metres that far woods add to the ground, as the lidar saw them. Woods.png holds them, 40 m at white."""
    size = len(ground)
    surface = survey.tiles("surface-4m", size, spacing)[0] - survey.LEVEL
    canopy = np.clip(np.where(np.isnan(surface), 0, surface - ground), 0, 40)
    red, green, blue = (holes(band) for band in survey.tiles("photo", size, spacing))
    # Roofs are not green. On a rock face the surface strays from the ground by its own height, for lack of trees.
    leafy = (ndimage.uniform_filter(green - 0.5 * (red + blue), 3) > 1.0) | in_shade(red, green, blue)
    steep = np.hypot(*np.gradient(ground, spacing))
    canopy *= leafy & (canopy > 3)
    canopy *= np.clip((2.8 - steep) / 0.6, 0, 1)
    x, z = axes(size, spacing)
    canopy *= np.clip((np.hypot(x, z) - GROVE) / 60, 0, 1)
    # Houses and tracks are drawn on their own. Art/FarShore/bake.py marks where those across the lake stand.
    canopy[built(size, spacing) | (np.array(Image.open(survey.CACHE / "open-ground.png")) > 0)] = 0
    canopy = ndimage.gaussian_filter(canopy, 0.6)
    Image.fromarray(np.round(canopy / 40 * 255).astype(np.uint8)).save(OUT / "Woods.png")


def basin():
    size, spacing = 4096, 6.0
    ground = holes(survey.tiles("ground", size, spacing)[0] - survey.LEVEL)
    woods(ground, spacing)
    write_height("Basin.height", shoreline(ground, survey.bed(size, spacing)).astype(np.float32), spacing)


def colour():
    size, spacing = 8192, 3.0
    photo = survey.tiles("photo", size, spacing)
    photo = np.stack([holes(band) for band in photo], axis=-1).astype(np.float32)
    albedo = verdant(delight(photo))
    image = np.round(255 * albedo ** (1 / 2.2)).astype(np.uint8)
    Image.fromarray(image).save(OUT / "Basin.png")
    print("Basin.png", image.reshape(-1, 3).mean(0), flush=True)


def crowns(size, spacing, sets=("ground-fine", "surface"), centre=(0.0, 0.0), reach_limit=GROVE):
    """One record per real tree: place, height, conifer, a random number, brightness and greenness."""
    ground = holes(survey.tiles(sets[0], size, spacing, centre=centre)[0] - survey.LEVEL)
    surface = holes(survey.tiles(sets[1], size, spacing, centre=centre)[0] - survey.LEVEL)
    photo = np.stack([holes(b) for b in survey.tiles("photo", size, spacing, centre=centre)], -1).astype(np.float32) / 255
    height = ndimage.gaussian_filter(np.clip(surface - ground, 0, 50), 1.1)
    trees = []
    x, z = axes(size, spacing)
    reach = np.hypot(x, z)
    # Taller crowns are wider, so they need a wider search for their one true top.
    taken = np.zeros_like(height, bool)
    for low, high, window in [(24, 60, 11), (14, 24, 9), (7, 14, 7), (2.5, 7, 5)]:
        top = (height == ndimage.maximum_filter(height, window)) & (height >= low) & (height < high) & ~taken
        for j, i in np.argwhere(top & (reach < reach_limit)):
            trees.append((j, i))
        taken |= ndimage.binary_dilation(top, iterations=window // 3)
    j, i = np.array(trees).T
    tall = height[j, i]
    # A roof is flat and grey or red. A crown is rough and green.
    soft = np.stack([ndimage.uniform_filter(photo[..., k], 7) for k in range(3)], -1)[j, i]
    green = soft[:, 1] - 0.5 * (soft[:, 0] + soft[:, 2])
    rough = ndimage.generic_gradient_magnitude(np.clip(surface - ground, 0, 50), ndimage.sobel)
    rough = ndimage.uniform_filter(rough, 7)[j, i]
    alive = ~built(size, spacing)[j, i] & (green > 0.004) & ((rough > 4) | (tall < 7)) & (ground[j, i] > -0.2)
    # Conifers are darker, bluer and drop away faster from the tip.
    drop = np.zeros(len(j), np.float32)
    for dj, di in [(5, 0), (-5, 0), (0, 5), (0, -5)]:
        drop += tall - height[np.clip(j + dj, 0, size - 1), np.clip(i + di, 0, size - 1)]
    drop /= 4 * np.maximum(tall, 5)
    luma = soft @ np.array([0.21, 0.72, 0.07])
    pointed = drop * 4.0 - (luma - 0.30) * 2.2 - green * 5.0
    conifer = pointed > np.percentile(pointed[alive], 62)
    rng = np.random.default_rng(1084)
    records = np.zeros((alive.sum(), 8), "<f4")
    records[:, 0] = centre[0] + x[0, i[alive]] + rng.uniform(-0.2, 0.2, alive.sum())
    records[:, 1] = ground[j[alive], i[alive]]
    records[:, 2] = centre[1] + z[j[alive], 0] + rng.uniform(-0.2, 0.2, alive.sum())
    records[:, 3] = tall[alive]
    records[:, 4] = conifer[alive]
    records[:, 5] = rng.uniform(0, 1, alive.sum())
    records[:, 6:8] = np.stack([luma[alive], green[alive]], -1)
    return records


def grove():
    """The shore survey at half a metre and one record per real tree."""
    size, spacing = 4096, 0.5
    ground = survey.tiles("ground-fine", size, spacing)[0] - survey.LEVEL
    bed = ndimage.gaussian_filter(holes(survey.bed(size, spacing)), 1.0)
    bed[np.isnan(survey.bed(size, spacing))] = np.nan
    write_height("Shore.height", shoreline(holes(ground), bed).astype(np.float32), spacing)

    size = int(2 * GROVE / spacing) + 200
    records = crowns(size, spacing)
    records[np.argsort(np.hypot(records[:, 0], records[:, 2]))].tofile(OUT / "Trees.bin")
    print("Trees.bin", len(records), "trees", int(records[:, 4].sum()), "conifers", flush=True)
    near = np.hypot(records[:, 0], records[:, 2]) < 400
    span = 2048
    cells = np.clip(((records[:, [2, 0]] / 2) + span / 2).astype(int), 0, span - 1)
    cover = np.zeros((span, span), np.float32)
    np.maximum.at(cover, (cells[:, 0], cells[:, 1]), records[:, 3])
    # A crown is about a third as wide as the tree is tall.
    reach = ndimage.maximum_filter(cover, 5)
    shade = np.clip(ndimage.gaussian_filter(reach, 1.5) / 12, 0, 1)
    Image.fromarray(np.round(shade * 255).astype(np.uint8)).save(OUT / "Cover.png")
    print("near shore", near.sum(), "median height", np.median(records[near, 3]))


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    parts = {"grove": grove, "basin": basin, "colour": colour}
    for name in sys.argv[1:] or parts:
        parts[name]()
