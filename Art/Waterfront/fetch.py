"""Download the CC0 photo textures behind the waterfront's skins from Poly Haven into a git-ignored cache.

python Art/Waterfront/fetch.py
"""

import concurrent.futures
import json
import urllib.request
from pathlib import Path

CACHE = Path(__file__).resolve().parents[2] / "research/scratchpad/polyhaven"
SETS = ["brown_planks_09", "wood_planks_grey", "weathered_brown_planks", "old_planks_02", "worn_planks", "rough_wood",
        "rock_wall_08", "mossy_stone_wall", "concrete_wall_008", "concrete_moss", "grey_roof_01", "rusty_metal_02",
        "rough_linen", "bark_brown_02"]
MAPS = {"Diffuse": "color", "nor_gl": "normal", "arm": "arm"}
AGENT = {"User-Agent": "Mozilla/5.0 texture-fetch"}


def read(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=120).read()


def fetch(name):
    maps = json.loads(read(f"https://api.polyhaven.com/files/{name}"))
    for source, kind in MAPS.items():
        target = CACHE / f"{name}.{kind}.jpg"
        if not target.exists():
            target.write_bytes(read(maps[source]["2k"]["jpg"]["url"]))
    return name


if __name__ == "__main__":
    CACHE.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        for done in pool.map(fetch, SETS):
            print(done, flush=True)
