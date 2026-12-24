"""Unwrap an animal, paint its texture in rest pose and write the files the game reads.

The upper square of the texture holds the unwrapped skin. The strip under it holds 8 by 2 cells for feathers and fins.
Colour alpha is coverage on thin parts and shine (silver, iridescence) on solid ones.
"""

import json
import struct
import sys
from pathlib import Path

import numpy as np
import xatlas
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Art/Models"))
from skins import compress  # noqa: E402

OUT = ROOT / "Assets/Wildlife"
STRIP = 0.5  # height of the strip over the width of the texture
COLUMNS, ROWS = 8, 2


def cell_uv(cell, u, v):
    """Place inside a strip cell. V runs from the root (0) to the tip (1)."""
    u, v = 0.02 + 0.96 * np.asarray(u, float), 0.01 + 0.98 * np.asarray(v, float)
    column, row = cell % COLUMNS, cell // COLUMNS
    return np.stack([(column + u) / COLUMNS, (1 + (row + 1 - v) / ROWS * STRIP) / (1 + STRIP)], -1)


def unwrap(table, faces, size):
    solid = (table["cell"][:, 0] < 0)[faces[:, 0]]
    skin, cards = faces[solid], faces[~solid]
    chart, pack = xatlas.ChartOptions(), xatlas.PackOptions()
    chart.max_cost = 6.0
    pack.resolution, pack.padding, pack.bilinear = size, max(2, size // 256), True
    atlas = xatlas.Atlas()
    used, dense = np.unique(skin, return_inverse=True)
    # Thin tips on small bills are below the chart packer's area tolerance in metres.
    units = 1000 if "detail" in table else 1
    atlas.add_mesh(table["place"][used] * units, dense.reshape(-1, 3).astype(np.uint32), table["normal"][used])
    atlas.generate(chart, pack)
    source, index, uv = atlas[0]
    if atlas.atlas_count > 1:
        raise SystemExit("The skin did not fit its square.")
    table = {k: np.concatenate([v[used][source], v]) for k, v in table.items()}
    wide = np.array([atlas.width, atlas.height]) / size
    uv = uv * wide / max(wide)
    uvs = np.concatenate([uv * [1, 1 / (1 + STRIP)], table["cell"][len(source):]])
    faces = np.concatenate([index.astype(np.int64), cards + len(source)])
    keep, faces = np.unique(faces, return_inverse=True)
    return {k: v[keep] for k, v in table.items()}, faces.reshape(-1, 3), uvs[keep], len(index)


def raster(uv, faces, size, fields):
    """Fields of the skin at every texel of the square, and which texels it covers."""
    corner = uv[faces] * [size, size * (1 + STRIP)] - 0.5
    low = np.floor(corner.min(1)).astype(int)
    span = (np.ceil(corner.max(1)).astype(int) - low + 1).max(1)
    out = np.zeros((size, size, fields.shape[1]), np.float32)
    seen = np.zeros((size, size), bool)
    a, b, c = corner[:, 0], corner[:, 1], corner[:, 2]
    area = (b[:, 0] - a[:, 0]) * (c[:, 1] - a[:, 1]) - (b[:, 1] - a[:, 1]) * (c[:, 0] - a[:, 0])
    good = np.abs(area) > 1e-9
    edges = [0, 4, 8, 16, 32, 64, 128, 256, 512, 4096]
    for least, most in zip(edges, edges[1:]):
        chosen = np.flatnonzero(good & (span > least) & (span <= most))
        if not len(chosen):
            continue
        side = span[chosen].max()
        grid = np.stack(np.meshgrid(np.arange(side), np.arange(side)), -1).reshape(-1, 2)
        for part in np.array_split(chosen, len(chosen) * side * side // 6_000_000 + 1):
            p = low[part][:, None] + grid[None]
            u = ((b[part, None, 0] - p[..., 0]) * (c[part, None, 1] - p[..., 1])
                 - (b[part, None, 1] - p[..., 1]) * (c[part, None, 0] - p[..., 0])) / area[part, None]
            v = ((c[part, None, 0] - p[..., 0]) * (a[part, None, 1] - p[..., 1])
                 - (c[part, None, 1] - p[..., 1]) * (a[part, None, 0] - p[..., 0])) / area[part, None]
            w = 1 - u - v
            inside = (np.minimum(np.minimum(u, v), w) > -1e-3) & (p >= 0).all(-1) & (p < size).all(-1)
            t, k = np.nonzero(inside)
            f = faces[part[t]]
            value = (fields[f[:, 0]] * u[t, k, None] + fields[f[:, 1]] * v[t, k, None] + fields[f[:, 2]] * w[t, k, None])
            out[p[t, k, 1], p[t, k, 0]] = value
            seen[p[t, k, 1], p[t, k, 0]] = True
    return out, seen


def slopes(height, per_metre):
    """Tangent slopes of a height map in metres. Red leans right, green leans up the map."""
    dy, dx = np.gradient(height * per_metre)
    lean = np.stack([-dx, dy], -1)
    return lean / np.sqrt(1 + (lean**2).sum(-1, keepdims=True))


def octahedral(n):
    n = n / np.maximum(np.abs(n).sum(1, keepdims=True), 1e-9)
    flat = np.where(n[:, 2:3] >= 0, n[:, :2], (1 - np.abs(n[:, 1::-1])) * np.where(n[:, :2] >= 0, 1, -1))
    return np.round(flat * 32767).astype("<i2")


def srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c < 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def build(name, mesh, bones, paint, cells, size=2048, facts=None, layout=unwrap, detail=None):
    """`paint(texels)` returns colour, height, roughness and shine for the skin. `cells` draws one strip cell each."""
    table, faces = mesh.merged()
    if detail is not None:
        table["detail"] = detail
    table, faces, uv, solid = layout(table, faces, size)
    fields = np.concatenate([table["place"], table["normal"], table["coord"][:, :1], np.cos(table["coord"][:, 1:]),
                             np.sin(table["coord"][:, 1:]), table["region"], table["open"]], 1)
    texel, seen = raster(uv, faces[:solid], size, fields)
    at = texel[seen]
    look = paint(dict(place=at[:, :3], normal=at[:, 3:6], along=at[:, 6], round=np.arctan2(at[:, 8], at[:, 7]),
                      region=np.round(at[:, 9]).astype(int)))
    tall = int(size * STRIP)
    color, surface = np.zeros((size + tall, size, 4), np.float32), np.zeros((size + tall, size, 4), np.float32)
    surface[..., :2], surface[..., 2], surface[..., 3] = 0.5, 0.7, 1
    corner = table["place"][faces[:solid]]
    flat = uv[faces[:solid]] * [size, size * (1 + STRIP)]
    real = np.linalg.norm(np.cross(corner[:, 1] - corner[:, 0], corner[:, 2] - corner[:, 0]), axis=1).sum()
    turn = lambda p, q: p[:, 0] * q[:, 1] - p[:, 1] * q[:, 0]
    per_metre = np.sqrt(np.abs(turn(flat[:, 1] - flat[:, 0], flat[:, 2] - flat[:, 0])).sum() / real)
    print(name, "%.0f texels per centimetre" % (per_metre / 100))
    square = np.zeros((size, size, 6), np.float32)
    square[seen] = np.concatenate([look["color"], look["height"][:, None], look["rough"][:, None], look["shine"][:, None]], 1)
    _, near = distance_transform_edt(~seen, return_indices=True)
    square = square[near[0], near[1]]
    color[:size, :, :3], color[:size, :, 3] = square[..., :3], square[..., 5]
    surface[:size, :, :2] = slopes(square[..., 3], per_metre) * 0.5 + 0.5
    surface[:size, :, 2] = square[..., 4]
    surface[:size, :, 3] = texel[near[0], near[1], 10]
    wide, high = size // COLUMNS, tall // ROWS
    u, v = np.meshgrid((np.arange(wide) + 0.5) / wide, 1 - (np.arange(high) + 0.5) / high)
    for index, draw in enumerate(cells):
        tint, cover, height, rough = draw((u - 0.02) / 0.96, (v - 0.01) / 0.98)
        y, x = size + index // COLUMNS * high, index % COLUMNS * wide
        color[y:y + high, x:x + wide] = np.concatenate([tint, np.clip(cover, 0, 1)[..., None]], -1)
        surface[y:y + high, x:x + wide, :2] = slopes(gaussian_filter(height, 0.7), wide) * 0.5 + 0.5
        surface[y:y + high, x:x + wide, 2] = rough
    write(name, table, faces, uv, bones, facts or {})
    pack = lambda a: Image.fromarray(np.round(np.clip(a, 0, 1) * 255).astype(np.uint8), "RGBA")
    colored = np.concatenate([srgb(color[..., :3]), color[..., 3:]], -1)
    compress(pack(colored), OUT / f"{name}.color.ktx", True)
    compress(pack(surface), OUT / f"{name}.surface.ktx", False)
    return pack(colored)


def write(name, table, faces, uv, bones, facts):
    dense = np.zeros(len(uv), [("p", "<f4", 3), ("n", "<i2", 2), ("t", "<f2", 2), ("b", "u1", 4), ("w", "u1", 4),
                               ("e", "u1", 4)])
    dense["p"], dense["n"], dense["t"] = table["place"], octahedral(table["normal"]), uv
    dense["b"] = table["bones"]
    weights = np.round(table["weights"] * 255)
    weights[:, 0] += 255 - weights.sum(1)
    dense["w"] = weights
    if "detail" in table:
        dense["e"] = table["detail"]
        # The smallest eye triangles fall below the chart packer's tolerance. Use polar
        # coordinates of the lid directly, so both eyes always have the same pupil.
        eye = dense["e"][:, 0] == 4
        r, a = table["coord"][eye].T
        dense["t"][eye] = r[:, None] * np.stack([np.cos(a), np.sin(a)], -1)
    else:
        dense["e"][:, 0] = np.round(np.clip(table["thin"][:, 0], 0, 1) * 255)
        dense["e"][:, 1] = np.round(np.clip(table["open"][:, 0], 0, 1) * 255)
    faces = faces.astype("<u4")
    low, high = table["place"].min(0), table["place"].max(0)
    head = json.dumps(dict(vertices=len(dense), indices=faces.size, reach=float(np.linalg.norm(high - low) / 2),
                           bones=[dict(name=n, parent=p, head=[round(float(x), 5) for x in h]) for n, p, h in bones],
                           facts={k: float(v) for k, v in facts.items()})).encode()
    head += b" " * (-(8 + len(head)) % 16)
    OUT.mkdir(parents=True, exist_ok=True)
    with (OUT / f"{name}.animal").open("wb") as sink:
        sink.write(b"ANML" + struct.pack("<I", len(head)) + head + dense.tobytes() + faces.tobytes())
    print(name, len(faces), "triangles", len(dense), "vertices", flush=True)
