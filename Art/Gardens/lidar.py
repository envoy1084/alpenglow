"""What grows between the houses of Iseltwald, read off the lidar of 2024: single trees, clipped hedges and shrubs.

swisstopo sorts the points of swissSURFACE3D into ground, plants and buildings. The points of plants alone, as height over
the ground on half-metre cells, show every hedge as a line and every garden tree as a dome.
Run Art/Lake/fetch.py first. Writes research/scratchpad/geodata/gardens.json.
"""

import json
import struct
import sys
import zipfile
from pathlib import Path

import numpy as np
import rasterio
import shapely
from rasterio.merge import merge
from scipy import ndimage
from skimage.feature import peak_local_max
from skimage.morphology import remove_small_objects, skeletonize
from skimage.segmentation import watershed

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Art/Lake"))
import bake  # noqa: E402
import survey  # noqa: E402

FOUND = survey.CACHE / "gardens.json"
# West, north, east and south of the village in the game's metres.
WEST, NORTH, EAST, SOUTH = -1000.0, 340.0, -180.0, 840.0
CELL = 0.5
ROWS, COLUMNS = round((SOUTH - NORTH) / CELL), round((EAST - WEST) / CELL)
PLANTS, BUILDINGS = 3, 6
# A clipped hedge is no wider and no taller than this, and what is lower than KNEE is grass and flowers.
KNEE, HEAD, WIDE = 0.55, 3.0, 2.6
TREE = 2.7


def points():
    """Position in the game's frame and class of every lidar point of the village's square kilometre."""
    archive = next((survey.CACHE / "village-points").glob("*2640-1173*.zip"))
    with zipfile.ZipFile(archive) as pack:
        raw = np.frombuffer(pack.read(pack.namelist()[0]), np.uint8)
    head = raw[:375].tobytes()
    start, form, size, count = struct.unpack_from("<I", head, 96)[0], head[104], *struct.unpack_from("<HI", head, 105)
    if form > 5:
        raise ValueError(f"LAS point format {form} is not read here")
    rows = raw[start:start + size * count].reshape(count, size)
    place = rows[:, :12].copy().view("<i4") * struct.unpack_from("<3d", head, 131) + struct.unpack_from("<3d", head, 155)
    x, z = place[:, 0] - survey.EAST, survey.NORTH - place[:, 1]
    here = (x > WEST) & (x < EAST) & (z > NORTH) & (z < SOUTH)
    return np.stack([x, place[:, 2] - survey.LEVEL, z], 1)[here], rows[here, 15]


def cell(x, z):
    return ((z - NORTH) / CELL).astype(int), ((x - WEST) / CELL).astype(int)


def heights():
    """Height of plants over the ground, and of roofs."""
    size = 4400
    ground = bake.holes(survey.tiles("ground-fine", size, CELL)[0] - survey.LEVEL)
    row, column = round(NORTH / CELL + size / 2), round(WEST / CELL + size / 2)
    ground = ground[row:row + ROWS, column:column + COLUMNS]
    place, kind = points()
    j, i = cell(place[:, 0], place[:, 2])
    over = place[:, 1] - ground[j, i]
    out = []
    for wanted in (PLANTS, BUILDINGS):
        top = np.zeros((ROWS, COLUMNS), np.float32)
        here = kind == wanted
        np.maximum.at(top, (j[here], i[here]), over[here])
        out.append(top)
    return ground, *out


def photo():
    """The aerial photograph of 2024, averaged over each cell, 0 to 1."""
    bounds = (survey.EAST + WEST, survey.NORTH - SOUTH, survey.EAST + EAST, survey.NORTH - NORTH)
    files = sorted((survey.CACHE / "village-photo").glob("*.tif"))
    image, _ = merge(files, bounds=bounds, res=CELL, resampling=rasterio.enums.Resampling.average)
    return np.moveaxis(image[:3], 0, -1)[:ROWS, :COLUMNS].astype(np.float32) / 255


def solid(plants):
    """Two points fall on a square metre of some hedges. Closes the cells the laser missed between them."""
    full = ndimage.grey_closing(plants, 3)
    return np.where(plants > 0, plants, full)


