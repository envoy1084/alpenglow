"""Bake the mountains around the basin, as far as the lake can see: a mesh, normals, colour and heights for shade.

Run Art/Lake/fetch.py first. Writes to Assets/Horizon. Heights come from swissALTIRegio, colour from the map
tiles of SWISSIMAGE. Both are 10 m to a texel and are kept in the survey cache.

Mountains.mesh: "AMT2", count of vertices, count of blocks, count of triangles, how far each level strays, then a block
    as its lowest and highest X, Y and Z and the first and last triangle of each level, then vertices as three Float32,
    then triangles as three UInt32. The levels share the vertices.
"""

import concurrent.futures
import struct
import subprocess
import sys
from pathlib import Path

import numpy as np
import rasterio
from PIL import Image
from rasterio.enums import Resampling
from rasterio.windows import from_bounds
from scipy import ndimage

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Lake"))
import bake
import fetch
import survey

OUT = survey.ROOT / "Assets/Horizon"
TILES = "https://wmts.geo.admin.ch/1.0.0/ch.swisstopo.swissimage-product/default/current/2056/20/{}/{}.jpeg"
REGIO = "https://data.geo.admin.ch/ch.swisstopo.swissaltiregio/swissaltiregio/swissaltiregio_2056_5728.tif"
SIZE, SPACING = 8192, 12.0
WIDTH = SIZE * SPACING
# Where a boat can be, for what it can see.
EYES = [(-7000, 3700), (-6200, 2700), (-4800, 2100), (-3300, 1700), (-2600, 200), (-1500, 900), (-60, 30), (600, -1500),
        (1500, -900), (2600, -3000), (3400, -1500), (4600, -3600), (5600, -3200), (6900, -3300)]  # fmt: skip
# A camera above the boat, and what may stand on the ground.
EYE_HEIGHT, TREES = 60, 28
# Radians by which each level of the mesh may stray from the survey: for a long lens, half a pixel of an ordinary view
# while paddling, and a pixel of what the lake mirrors.
STRAY = (0.00022, 0.00043, 0.001)
BLOCK = 32


def heights():
    """Corners of every cell, in metres above the lake."""
    cache = survey.CACHE / "horizon-ground.npy"
    if not cache.exists():
        half = WIDTH / 2
        with rasterio.open(REGIO) as source:
            window = from_bounds(survey.EAST - half - 6, survey.NORTH - half - 6, survey.EAST + half + 6,
                                 survey.NORTH + half + 6, source.transform)  # fmt: skip
            data = source.read(1, window=window, out_shape=(SIZE + 1, SIZE + 1), resampling=Resampling.cubic)
        np.save(cache, data.astype(np.float32))
    return np.load(cache) - survey.LEVEL


def hidden(ground):
    """How many metres each place lies below what can be seen from the lake, at the best of the eyes."""
    deep = np.full(ground.shape, 9999.0, np.float32)
    turn = np.arange(0, 2 * np.pi, 10 / (WIDTH / 2))
    way = np.stack([np.sin(turn), -np.cos(turn)])
    for x, z in EYES:
        highest = np.full(len(turn), -9.0)
        for reach in np.arange(300.0, WIDTH * 0.72, SPACING * 0.8):
            i = np.round((x + way[0] * reach) / SPACING + SIZE / 2).astype(int)
            j = np.round((z + way[1] * reach) / SPACING + SIZE / 2).astype(int)
            inside = (i >= 0) & (j >= 0) & (i <= SIZE) & (j <= SIZE)
            if not inside.any():
                break
            i, j, line = i[inside], j[inside], highest[inside]
            rise = ground[j, i] - reach * reach / 1.272e7 - EYE_HEIGHT
            np.minimum.at(deep, (j, i), np.maximum(0, line * reach - rise - TREES).astype(np.float32))
            highest[inside] = np.maximum(line, rise / reach)
        print("seen from", x, z, f"{(deep <= 0).mean():.3f}", flush=True)
    # Rays thin out with distance and leave cells between them.
    return ndimage.minimum_filter(deep, 5)


