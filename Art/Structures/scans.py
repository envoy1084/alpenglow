"""Keep the same Poly Haven scan for colour, surface shading and geometric relief."""

import io
import json
import urllib.request
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "research/scratchpad/materials"
# Skin: Poly Haven texture, size to keep.
SCANS = {
    "Built_Clay": ("roof_09", 2048),
    "Built_Slate": ("roof_slates_03", 2048),
    "Built_Shingle": ("roof_slates_02", 2048),
    "Built_Log": ("weathered_brown_planks", 4096),
    "Built_Board": ("weathered_planks", 2048),
    "Built_GreyBoard": ("wood_planks_grey", 2048),
    "Built_NewBoard": ("wood_planks", 2048),
    "Built_Beam": ("rough_wood", 2048),
    "Built_Plaster": ("painted_plaster_wall", 2048),
    "Built_Rubble": ("castle_wall_slates", 2048),
    "Built_Ashlar": ("rough_block_wall", 2048),
    "Built_Limestone": ("concrete_wall_008", 2048),
    "Built_Asphalt": ("asphalt_02", 1024),
}


def get(url):
    request = urllib.request.Request(url, headers={"User-Agent": "texture-fetch/1.0"})
    with urllib.request.urlopen(request, timeout=120) as reply:
        return reply.read()


def read(texture, layer, side=2048):
    size = "4k" if side > 2048 else "2k"
    folder = CACHE / texture / size
    folder.mkdir(parents=True, exist_ok=True)
    file = folder / f"{layer}.jpg"
    if not file.exists():
        listing = json.loads(get(f"https://api.polyhaven.com/files/{texture}"))
        image = get(listing[layer][size]["jpg"]["url"])
        file.write_bytes(image)
    return Image.open(io.BytesIO(file.read_bytes())).convert("L" if layer == "Displacement" else "RGB")
