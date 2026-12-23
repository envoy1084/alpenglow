"""Cache the 2K Poly Haven bark maps named by the local CC0 manifests."""

import json
import os
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

LIBRARY = Path(os.environ.get("KAYAK_ASSETS", Path.home() / "Projects/kayak-assets")) / "Poly Haven/Bark and soil"
CACHE = Path(__file__).resolve().parents[2] / "research/scratchpad/bark"
SCANS = ("pine_bark", "bark_brown_02", "knotted_pine_bark", "bark_brown_01", "bark_willow_02",
         "tree_bark_03", "bark_willow", "moss_wood")


def fetch(name):
    folder = CACHE / name
    folder.mkdir(parents=True, exist_ok=True)
    source = json.loads((LIBRARY / name / "source.json").read_text())
    for file, record in source["files"].items():
        target = folder / file
        if target.exists():
            continue
        url = record["url"].replace("/1k/", "/2k/").replace("_1k.", "_2k.")
        with urllib.request.urlopen(url, timeout=120) as response:
            target.write_bytes(response.read())
    return name


if __name__ == "__main__":
    with ThreadPoolExecutor(3) as pool:
        for name in pool.map(fetch, SCANS):
            print(name, flush=True)
