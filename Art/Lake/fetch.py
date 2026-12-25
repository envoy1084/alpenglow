"""Download swisstopo open data for the Lake Brienz basin into a git-ignored cache.

Sources: Federal Office of Topography swisstopo and, for `mixture`, Federal Office for the Environment FOEN
(both Open Government Data).
"""

import concurrent.futures
import json
import sys
import urllib.parse
import urllib.request
from pathlib import Path

API = "https://data.geo.admin.ch/api/stac/v0.9/collections/"
CACHE = Path(__file__).resolve().parents[2] / "research/scratchpad/geodata"
# West, south, east, north in degrees.
BASIN = (7.80, 46.60, 8.145, 46.832)
SHORE = (7.955, 46.703, 8.005, 46.730)
# The Giessbach falls and their landing.
FALLS = (8.012, 46.728, 8.036, 46.742)
# The houses of Iseltwald, for what grows in their gardens.
VILLAGE = (7.9622, 46.7097, 7.9722, 46.7134)
SETS = {
    "ground": ("ch.swisstopo.swissalti3d", "_2_2056_5728.tif", BASIN),
    "surface": ("ch.swisstopo.swisssurface3d-raster", "_0.5_2056_5728.tif", SHORE),
    "photo": ("ch.swisstopo.swissimage-dop10", "_2_2056.tif", BASIN),
    "ground-fine": ("ch.swisstopo.swissalti3d", "_0.5_2056_5728.tif", SHORE),
    "falls-ground": ("ch.swisstopo.swissalti3d", "_0.5_2056_5728.tif", FALLS),
    "falls-surface": ("ch.swisstopo.swisssurface3d-raster", "_0.5_2056_5728.tif", FALLS),
    "mixture": ("ch.bafu.landesforstinventar-waldmischungsgrad", "_2056.tif", SHORE),
    "village-points": ("ch.swisstopo.swisssurface3d", ".las.zip", VILLAGE),
    "village-photo": ("ch.swisstopo.swissimage-dop10", "_0.1_2056.tif", VILLAGE),
    "bed": ("ch.swisstopo.swissbathy3d", ".esriasciigrid.zip", (7.96, 46.71, 7.97, 46.72)),
}


def items(collection, bounds):
    query = urllib.parse.urlencode({"bbox": ",".join(map(str, bounds)), "limit": 100})
    url = f"{API}{collection}/items?{query}"
    while url:
        with urllib.request.urlopen(url, timeout=60) as reply:
            page = json.load(reply)
        yield from page["features"]
        url = next((link["href"] for link in page.get("links", []) if link["rel"] == "next"), None)


def fetch(target, url):
    if target.exists():
        return 0
    partial = target.with_suffix(".part")
    urllib.request.urlretrieve(url, partial)
    partial.rename(target)
    return target.stat().st_size


def main(names):
    for name in names or SETS:
        collection, suffix, bounds = SETS[name]
        folder = CACHE / name
        folder.mkdir(parents=True, exist_ok=True)
        # The same square is flown again every few years. Keep the newest.
        newest = {}
        for item in items(collection, bounds):
            square = item["id"].split("_")[-1]
            url = next((a["href"] for k, a in item["assets"].items() if k.endswith(suffix)), None)
            if url and (square not in newest or item["id"] > newest[square][0]):
                newest[square] = (item["id"], url)
        with concurrent.futures.ThreadPoolExecutor(8) as pool:
            jobs = [pool.submit(fetch, folder / url.rsplit("/", 1)[1], url) for _, url in newest.values()]
            total = sum(job.result() for job in jobs)
        print(name, len(newest), "tiles", total >> 20, "MB new", flush=True)


if __name__ == "__main__":
    main(sys.argv[1:])
