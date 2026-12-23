"""Fetch the building materials (Poly Haven, CC0) and pack them as skins.

python Art/Structures/skins.py [NAME ...]
"""

import io
import json
import sys
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Art/Models"))
import skins as pack  # noqa: E402

CACHE = ROOT / "research/scratchpad/materials"
# Skin: Poly Haven texture, size to keep.
SCANS = {
    "Built_Clay": ("roof_09", 2048),
    "Built_Slate": ("roof_slates_03", 2048),
    "Built_Shingle": ("roof_slates_02", 2048),
    "Built_Log": ("weathered_brown_planks", 2048),
    "Built_Board": ("weathered_planks", 2048),
    "Built_GreyBoard": ("wood_planks_grey", 2048),
    "Built_NewBoard": ("wood_planks", 2048),
    "Built_Beam": ("rough_wood", 1024),
    "Built_Plaster": ("painted_plaster_wall", 2048),
    "Built_Rubble": ("castle_wall_slates", 2048),
    "Built_Ashlar": ("rough_block_wall", 2048),
    "Built_Limestone": ("concrete_wall_008", 1024),
    "Built_Asphalt": ("asphalt_02", 1024),
}
# Skin: roughness, relief, for surfaces whose colour comes from the model's tint.
PLAIN = {"Built_Paint": (0.5, 0.05), "Built_Metal": (0.45, 0.04), "Built_Leaf": (0.6, 0.1), "Built_Gloss": (0.12, 0.0), "Built_Window": (0.05, 0.0)}


# Share of a scan to keep, top to bottom, where its edge holds something that must not repeat.
KEEP = {"Built_Slate": (0.069, 0.9895)}


def get(url):
    request = urllib.request.Request(url, headers={"User-Agent": "texture-fetch/1.0"})
    with urllib.request.urlopen(request, timeout=120) as reply:
        return reply.read()


def scan(texture):
    """Colour, OpenGL normal and occlusion-roughness-metal of one texture at 2K."""
    folder = CACHE / texture
    folder.mkdir(parents=True, exist_ok=True)
    maps = {}
    for kind in ("Diffuse", "nor_gl", "arm"):
        file = folder / f"{kind}.jpg"
        if not file.exists():
            listing = json.loads(get(f"https://api.polyhaven.com/files/{texture}"))
            file.write_bytes(get(listing[kind]["2k"]["jpg"]["url"]))
        maps[kind] = Image.open(io.BytesIO(file.read_bytes())).convert("RGB")
    return maps


def even(image):
    """Takes the broad stains out of a scan and stains its grey lichen, so that patches of it can lie side by side."""
    c = (np.asarray(image) / 255.0) ** 2.2
    light = c.mean(2, keepdims=True)
    broad = gaussian_filter(light, (c.shape[0] / 12, c.shape[1] / 12, 0), mode="wrap")
    own = c.reshape(-1, 3).mean(0) / c.mean() * (1.12, 0.98, 0.78)
    c = (0.45 * c + 0.55 * light * own) * (light.mean() / broad) ** 0.85
    return Image.fromarray((np.clip(c, 0, 1) ** (1 / 2.2) * 255).round().astype(np.uint8))


def grain(rng, side, octaves=6):
    """Tiling noise around zero."""
    total = np.zeros((side, side))
    for octave in range(octaves):
        cells = 4 << octave
        coarse = np.pad(rng.standard_normal((cells, cells)), 1, mode="wrap")
        image = Image.fromarray(coarse.astype(np.float32)).resize((side // cells * (cells + 2),) * 2, Image.BICUBIC)
        edge = side // cells
        total += np.asarray(image)[edge : edge + side, edge : edge + side] / 2**octave
    return total / np.abs(total).max()


def main(names):
    pack.OUT.mkdir(parents=True, exist_ok=True)
    for name, (texture, side) in SCANS.items():
        if names and name not in names:
            continue
        top, foot = KEEP.get(name, (0, 1))
        maps = {
            k: v.crop((0, int(top * v.height), v.width, int(foot * v.height))).resize((side, side), Image.LANCZOS)
            for k, v in scan(texture).items()
        }
        if name == "Built_Clay":
            maps["Diffuse"] = even(maps["Diffuse"])
        normal, arm = np.asarray(maps["nor_gl"]), np.asarray(maps["arm"])
        pack.compress(maps["Diffuse"], pack.OUT / f"{name}.color.ktx", True)
        surface = np.dstack([normal[..., :2], arm[..., 1], arm[..., 0]])
        pack.compress(Image.fromarray(surface, "RGBA"), pack.OUT / f"{name}.surface.ktx", False)
        print(name, texture, "mean colour", np.asarray(maps["Diffuse"]).reshape(-1, 3).mean(0).round().tolist())
    rng = np.random.default_rng(1909)
    for name, (roughness, relief) in PLAIN.items():
        if names and name not in names:
            continue
        height = grain(rng, 256)
        slope = [np.roll(height, 1, axis) - np.roll(height, -1, axis) for axis in (1, 0)]
        flat = np.clip(236 + height * 60 * relief * 10, 0, 255)
        surface = np.dstack([127.5 + slope[0] * relief * 2000, 127.5 - slope[1] * relief * 2000,
                             np.full_like(height, roughness * 255) + height * 200 * relief, np.full_like(height, 255)])
        pack.compress(Image.fromarray(np.dstack([flat] * 3).astype(np.uint8)), pack.OUT / f"{name}.color.ktx", True)
        surface = np.clip(surface, 0, 255).astype(np.uint8)
        pack.compress(Image.fromarray(surface, "RGBA"), pack.OUT / f"{name}.surface.ktx", False)
        print(name)


if __name__ == "__main__":
    main(sys.argv[1:])
