"""Download the houses, railways and roads of the far shore into the git-ignored survey cache.

Source: Federal Office of Topography swisstopo, swissBUILDINGS3D 3.0 and swissTLM3D (Open Government Data).
"""

import concurrent.futures
import json
import sys
import urllib.parse
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Lake"))
import fetch as lake

CACHE = lake.CACHE
# West, south, east, north in degrees.
VALLEY = (7.855, 46.675, 8.10, 46.80)
IDENTIFY = "https://api3.geo.admin.ch/rest/services/api/MapServer/identify?"
# West, south, east, north in LV95 kilometres.
SQUARES = (2632, 1170, 2653, 1184)
LAYERS = {
    "rails": "ch.swisstopo.swisstlm3d-eisenbahnnetz",
    "roads": "ch.swisstopo.swisstlm3d-strassen",
}


def buildings():
    folder = CACHE / "buildings"
    folder.mkdir(parents=True, exist_ok=True)
    newest = {}
    for item in lake.items("ch.swisstopo.swissbuildings3d_3_0", VALLEY):
        sheet = item["id"].split("_")[-1]
        url = next((a["href"] for k, a in item["assets"].items() if k.endswith(".citygml.zip")), None)
        if url and (sheet not in newest or item["id"] > newest[sheet][0]):
            newest[sheet] = (item["id"], url)
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        jobs = [pool.submit(lake.fetch, folder / url.rsplit("/", 1)[1], url) for _, url in newest.values()]
        total = sum(job.result() for job in jobs)
    print("buildings", len(newest), "sheets", total >> 20, "MB new", flush=True)


def square(layer, east, north):
    """Every feature that touches one square kilometre. The service hands out 50 at a time."""
    box = f"{east * 1000},{north * 1000},{east * 1000 + 1000},{north * 1000 + 1000}"
    found = []
    while True:
        query = dict(
            geometryType="esriGeometryEnvelope", geometry=box, tolerance=0, layers=f"all:{layer}", sr=2056,
            imageDisplay="1000,1000,96", mapExtent=box, geometryFormat="geojson", limit=50, offset=len(found),
        )
        with urllib.request.urlopen(IDENTIFY + urllib.parse.urlencode(query), timeout=60) as reply:
            page = json.load(reply)["results"]
        found += page
        if len(page) < 50:
            return found


def lines(name):
    target = CACHE / f"{name}.json"
    if target.exists():
        return
    west, south, east, north = SQUARES
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        jobs = [
            pool.submit(square, LAYERS[name], e, n) for e in range(west, east) for n in range(south, north)
        ]
        features = {f["featureId"]: f for job in jobs for f in job.result()}
    target.write_text(json.dumps(list(features.values())))
    print(name, len(features), "features", flush=True)


if __name__ == "__main__":
    buildings()
    for layer in LAYERS:
        lines(layer)
