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
# Skin: roughness, relief, for surfaces whose colour comes from the model's tint.
PLAIN = {"Built_Paint": (0.5, 0.05), "Built_Metal": (0.45, 0.04), "Built_Leaf": (0.6, 0.1), "Built_Gloss": (0.12, 0.0), "Built_Window": (0.05, 0.0)}


# Share of a scan to keep, top to bottom, where its edge holds something that must not repeat.
KEEP = {"Built_Slate": (0.069, 0.9895)}


def get(url):
    request = urllib.request.Request(url, headers={"User-Agent": "texture-fetch/1.0"})
    with urllib.request.urlopen(request, timeout=120) as reply:
        return reply.read()


def scan(texture, side):
    """Colour, OpenGL normal and occlusion-roughness-metal from one scan."""
    size = "4k" if side > 2048 else "2k"
    folder = CACHE / texture / size
    folder.mkdir(parents=True, exist_ok=True)
    maps = {}
    for kind in ("Diffuse", "nor_gl", "arm"):
        file = folder / f"{kind}.jpg"
        if not file.exists():
            listing = json.loads(get(f"https://api.polyhaven.com/files/{texture}"))
            file.write_bytes(get(listing[kind][size]["jpg"]["url"]))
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


def finish(name, roughness, relief, rng):
    """Paint bridges fine pores but picks up the grain underneath. Galvanising dulls in patches."""
    side = {"Built_Paint": 2048, "Built_Metal": 2048, "Built_Gloss": 1024, "Built_Leaf": 512}.get(name, 256)
    broad = grain(rng, side)
    pits = rng.standard_normal((side, side))
    height = broad + 0.055 * pits
    wear = np.zeros_like(broad)
    if name == "Built_Paint":
        wood = scan("rough_wood", side)
        fibres = np.asarray(wood["Diffuse"].convert("L").rotate(90), dtype=float) / 255
        relief_map = np.asarray(wood["arm"].rotate(90))[:, :, 0] / 255
        wear = np.clip(1.8 * (1 - relief_map) - 0.24 + 0.25 * broad, 0, 1)
        height += 0.65 * (fibres - fibres.mean()) - 0.8 * wear
    elif name == "Built_Metal":
        spangle = gaussian_filter(pits, 2.3, mode="wrap")
        wear = np.clip(1.3 * broad + spangle - 0.34, 0, 1)
        height += spangle * 0.6 - wear * 0.3
    elif name == "Built_Leaf":
        v, u = np.mgrid[-1:1:complex(side), -1:1:complex(side)]
        rays = 6 * np.arctan2(v, u) + broad * 0.2
        veins = np.exp(-24 * np.sin(rays) ** 2)
        height += 0.68 * veins + 0.42 * np.sin(16 * np.hypot(v, u) + broad)
    slope = [np.roll(height, 1, axis) - np.roll(height, -1, axis) for axis in (1, 0)]
    base = 233 + height * relief * 680
    colour = base[..., None] - wear[..., None] * [36, 48, 62]
    surface = np.dstack([127.5 + slope[0] * relief * 1750, 127.5 - slope[1] * relief * 1750,
                         roughness * 255 + height * 235 * relief + wear * 95, 255 - wear * 80])
    return [Image.fromarray(np.clip(k, 0, 255).astype(np.uint8)) for k in (colour, surface)]


def end_grain(side=2048):
    """Eccentric growth rings and radial checks in a sawn log end."""
    rng = np.random.default_rng(83)
    v, u = np.mgrid[-1:1:complex(side), -1:1:complex(side)]
    u, v = u - 0.24, v + 0.18
    angle = np.arctan2(v, u)
    r = np.hypot(u * 0.88, v) + 0.031 * grain(rng, side) + 0.003 * np.sin(angle * 11)
    rings = (0.5 + 0.5 * np.cos(r * 158 + 1.8 * np.sin(r * 10))) ** 4
    pores = grain(rng, side, 9) + 0.14 * rng.normal(size=r.shape)
    split = np.zeros_like(r)
    for radial in rng.uniform(-np.pi, np.pi, 13):
        width = rng.uniform(0.001, 0.006)
        offset = np.abs(angle - radial + pores * 0.006 + 0.022 * np.sin(17 * r))
        split += np.clip((r - rng.uniform(0.35, 1.18)) * 7, 0, 1) * np.clip(2 - offset / width, 0, 1)
    height = 0.08 * pores - 0.28 * rings - 0.85 * split
    dy, dx = np.gradient(height)
    colour = (1.0 + 0.19 * pores - 0.22 * rings - 0.64 * split)[..., None] * [166, 133, 100]
    surface = np.dstack([128 - dx * 210, 128 + dy * 210, 185 - 55 * height, 255 - 175 * split])
    return [Image.fromarray(np.clip(k, 0, 255).astype(np.uint8)) for k in (colour, surface)]


def main(names):
    pack.OUT.mkdir(parents=True, exist_ok=True)
    for name, (texture, side) in SCANS.items():
        if names and name not in names:
            continue
        top, foot = KEEP.get(name, (0, 1))
        maps = {
            k: v.crop((0, int(top * v.height), v.width, int(foot * v.height))).resize((side, side), Image.LANCZOS)
            for k, v in scan(texture, side).items()
        }
        if name == "Built_Clay":
            maps["Diffuse"] = even(maps["Diffuse"])
        normal, arm = np.asarray(maps["nor_gl"]), np.asarray(maps["arm"])
        pack.compress(maps["Diffuse"], pack.OUT / f"{name}.color.ktx", True)
        surface = np.dstack([normal[..., :2], arm[..., 1], arm[..., 0]])
        pack.compress(Image.fromarray(surface, "RGBA"), pack.OUT / f"{name}.surface.ktx", False)
        print(name, texture, "mean colour", np.asarray(maps["Diffuse"]).reshape(-1, 3).mean(0).round().tolist())
    for index, (name, (roughness, relief)) in enumerate(PLAIN.items()):
        rng = np.random.default_rng(1909 + index)
        if names and name not in names:
            continue
        colour, surface = finish(name, roughness, relief, rng)
        pack.compress(colour, pack.OUT / f"{name}.color.ktx", True)
        pack.compress(surface, pack.OUT / f"{name}.surface.ktx", False)
        print(name)
    if not names or "Built_Hedge" in names:
        colour, surface = [(k * 255).round().astype(np.uint8) for k in hedge(np.random.default_rng(1915))]
        pack.compress(Image.fromarray(colour), pack.OUT / "Built_Hedge.color.ktx", True)
        pack.compress(Image.fromarray(surface, "RGBA"), pack.OUT / "Built_Hedge.surface.ktx", False)
        print("Built_Hedge")
    if not names or "Built_End" in names:
        colour, surface = end_grain()
        pack.compress(colour, pack.OUT / "Built_End.color.ktx", True)
        pack.compress(surface, pack.OUT / "Built_End.surface.ktx", False)
    for name in names or [*SCANS, *PLAIN, "Built_Hedge", "Built_End"]:
        distant(name)


if __name__ == "__main__":
    main(sys.argv[1:])
