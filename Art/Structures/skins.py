"""Fetch the building materials (Poly Haven, CC0), paint the plain ones and the hedge, and pack them as skins.

python Art/Structures/skins.py [NAME ...]
"""

import io
import json
import struct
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


def hedge(rng, side=1024, leaves=9000):
    """A metre of clipped hedge that tiles: leaves painted from the shade inside to the lit ones on top. Colour and surface."""
    colour, surface = np.zeros((side, side, 3)), np.zeros((side, side, 4))
    colour[:], surface[:] = (0.012, 0.02, 0.008), (0.5, 0.5, 0.9, 0.35)
    for depth in np.linspace(0, 1, leaves):
        long = rng.uniform(0.013, 0.026) * side
        reach = int(long) + 1
        v, u = np.mgrid[-reach : reach + 1, -reach : reach + 1] / long
        turn, tilt = rng.uniform(0, 2 * np.pi), rng.normal(0, 0.3, 2)
        along, across = u * np.cos(turn) + v * np.sin(turn), v * np.cos(turn) - u * np.sin(turn)
        leaf = np.abs(across) < 0.55 * (1 - along**2)
        rows, columns = np.nonzero(leaf)
        across, bend = across[leaf], 0.5 * np.sign(across[leaf])
        at = (rows + rng.integers(side)) % side, (columns + rng.integers(side)) % side
        green = np.array([0.085, 0.17, 0.035]) * rng.uniform(0.7, 1.3) + np.array([0.05, 0.03, 0.0]) * rng.random() ** 3
        colour[at] = green * (0.25 + 0.75 * depth) * (1 + 0.5 * (np.abs(across) < 0.05))[:, None]
        slope = tilt[0] - bend * np.sin(turn), -(tilt[1] + bend * np.cos(turn))
        surface[at] = np.stack([0.5 + 0.35 * slope[0], 0.5 + 0.35 * slope[1], np.full(len(across), 0.55), np.full(len(across), 0.4 + 0.6 * depth)], 1)
    return colour ** (1 / 2.2), np.clip(surface, 0, 1)


def distant(name):
    """Keep the 512 px and smaller levels of the same ASTC chain for the permanent far model."""
    for kind in ("color", "surface"):
        source = (pack.OUT / f"{name}.{kind}.ktx").read_bytes()
        # KTX 1, one compressed square image per level. Preserve the converter's metadata.
        width, height, depth, layers, faces, levels, extra = struct.unpack_from("<7I", source, 36)
        if source[:12] != b"\xabKTX 11\xbb\r\n\x1a\n" or width != height or depth or layers or faces != 1:
            raise ValueError(f"Expected a single square KTX 1 map for {name}")
        offset = 64 + extra
        header = bytearray(source[:offset])
        while width > 512 and levels > 1:
            length, = struct.unpack_from("<I", source, offset)
            offset += 4 + ((length + 3) & ~3)
            width //= 2
            levels -= 1
        struct.pack_into("<II", header, 36, width, width)
        struct.pack_into("<I", header, 56, levels)
        (pack.OUT / f"{name}.far.{kind}.ktx").write_bytes(header + source[offset:])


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
    if not names or "Built_Hedge" in names:
        colour, surface = [(k * 255).round().astype(np.uint8) for k in hedge(rng)]
        pack.compress(Image.fromarray(colour), pack.OUT / "Built_Hedge.color.ktx", True)
        pack.compress(Image.fromarray(surface, "RGBA"), pack.OUT / "Built_Hedge.surface.ktx", False)
        print("Built_Hedge")
    for name in names or [*SCANS, *PLAIN, "Built_Hedge"]:
        distant(name)


if __name__ == "__main__":
    main(sys.argv[1:])
