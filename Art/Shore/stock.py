"""Finish what extract.py took: one family of grey limestone, clean plant cut-outs, and game models at three levels.

python Art/Shore/stock.py [NAME ...]    Writes Assets/Shore/NAME.model, SKIN.color.ktx and SKIN.surface.ktx.
"""

import json
import os
import struct
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Art/Models"))
from skins import compress  # noqa: E402

TAKEN = ROOT / "research/scratchpad/shore"
OUT = ROOT / "Assets/Shore"
LIBRARY = Path(os.environ.get("KAYAK_ASSETS", Path.home() / "Projects/kayak-assets"))
LUMA = np.array([0.2126, 0.7152, 0.0722])
# Helvetic limestone, dry: pale warm grey.
STONE = np.array([1.03, 1.0, 0.925])
STONE_BRIGHTNESS = 0.235
WOOD = {"Trunk", "Snag", "Driftlog", "Branch", "Root", "Tangle"}
LEAFY = {"Fern", "Shrub", "Creeper", "Weed", "Grass"}
GAIN = {"Fern": 0.8, "Shrub": 0.85, "Creeper": 0.75, "Weed": 1.1, "Grass": 1.3, "Trunk": 1.6, "Snag": 0.9,
        "Branch": 1.5, "Root": 0.8, "Tangle": 0.86, "Driftlog": 0.95}


def octahedral(n):
    n = n / np.maximum(np.abs(n).sum(1, keepdims=True), 1e-9)
    flat = np.where(n[:, 2:3] >= 0, n[:, :2], (1 - np.abs(n[:, 1::-1])) * np.where(n[:, :2] >= 0, 1, -1))
    return np.round(flat * 32767).astype("<i2")


def write_model(name, levels, skin):
    """Levels are (points, faces), points as place, normal, UV. Each level becomes one part."""
    vertices, indices, parts, base, start = [], [], [], 0, 0
    for k, (points, faces) in enumerate(levels):
        table = np.empty(len(points), [("p", "<f4", 3), ("n", "<i2", 2), ("t", "<f4", 2)])
        table["p"], table["n"], table["t"] = points[:, :3], octahedral(points[:, 3:6]), points[:, 6:8]
        vertices.append(table)
        indices.append((faces.reshape(-1) + base).astype("<u4"))
        parts.append(dict(name=str(k), skin=skin, tint=[1, 1, 1], origin=[0, 0, 0], start=start, count=faces.size))
        base += len(points)
        start += faces.size
    head = json.dumps(dict(vertices=base, indices=start, parts=parts)).encode()
    head += b" " * (-(8 + len(head)) % 16)
    OUT.mkdir(parents=True, exist_ok=True)
    with open(OUT / f"{name}.model", "wb") as sink:
        sink.write(b"AMDL" + struct.pack("<I", len(head)) + head)
        for block in vertices + indices:
            sink.write(block.tobytes())
    print(name, [len(f) for _, f in levels], flush=True)


def write_skin(name, color, normal, rough, open_, alpha=None):
    """Colour in linear light. Everything 0 to 1."""
    seen = np.round(np.clip(color, 0, 1) ** (1 / 2.2) * 255)
    if alpha is not None:
        seen = np.dstack([seen, alpha * 255])
    compress(Image.fromarray(seen.astype(np.uint8)), OUT / f"{name}.color.ktx", True)
    packed = np.dstack([normal[..., :2], rough, open_])
    compress(Image.fromarray(np.round(np.clip(packed, 0, 1) * 255).astype(np.uint8), "RGBA"),
             OUT / f"{name}.surface.ktx", False)


def spread(color, empty):
    """Carry the edge colour into the unused parts of a map, so distant levels do not pick up black."""
    if not empty.any():
        return color
    near = ndimage.distance_transform_edt(empty, return_distances=False, return_indices=True)
    return color[tuple(near)]


