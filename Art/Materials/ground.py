"""Pack the bank's CC0 scans, in the order of Matter in Shaders/Ground.h.

Colour and relief are separate Metal arrays. Each slice in an array must have the same size.
The last relief slice has no matching colour. It holds fine slopes and cavity for every material.
"""

import io
import subprocess
import sys
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Art/Models"))
from skins import compress  # noqa: E402

CACHE = ROOT / "research/scratchpad/shore"
OUT = ROOT / "Assets/Ground"
# Scan, share of its own hue, and mean brightness in linear light.
LAYERS = [("leaves_forest_ground", .42, .045), ("forrest_ground_01", 1., .14),
          ("ganges_river_pebbles", .28, .125), ("rock_face_04", .22, .215),
          ("Rock051", .24, .145), ("forest_ground_04", .7, .055),
          ("rocky_trail", .6, .17), ("Rock030", .12, .19), ("mossy_rock", .8, .11),
          ("forest_leaves_03", .9, .045)]
STONE = {2, 3, 4, 7}
LUMA = np.array([.2126, .7152, .0722], np.float32)


def fetch(file, url):
    if not file.exists():
        temp = file.with_suffix(".part")
        subprocess.run(["curl", "-fsSL", "--retry", "3", "-A", "asset-fetch", "-o", temp, url], check=True)
        temp.replace(file)
    return file


def maps(name):
    def read(source, mode="RGB"):
        with Image.open(source) as image:
            if image.size != (2048, 2048):
                raise ValueError(f"{name}: expected a 2K map, got {image.size}")
            return np.asarray(image.convert(mode))

    if name.startswith("Rock"):
        archive = fetch(CACHE / f"{name}.zip", f"https://ambientcg.com/get?file={name}_2K-JPG.zip")
        with zipfile.ZipFile(archive) as files:
            def channel(key, mode="RGB"):
                return read(io.BytesIO(files.read(f"{name}_2K-JPG_{key}.jpg")), mode)

            return channel("Color"), channel("NormalGL"), channel("Displacement", "L"), channel("Roughness", "L")

    def picture(key, mode="RGB"):
        file = CACHE / f"{name}_{key}_2k.jpg"
        url = f"https://dl.polyhaven.org/file/ph-assets/Textures/jpg/2k/{name}/{file.name}"
        return read(fetch(file, url), mode)

    return picture("diff"), picture("nor_gl"), picture("disp", "L"), picture("arm")[..., 1]


def tone(image, keep, brightness, stone):
    linear = (image.astype(np.float32) / 255) ** 2.2
    luma = linear @ LUMA
    hue = np.array([1., 1., .965] if stone else [1.03, 1., .925], np.float32)
    if stone:
        # Shadows in the joints lose contrast after filtering and blending on the bank.
        low, high = np.percentile(luma, [5, 95])
        power = max(1., np.log(14.) / np.log(high / max(low, 1e-4)))
        spread = (luma / luma.mean()) ** np.float32(power - 1)
        linear *= spread[..., None]
        luma *= spread
    grey = luma[..., None] * hue
    toned = (grey + (linear - grey) * keep) * brightness / luma.mean()
    return np.round(np.clip(toned, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)


def grain(normal, height):
    # Keep only pits and mineral grains. Broad slopes would repeat every 40 cm.
    slope = normal[..., :2].astype(np.float32)
    slope -= ndimage.gaussian_filter(slope, (9, 9, 0), mode="wrap")
    pits = height - ndimage.gaussian_filter(height, 9, mode="wrap")
    packed = np.dstack([127.5 + slope, 127.5 + pits * 4])
    return np.clip(packed, 0, 255).astype(np.uint8)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    CACHE.mkdir(parents=True, exist_ok=True)
    for index, (name, keep, brightness) in enumerate(LAYERS):
        image, normal, height, rough = maps(name)
        color = tone(image, keep, brightness, index in STONE)
        low, high = np.percentile(height, [1, 99])
        height = np.clip((height.astype(np.float32) - float(low)) * (255 / float(high - low)), 0, 255)
        relief = np.dstack([normal[..., :2], height.astype(np.uint8), rough])
        compress(Image.fromarray(color), OUT / f"Ground.{index}.ktx", True, True)
        compress(Image.fromarray(relief), OUT / f"GroundRelief.{index}.ktx", False)
        if name == "Rock051":
            compress(Image.fromarray(grain(normal, height)), OUT / f"GroundRelief.{len(LAYERS)}.ktx", False)
        lo, hi = np.percentile((color.astype(np.float32) / 255) ** 2.2 @ LUMA, [5, 95])
        print(name, color.shape[:2], "linear p95/p5", round(hi / lo, 2), flush=True)


if __name__ == "__main__":
    main()