def lines(mask):
    """Chains of cells along a skeleton, cut at every fork, as arrays of (x, z)."""
    thin = skeletonize(mask)
    ways = ndimage.convolve(thin.astype(int), np.ones((3, 3), int), mode="constant") - 1
    forks = thin & (ways > 2)
    pieces, count = ndimage.label(thin & ~ndimage.binary_dilation(forks, np.ones((3, 3))), np.ones((3, 3)))
    for index, box in enumerate(ndimage.find_objects(pieces), 1):
        cells = np.argwhere(pieces[box] == index)
        if len(cells) < 5:
            continue
        # A chain without forks has two ends. Walk it from one of them.
        near = np.abs(cells[:, None] - cells[None]).max(-1) == 1
        ends = np.flatnonzero(near.sum(1) == 1)
        walk, left = [ends[0] if len(ends) else 0], set(range(len(cells)))
        left.discard(walk[0])
        while True:
            onward = [k for k in np.flatnonzero(near[walk[-1]]) if k in left]
            if not onward:
                break
            walk.append(min(onward, key=lambda k: np.abs(cells[k] - cells[walk[-1]]).sum()))
            left.discard(walk[-1])
        row, column = (cells[walk] + [box[0].start, box[1].start]).T + 0.5
        yield np.stack([WEST + column * CELL, NORTH + row * CELL], 1)


def joined(parts, plants):
    """Runs one hedge on through the gaps its forks and thin places leave, where the next piece goes on straight and
    something stands between. A gate stays open."""
    parts = [np.asarray(p.coords) for p in parts]
    while True:
        best = None
        for a in range(len(parts)):
            for b in range(a + 1, len(parts)):
                for p in (parts[a], parts[a][::-1]):
                    for q in (parts[b], parts[b][::-1]):
                        gap = q[0] - p[-1]
                        away = np.linalg.norm(gap)
                        way, on = p[-1] - p[-2], q[1] - q[0]
                        straight = way @ on / np.linalg.norm(way) / np.linalg.norm(on)
                        aside = abs(np.cross(np.append(way, 0), np.append(gap, 0))[2]) / np.linalg.norm(way)
                        between = plants[cell(*np.linspace(p[-1], q[0], 7).T)].min()
                        if away < 2.6 and straight > 0.9 and aside < 0.8 and between > 0.3 and (best is None or away < best[0]):
                            best = (away, a, b, np.concatenate([p, q]))
        if best is None:
            return [shapely.LineString(p).simplify(0.4) for p in parts]
        _, a, b, both = best
        parts = [p for k, p in enumerate(parts) if k not in (a, b)] + [both]


def hedges(plants, roofs, colour):
    """Clipped rows: narrow, even in height and longer than they are wide."""
    low = (plants > KNEE) & (plants < HEAD) & (roofs < 1)
    wide = ndimage.distance_transform_edt(np.pad(plants > KNEE, 1))[1:-1, 1:-1] * CELL
    mask = remove_small_objects(low, max_size=8, connectivity=2)
    kept = []
    for line in lines(mask):
        j, i = cell(*line.T)
        half, tall = wide[j, i], plants[j, i]
        way = shapely.LineString(line).simplify(0.55)
        straight = np.linalg.norm(line[-1] - line[0]) / max(way.length, 0.1)
        # Trees and thickets are broad here and thin there, and uneven at the top.
        if way.length > 2.4 and np.median(half) < WIDE / 2 and np.quantile(half, 0.8) < WIDE * 0.62 and straight > 0.8 \
                and tall.std() < 0.24 * tall.mean() + 0.12 and np.median(tall) > 0.62:
            kept.append(way)
    out = []
    for way in joined(kept, plants):
        if way.length < 3.5:
            continue
        spots = np.array([way.interpolate(t).coords[0] for t in np.arange(0.2, way.length, 0.5)])
        j, i = cell(*spots.T)
        around = np.stack([plants[np.clip(j + a, 0, ROWS - 1), np.clip(i + b, 0, COLUMNS - 1)] for a in (-1, 0, 1) for b in (-1, 0, 1)])
        tall = np.quantile(around, 0.8, axis=0)
        out.append(dict(line=np.round(way.coords, 2).tolist(), height=round(float(np.median(tall)), 2),
                        wide=round(float(np.clip(2 * np.median(wide[j, i]) - 0.3, 0.6, 2.2)), 2),
                        colour=np.round(colour[j, i].mean(0), 3).tolist()))
    return out