def limestone(color):
    """Grey the stone, keep its grain, and keep moss and lichen green."""
    luma = color @ LUMA
    green = (color[..., 1] - np.maximum(color[..., 0], color[..., 2])) / (luma + 0.02)
    moss = np.clip((ndimage.gaussian_filter(green, 1.2) - 0.05) / 0.22, 0, 1)
    side = len(luma)
    broad = ndimage.gaussian_filter(luma, side / 14, mode="wrap") + 0.01
    even = luma / broad ** 0.62
    even *= STONE_BRIGHTNESS / np.average(even, weights=1.001 - moss)
    chroma = color / (luma[..., None] + 1e-3)
    stone = even[..., None] * (STONE * 0.86 + chroma * 0.14)
    growth = np.clip(luma / max(1e-3, np.average(luma, weights=moss + 1e-4)), 0.2, 2.4)[..., None]
    growth = growth * np.array([0.062, 0.082, 0.020])
    return stone * (1 - moss[..., None]) + growth * moss[..., None]


def relief(luma, strength):
    """A normal map from brightness, for scans that came without one."""
    fine = ndimage.gaussian_filter(luma, 0.8) - ndimage.gaussian_filter(luma, 6)
    dy, dx = np.gradient(fine / (luma.mean() + 0.02))
    return np.dstack([0.5 - dx * strength, 0.5 + dy * strength])


def fetched(name, size, kind):
    """A map of a Poly Haven scan, finer than the library's copy. Kept beside what extract.py took."""
    file = TAKEN / f"{name}_{kind}_{size}.jpg"
    if not file.exists():
        address = f"https://dl.polyhaven.org/file/ph-assets/Models/jpg/{size}/{name}/{file.name}"
        subprocess.run(["curl", "-sfL", "-A", "asset-fetch", "-o", str(file), address], check=True)
    return np.asarray(Image.open(file).convert("RGB"), np.float32) / 255


def skin(name, alpha_file, maps):
    def read(kind):
        if maps and kind != "alpha":
            return fetched(*maps, {"color": "diff", "normal": "nor_gl", "rough": "rough"}[kind])
        file = TAKEN / f"{name}.{kind}.npy"
        return np.load(file).astype(np.float32) / 255 if file.exists() else None

    raw = read("color")
    color = spread(raw ** 2.2, raw.max(-1) < 0.02) if name != "Driftlog" else raw ** 2.2
    luma = color @ LUMA
    normal, rough, alpha = read("normal"), read("rough"), read("alpha")
    if alpha_file:
        alpha = np.asarray(Image.open(LIBRARY / alpha_file).convert("L").resize(luma.shape), np.float32) / 255
        color = spread(raw ** 2.2, alpha < 0.5)
    elif alpha is not None:
        alpha = alpha[..., 0]
        color = spread(raw ** 2.2, alpha < 0.5)
    if normal is None or normal.shape != color.shape:
        normal = relief(luma, 1.1)
    if name in LEAFY or name in WOOD:
        color = color * GAIN[name]
        if name in WOOD:
            # Weathered wood goes silver.
            color = color * 0.45 + (luma * GAIN[name])[..., None] * np.array([1.04, 1.0, 0.92]) * 0.55
    else:
        color = limestone(color)
    even = color @ LUMA
    open_ = np.clip(0.55 + 0.45 * even / (ndimage.gaussian_filter(even, len(even) / 205) + 1e-3), 0.35, 1)
    rough = np.full(luma.shape, 0.82, np.float32) if rough is None else np.clip(rough[..., 0], 0.35, 1)
    write_skin(name, color, normal, rough, open_, alpha)


def main(names):
    stock = json.loads((Path(__file__).parent / "stock.json").read_text())["scans"]
    OUT.mkdir(parents=True, exist_ok=True)
    done = set()
    for name in names or stock:
        scan = stock[name]
        set_ = scan.get("skin", name)
        if set_ not in done:
            skin(set_, scan.get("alpha"), scan.get("maps"))
            done.add(set_)
        if name.startswith("Blades"):
            continue
        pack = np.load(TAKEN / f"{name}.npz")
        write_model(name, [(pack[f"points{k}"], pack[f"faces{k}"]) for k in range(3)], set_)


if __name__ == "__main__":
    main(sys.argv[1:])
