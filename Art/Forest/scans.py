"""Cache the source 2K bark scans from Poly Haven. See SOURCES.md for licences and authors."""

import urllib.request
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
from pathlib import Path

from PIL import Image

CACHE = Path(__file__).resolve().parents[2] / "research/scratchpad/bark"
SCANS = ("pine_bark", "bark_brown_02", "knotted_pine_bark", "bark_brown_01", "bark_willow_02",
         "tree_bark_03", "bark_willow", "moss_wood")
MAPS = {"Diffuse": "diff", "arm": "arm", "nor_gl": "nor_gl", "Displacement": "disp"}
ROOT = "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/2k"


def fetch(name):
    folder = CACHE / name
    folder.mkdir(parents=True, exist_ok=True)
    for file, layer in MAPS.items():
        target = folder / f"{file}.jpg"
        if target.exists():
            continue
        url = f"{ROOT}/{name}/{name}_{layer}_2k.jpg"
        with urllib.request.urlopen(url, timeout=120) as response:
            source = response.read()
        # A failed transfer must never become the cached material for the next bake.
        with Image.open(BytesIO(source)) as image:
            image.load()
        target.write_bytes(source)
    return name


if __name__ == "__main__":
    with ThreadPoolExecutor(3) as pool:
        for name in pool.map(fetch, SCANS):
            print(name, flush=True)
