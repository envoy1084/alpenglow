"""How much of the sky and of the lake each place in the woods by the shore sees, by direction.

Rays leave points on a grid over the first metres of land and water and cross the crowns as thin fog. A leaf below a gap and
one in a thicket then get different light, whatever the hour: Shaders/Forest/Woodlight.h multiplies the live sky by this.

Reads Assets/Forest/Plants.bin and the baked lake. Writes Assets/Light/Wood.bin in about two minutes.
"""

import json
import struct
import sys
from concurrent.futures import ProcessPoolExecutor
from functools import cache
from pathlib import Path

import numpy as np
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
for folder in ("Shore", "Forest", "Gardens"):
    sys.path.insert(0, str(ROOT / "Art" / folder))
from bank_trees import FORMS  # noqa: E402
from foliage import RECORD as VERTEX, SPRUCE_BARK, SNAG  # noqa: E402
from plant import KIND, RECORD  # noqa: E402
from plants import KINDS as GARDEN  # noqa: E402
from scatter import Bank  # noqa: E402

OUT = ROOT / "Assets/Light/Wood.bin"
# Metres between points, points along a tile without the one it shares, and heights above the ground.
GRID, TILE, LAYERS = 2.0, 64, (0.5, 2.0, 5.0, 11.0, 23.0)
SPAN = 24576.0
LAND, WATER = 60.0, 24.0
# Fog of leaves: cells in metres, height of the grid, and how far a ray looks.
CELL, TALL, REACH = 2.0, 46.0, 70.0
# Leaf area over the ground a crown covers. Leaves hang in clumps, so light finds more ways than their area says.
LEAVES = 3.2
RINGS, RISES = 5, 10


def names():
    text = (ROOT / "Game/World/Shore/Forest.swift").read_text()
    overhangs = [line.split('"')[1::2] for line in text.split("static let overhangs")[1].split("]")[1].splitlines()]
    bank = [name + suffix for suffix in ("", "B", "C", "D") for name in ("BankAlder", "BankBeech", "BankAsh", "BankHazel")]
    walls = [pair[i] for pair in overhangs for i in range(0, len(pair), 2)]
    return list(KIND) + bank + walls + list(GARDEN)


@cache
def crown(name):
    """Height and radius of a tree as modelled, and the shares of its leaves by height and ring."""
    raw = (ROOT / f"Assets/Forest/{name}1.tree").read_bytes()
    size = struct.unpack_from("<I", raw, 4)[0]
    head = json.loads(raw[8:8 + size])
    v = np.frombuffer(raw, VERTEX, head["vertices"], 8 + size)
    layer = v["g"][:, 1]
    p = v["p"][(layer < SPRUCE_BARK) | (layer > SNAG)]
    if len(p) < 30:
        return head["height"], 1.0, None
    out = np.hypot(p[:, 0], p[:, 2])
    radius = np.quantile(out, 0.97)
    share, _, _ = np.histogram2d(p[:, 1] / head["height"], out / radius, (RISES, RINGS), ((0, 1.0001), (0, 1.0001)))
    return head["height"], radius, share / share.sum()


def fog(plants, bank, low, count):
    """Leaves met per metre in each cell over the ground, for light from any side."""
    grid = np.zeros((int(TALL / CELL), count, count), np.float32)
    area = np.pi * (np.arange(1, RINGS + 1) ** 2 - np.arange(RINGS) ** 2) / RINGS**2
    for plant in plants:
        height, radius, share = crown(ALL[plant["kind"]])
        if share is None:
            continue
        tall = plant["height"] / height
        wide = radius * tall * (0.80 + 0.46 * plant["wide"] / 255)
        x, y, z = plant["place"]
        reach = int(np.ceil(wide / CELL))
        i, j = int((x - low[0]) / CELL), int((z - low[1]) / CELL)
        a, b = np.mgrid[max(0, j - reach):min(count, j + reach + 1), max(0, i - reach):min(count, i + reach + 1)]
        if not a.size:
            continue
        out = np.hypot((b + 0.5) * CELL + low[0] - x, (a + 0.5) * CELL + low[1] - z) / wide
        ring = np.minimum((out * RINGS).astype(int), RINGS - 1)
        inside = out < 1 if wide > CELL else out <= out.min()
        # The crown stands level while the grid follows the ground.
        drop = y - bank[a, b]
        for k in range(RISES):
            level = ((drop + (k + 0.5) / RISES * plant["height"]) / CELL).astype(int)
            fits = inside & (level >= 0) & (level < len(grid))
            thick = 0.5 * LEAVES * share[k, ring] / area[ring] / (plant["height"] / RISES)
            np.add.at(grid, (level[fits], a[fits], b[fits]), thick[fits] * min(1.0, wide / CELL))
    return grid


def rays(count, down):
    """Directions spread evenly over a half of the sphere."""
    i = np.arange(count)
    y = (i + 0.5) / count * (-1 if down else 1)
    a, r = i * 2.39996, np.sqrt(1 - y * y)
    return np.stack([np.cos(a) * r, y, np.sin(a) * r], 1).astype(np.float32)


UP, DOWN = rays(72, False), rays(28, True)
# Openness for a surface that faces n is what its sky-lit half sees over what it would see on open ground. A constant and
# three slopes fit it for all n that do not face down.
FACES = np.concatenate([rays(40, False), np.float32([[0, 1, 0], [1, 0, 0], [-1, 0, 0], [0, 0, 1], [0, 0, -1]])])
WEIGHT = np.maximum(FACES @ UP.T, 0)
WEIGHT /= WEIGHT.sum(1, keepdims=True)
FIT = np.linalg.pinv(np.c_[np.ones(len(FACES)), FACES]) @ WEIGHT
STEPS = np.geomspace(1.2, REACH, 17)


