"""Download the CC0 photo textures behind the waterfront's skins from Poly Haven into a git-ignored cache.

python Art/Waterfront/fetch.py
"""

import concurrent.futures
import json
import urllib.request
from pathlib import Path

CACHE = Path(__file__).resolve().parents[2] / "research/scratchpad/polyhaven"
SETS = ["brown_planks_09", "wood_planks_grey", "weathered_brown_planks", "old_planks_02", "rough_wood",
        "rock_wall_08", "concrete_wall_008", "concrete_moss", "rusty_metal_02",
        "rough_linen", "bark_brown_02"]
MAPS = {"Diffuse": "color", "nor_gl": "normal", "arm": "arm"}
RELIEF = {"brown_planks_09", "wood_planks_grey", "weathered_brown_planks", "old_planks_02", "rock_wall_08"}
AGENT = {"User-Agent": "Mozilla/5.0 texture-fetch"}


def read(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=120).read()


def fetch(name):
    maps = json.loads(read(f"https://api.polyhaven.com/files/{name}"))
    layers = MAPS | {"Displacement": "height"} if name in RELIEF else MAPS
    for source, kind in layers.items():
        target = CACHE / f"{name}.{kind}.jpg"
        if not target.exists():
            target.write_bytes(read(maps[source]["2k"]["jpg"]["url"]))
    return name


if __name__ == "__main__":
    CACHE.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        for done in pool.map(fetch, SETS):
            print(done, flush=True)