def trees(plants, colour, rows):
    """Every dome over head height that is no part of a hedge, with the radius of its crown."""
    free = plants.copy()
    free[rows & (plants < HEAD)] = 0
    soft = ndimage.gaussian_filter(ndimage.grey_closing(free, 3), 1.3)
    tops = peak_local_max(soft, min_distance=3, threshold_abs=TREE * 0.62, exclude_border=False)
    marks = np.zeros(soft.shape, int)
    marks[tuple(tops.T)] = np.arange(1, len(tops) + 1)
    crowns = watershed(-soft, marks, mask=free > 1.2)
    out = []
    for index, (row, column) in enumerate(tops, 1):
        box = np.s_[max(0, row - 24):row + 25, max(0, column - 24):column + 25]
        inside = crowns[box] == index
        area = inside.sum() * CELL**2
        tall = float(np.quantile(free[box][inside], 0.98)) if area else 0
        if area < 1.2 or tall < TREE:
            continue
        j, i = np.nonzero(inside)
        # The trunk stands under the middle of the crown, not under its highest twig.
        x, z = WEST + (box[1].start + i.mean() + 0.5) * CELL, NORTH + (box[0].start + j.mean() + 0.5) * CELL
        out.append(dict(place=[round(x, 2), round(z, 2)], height=round(tall, 2), radius=round(float(np.sqrt(area / np.pi)), 2),
                        colour=np.round(np.quantile(colour[box][inside], 0.6, axis=0), 3).tolist()))
    return out, crowns > 0


def shrubs(plants, roofs, colour, taken):
    """What is left: rounded plants from knee to head height."""
    left = np.where(taken | (roofs > 1), 0, plants)
    soft = ndimage.gaussian_filter(left, 1.0)
    tops = peak_local_max(soft, min_distance=2, threshold_abs=0.42, exclude_border=False)
    marks = np.zeros(soft.shape, int)
    marks[tuple(tops.T)] = np.arange(1, len(tops) + 1)
    bushes = watershed(-soft, marks, mask=left > 0.4)
    sizes = np.bincount(bushes.ravel(), minlength=len(tops) + 1) * CELL**2
    out = []
    for index, (row, column) in enumerate(tops, 1):
        if sizes[index] < 0.7:
            continue
        shade = colour[row, column]
        out.append(dict(place=[round(WEST + (column + 0.5) * CELL, 2), round(NORTH + (row + 0.5) * CELL, 2)],
                        height=round(float(left[max(0, row - 1):row + 2, max(0, column - 1):column + 2].max()), 2),
                        radius=round(float(min(1.6, np.sqrt(sizes[index] / np.pi))), 2), colour=np.round(shade, 3).tolist()))
    return out


def green(colour):
    """Parasols, boat covers and caravans count as plants for the laser, but not for the camera. Red leaves do."""
    red, leaf, blue = np.moveaxis(ndimage.uniform_filter(colour, (3, 3, 1)), -1, 0)
    pale = np.minimum(np.minimum(red, leaf), blue) > 0.62
    return ((leaf - blue > 0.012) | (leaf - red > 0.02) | (red - blue > 0.05) | (red + leaf + blue < 0.75)) & ~pale


def main():
    ground, plants, roofs = heights()
    colour = photo()
    plants = solid(plants) * green(colour)
    rows = hedges(plants, roofs, colour)
    band = np.zeros(plants.shape, bool)
    for row in rows:
        way = shapely.LineString(row["line"])
        spots = np.array([way.interpolate(t).coords[0] for t in np.arange(0, way.length, 0.25)])
        band[cell(*spots.T)] = True
    band = ndimage.distance_transform_edt(~band) * CELL < 1.1
    single, crowns = trees(plants, colour, band)
    low = shrubs(plants, roofs, colour, band | crowns)
    FOUND.write_text(json.dumps(dict(hedges=rows, trees=single, shrubs=low)))
    print("hedges", len(rows), "m", round(sum(shapely.LineString(r["line"]).length for r in rows)),
          "trees", len(single), "shrubs", len(low))


if __name__ == "__main__":
    main()