def saturated(ground, allowed):
    """Error of every vertex over what is allowed there, never less than that of the vertices that depend on it."""
    size = len(ground) - 1
    error = np.zeros_like(ground)

    def settle(j, i, dj, di, children):
        own = np.abs(ground[j, i] - (ground[j - dj, i - di] + ground[j + dj, i + di]) / 2) / allowed[j, i]
        for y, x in children:
            y, x = j + y, i + x
            inside = (y >= 0) & (x >= 0) & (y <= size) & (x <= size)
            own = np.maximum(own, np.where(inside, error[y.clip(0, size), x.clip(0, size)], 0))
        error[j, i] = own

    step = 1
    while step < size:
        half = step // 2
        corners = [(-half, -half), (-half, half), (half, -half), (half, half)] if half else []
        even, odd = np.arange(0, size + 1, 2 * step), np.arange(step, size, 2 * step)
        settle(*np.meshgrid(even, odd, indexing="ij"), 0, step, corners)
        settle(*np.meshgrid(odd, even, indexing="ij"), step, 0, corners)
        j, i = np.meshgrid(odd, odd, indexing="ij")
        # Diagonals of neighbouring squares meet in the middle of the square around all four.
        lean = np.where(((i // (2 * step)) + (j // (2 * step))) % 2 == 0, step, -step)
        settle(j, i, step, lean, [(-step, 0), (step, 0), (0, -step), (0, step)])
        step *= 2
    return error


def triangles(split):
    """Right triangles as rows of J, I for both ends of the long side and the corner. Each halves where it must."""
    n = len(split) - 1
    open_, done = np.array([[0, 0, n, n, 0, n], [n, n, 0, 0, n, 0]]), []
    while len(open_):
        a, b, c = open_[:, :2], open_[:, 2:4], open_[:, 4:]
        middle = (a + b) // 2
        halve = split[middle[:, 0], middle[:, 1]] & (np.abs(a - c).sum(1) > 1)
        done.append(open_[~halve])
        a, b, c, middle = a[halve], b[halve], c[halve], middle[halve]
        open_ = np.concatenate([np.hstack([c, a, middle]), np.hstack([b, c, middle])])
    return np.concatenate(done)


def mesh(ground):
    x, z = np.meshgrid(np.arange(SIZE + 1), np.arange(SIZE + 1))
    x, z = (x - SIZE / 2) * SPACING, (z - SIZE / 2) * SPACING
    away = np.full(ground.shape, 1e9, np.float32)
    for east, south in EYES:
        away = np.minimum(away, np.hypot(x - east, z - south))
    below = hidden(ground)
    # The survey holds the lake as a plate at its own level, where it would fight with the water.
    ground = np.where((np.abs(ground) < 0.4) & (away < 4000), -60, ground)
    faces, blocks = [], []
    for stray in STRAY:
        # The ground within six kilometres of the eye is drawn finer by other means.
        allowed = np.maximum(away, 6000) * stray + 0.5 * below
        level = triangles(saturated(ground, allowed) > 1).reshape(-1, 3, 2)
        centre = level.mean(1) * BLOCK / (SIZE + 1)
        block = centre[:, 0].astype(int) * BLOCK + centre[:, 1].astype(int)
        order = np.argsort(block, kind="stable")
        faces.append(level[order])
        blocks.append(block[order])
    # A coarse triangle can be larger than a block, so a block may have none on one level.
    starts = [np.searchsorted(block, np.arange(BLOCK * BLOCK + 1)) for block in blocks]
    before = np.cumsum([0, *map(len, faces)])
    spots, index = np.unique(np.concatenate(faces).reshape(-1, 2) @ [SIZE + 1, 1], return_inverse=True)
    j, i = np.divmod(spots, SIZE + 1)
    points = np.stack([(i - SIZE / 2) * SPACING, ground[j, i], (j - SIZE / 2) * SPACING], 1).astype("<f4")
    index = index.reshape(-1, 3)
    table = b""
    count = 0
    for block in range(BLOCK * BLOCK):
        ranges = [(base + start[block], base + start[block + 1]) for base, start in zip(before, starts)]
        if all(first == last for first, last in ranges):
            continue
        own = points[np.unique(np.concatenate([index[first:last] for first, last in ranges]))]
        table += struct.pack(f"<6f{2 * len(STRAY)}I", *own.min(0), *own.max(0), *np.ravel(ranges))
        count += 1
    with (OUT / "Mountains.mesh").open("wb") as sink:
        sink.write(struct.pack(f"<4s3I{len(STRAY)}f", b"AMT2", len(points), count, len(index), *STRAY))
        sink.write(table + points.tobytes() + index.astype("<u4").tobytes())
    print("Mountains.mesh", len(points), "vertices", [len(level) for level in faces], "triangles", count, "blocks",
          flush=True)  # fmt: skip


def normals(ground):
    east = (ground[:-1, 1:] + ground[1:, 1:] - ground[:-1, :-1] - ground[1:, :-1]) / (2 * SPACING)
    south = (ground[1:, :-1] + ground[1:, 1:] - ground[:-1, :-1] - ground[:-1, 1:]) / (2 * SPACING)
    size = np.sqrt(1 + east**2 + south**2)
    lean = np.stack([-east / size, -south / size, np.zeros_like(size)], -1)
    save("MountainNormals", np.round((lean * 0.5 + 0.5) * 255).astype(np.uint8), color=False)


def photograph():
    folder = survey.CACHE / "photo-10m"
    folder.mkdir(exist_ok=True)
    half, reach = WIDTH / 2, 2560.0
    columns = range(int((survey.EAST - half - 2420000) // reach), int((survey.EAST + half - 2420000) // reach) + 1)
    rows = range(int((1350000 - survey.NORTH - half) // reach), int((1350000 - survey.NORTH + half) // reach) + 1)
    whole = Image.new("RGB", (256 * len(columns), 256 * len(rows)))

    def place(spot):
        column, row = spot
        target = folder / f"{column}-{row}.jpeg"
        fetch.fetch(target, TILES.format(column, row))
        return column, row, Image.open(target).convert("RGB")

    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        for column, row, tile in pool.map(place, [(c, r) for c in columns for r in rows]):
            whole.paste(tile, (256 * (column - columns[0]), 256 * (row - rows[0])))
    west = (survey.EAST - half - 2420000 - columns[0] * reach) / 10
    north = (1350000 - survey.NORTH - half - rows[0] * reach) / 10
    return np.asarray(whole.resize((SIZE, SIZE), Image.BICUBIC, (west, north, west + WIDTH / 10, north + WIDTH / 10)))


def save(name, image, color):
    Image.fromarray(image).save(OUT / f"{name}.png")
    gamma = ["--gamma_in=sRGB", "--gamma_out=sRGB"] if color else ["--gamma_in=1.0", "--gamma_out=1.0"]
    subprocess.run(["xcrun", "TextureConverter", "--compression_format=ASTC6x6", "--compression_quality=Normal",
                    "--compressor=ISPC", *gamma, f"--output={OUT / name}.ktx", OUT / f"{name}.png"], check=True)  # fmt: skip
    (OUT / f"{name}.png").unlink()


def colour():
    photo = photograph().astype(np.float32)
    save("MountainPhoto", np.round(255 * bake.verdant(bake.delight(photo)) ** (1 / 2.2)).astype(np.uint8), color=True)


def relief():
    ground = heights()
    bake.write_height(OUT / "Mountains.height", ground[:-1, :-1].reshape(2048, 4, 2048, 4).mean((1, 3)), 4 * SPACING)
    normals(ground)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    parts = {"relief": relief, "colour": colour, "mesh": lambda: mesh(heights())}
    for part in sys.argv[1:] or parts:
        parts[part]()