def look(points, ground, height, leaves, low):
    """Share of light along every ray, and whether it ends in the lake."""
    pass_, lake = [], []
    for way in np.concatenate([UP, DOWN]):
        thick, seen, wet, before = np.zeros(len(points), np.float32), np.ones(len(points), bool), np.zeros(len(points), bool), 0.3
        for far in STEPS:
            mid = 0.5 * (before + far)
            p = points + way * mid
            i = np.clip(((p[:, 0] - low[0]) / CELL).astype(int), 0, height.shape[1] - 1)
            j = np.clip(((p[:, 2] - low[1]) / CELL).astype(int), 0, height.shape[0] - 1)
            over = p[:, 1] - height[j, i]
            wet |= seen & (p[:, 1] < 0) & (height[j, i] < 0)
            seen &= (over > -0.4) & (p[:, 1] > 0)
            level = np.clip((over / CELL).astype(int), 0, len(leaves) - 1)
            thick += np.where(seen & (over < TALL), leaves[level, j, i], 0) * (far - before)
            before = far
        pass_.append(np.exp(-thick) * seen if way[1] > 0 else np.exp(-thick) * wet)
    return np.stack(pass_, 1)


def tile(index):
    row, column = index
    low = np.array([column, row]) * TILE * GRID - SPAN / 2
    margin = 80.0
    start = low - margin
    count = int((TILE * GRID + 2 * margin) / CELL)
    x, z = np.meshgrid(start[0] + (np.arange(count) + 0.5) * CELL, start[1] + (np.arange(count) + 0.5) * CELL)
    height = BANK.at(x, z).astype(np.float32)
    x, z = np.meshgrid(low[0] + np.arange(TILE + 1) * GRID, low[1] + np.arange(TILE + 1) * GRID)
    ground = BANK.at(x, z).astype(np.float32)
    p = PLANTS["place"]
    end = start + count * CELL
    near = (p[:, 0] > start[0]) & (p[:, 0] < end[0]) & (p[:, 2] > start[1]) & (p[:, 2] < end[1])
    leaves = fog(PLANTS[near], height, start, count)
    out = np.zeros((len(LAYERS), TILE + 1, TILE + 1, 4), np.uint8)
    lake = np.zeros((TILE + 1, TILE + 1), np.float32)
    for k, rise in enumerate(LAYERS):
        points = np.stack([x, np.maximum(ground, 0) + rise, z], -1).reshape(-1, 3).astype(np.float32)
        light = look(points, ground, height, leaves, start)
        shape = light[:, :len(UP)] @ FIT.T
        out[k] = np.round(np.clip(shape * 0.5 + 0.5, 0, 1) * 255).reshape(TILE + 1, TILE + 1, 4)
        if k == 1:
            weight = np.maximum(-DOWN[:, 1], 0)
            lake[:] = (light[:, len(UP):] @ weight / weight.sum()).reshape(lake.shape)
    return index, out, np.stack([np.maximum(ground, 0), lake], -1).astype(np.float16)


def shore():
    """Tiles that hold a place near the edge of the lake."""
    spacing = 8.0
    n = int(SPAN / spacing)
    x, z = np.meshgrid((np.arange(n) + 0.5) * spacing - SPAN / 2, (np.arange(n) + 0.5) * spacing - SPAN / 2)
    # Only the lake is level with the survey's zero.
    ground = np.concatenate([BANK.at(a, b) for a, b in zip(np.array_split(x, 24), np.array_split(z, 24))])
    water = ndimage.binary_opening(ground < -0.3, iterations=2)
    band = (ndimage.distance_transform_edt(~water) * spacing < LAND) & (ndimage.distance_transform_edt(water) * spacing < WATER)
    p = PLANTS["place"]
    wood = np.zeros((n, n), bool)
    wood[((p[:, 2] + SPAN / 2) / spacing).astype(int), ((p[:, 0] + SPAN / 2) / spacing).astype(int)] = True
    band &= ndimage.binary_dilation(wood, iterations=6)
    side = int(TILE * GRID / spacing)
    return [tuple(t) for t in np.argwhere(band.reshape(n // side, side, n // side, side).any((1, 3)))]


ALL = names()
PLANTS = np.fromfile(ROOT / "Assets/Forest/Plants.bin", RECORD)
BANK = Bank()


def main():
    tiles = shore()
    columns = int(np.ceil(np.sqrt(len(tiles))))
    rows = int(np.ceil(len(tiles) / columns))
    size = TILE + 1
    index = np.zeros((int(SPAN / GRID / TILE),) * 2, np.uint16)
    sky = np.zeros((len(LAYERS), rows * size, columns * size, 4), np.uint8)
    ground = np.zeros((rows * size, columns * size, 2), np.float16)
    with ProcessPoolExecutor(6) as pool:
        for number, (at, light, floor) in enumerate(pool.map(tile, tiles, chunksize=4)):
            row, column = divmod(number, columns)
            here = np.s_[row * size:(row + 1) * size, column * size:(column + 1) * size]
            index[at] = number + 1
            sky[(slice(None), *here)], ground[here] = light, floor
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_bytes(b"AWDL" + struct.pack("<5I", len(index), columns, rows, size, len(LAYERS)) + index.tobytes() +
                    ground.tobytes() + sky.tobytes())
    print(f"{len(tiles)} tiles, {OUT.stat().st_size / 1e6:.1f} MB, sky over the ground "
          f"{np.quantile(sky[0, ..., 0] / 127.5 - 1, [.1, .5, .9]).round(2)}")


if __name__ == "__main__":
    main()
