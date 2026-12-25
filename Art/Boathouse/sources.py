"""Cache only the CC0 textures and glTFs used in the boathouse."""

import json
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
BUILD = HERE.parents[1] / "research/scratchpad/boathouse"
PH = BUILD / "ph"
WOOD = ["rough_wood", "fine_grained_wood", "plywood"]
MODELS = [
    "wooden_stool_01",
    "modified_thermos",
    "wooden_crate_01",
    "wooden_bucket_01",
    "wicker_basket_01",
    "Lantern_01",
    "vintage_radio_transceiver",
    "bench_vice_01",
    "small_oil_can_01",
    "metal_toolbox",
    "handsaw_wood",
    "wooden_hammer_01",
    "vintage_oil_lamp",
    "hanging_industrial_lamp",
]


def fetch(name):
    folder = PH / name
    gltf = folder / (name + ".gltf")
    kinds = {"Diffuse": "diff.jpg", "Rough": "rough.jpg", "nor_gl": "nor.jpg"}
    if name in WOOD and all((folder / file).exists() for file in kinds.values()):
        return
    if gltf.exists():
        model = json.loads(gltf.read_text())
        if all((folder / part["uri"]).exists() for part in model["images"] + model["buffers"]):
            return
    args = ["curl", "-fsSL", "--retry", "3", "-A", "Mozilla/5.0"]
    files = json.loads(subprocess.check_output([*args, "https://api.polyhaven.com/files/" + name]))
    if name in WOOD:
        jobs = {folder / file: files[key]["4k"]["jpg"] for key, file in kinds.items()}
    else:
        model = files["gltf"]["2k"]["gltf"]
        jobs = {folder / file: item for file, item in model["include"].items()}
        jobs[gltf] = model
    for path, item in jobs.items():
        if path.exists():
            continue
        path.parent.mkdir(exist_ok=True, parents=True)
        temp = path.with_suffix(".part")
        subprocess.run([*args, item["url"], "-o", temp], check=True)
        if temp.stat().st_size != item["size"]:
            raise ValueError(f"Incomplete download of {path}")
        temp.replace(path)


if __name__ == "__main__":
    with ThreadPoolExecutor(4) as workers:
        list(workers.map(fetch, WOOD + MODELS))
