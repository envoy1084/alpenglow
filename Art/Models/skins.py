"""Pack a model's texture sets for the game: colour, and one map with normal XY, roughness and occlusion.

python Art/Models/skins.py FOLDER PREFIX [SIZE]    e.g. ~/Projects/kayak-ue5/assets/kayak/textures T_Kayak_
"""

import re
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parents[2] / "Assets/Skins"
Image.MAX_IMAGE_PIXELS = None


def compress(image, target, color, fine=False):
    with tempfile.TemporaryDirectory() as folder:
        file = Path(folder) / "map.png"
        image.save(file)
        space = ["--gamma_in=sRGB", "--gamma_out=sRGB"] if color else ["--gamma_in=1", "--gamma_out=1"]
        subprocess.run(["xcrun", "TextureConverter", "--compression_format=ASTC6x6" if color and not fine else
                        "--compression_format=ASTC4x4", "--compression_quality=Normal", "--compressor=ISPC", "--alpha_mode=Preserve", *space,
                        "--wrap_mode=Repeat", f"--output={target}", str(file)], check=True, stdout=subprocess.DEVNULL)


def compress_layers(strip, target, color):
    """A tall strip of square layers becomes `<target>.0.ktx`, `<target>.1.ktx` and so on."""
    for k in range(strip.height // strip.width):
        compress(strip.crop((0, k * strip.width, strip.width, (k + 1) * strip.width)), f"{target}.{k}.ktx", color, True)


def distant(name):
    """Keep the 512 px and smaller levels of the same ASTC chain for the permanent far model."""
    for kind in ("color", "surface"):
        source = (OUT / f"{name}.{kind}.ktx").read_bytes()
        # KTX 1, one compressed square image per level. Preserve the converter's metadata.
        width, height, depth, layers, faces, levels, extra = struct.unpack_from("<7I", source, 36)
        if source[:12] != b"\xabKTX 11\xbb\r\n\x1a\n" or depth or layers or faces != 1:
            raise ValueError(f"Expected a single KTX 1 map for {name}")
        offset = 64 + extra
        header = bytearray(source[:offset])
        while max(width, height) > 512 and levels > 1:
            length, = struct.unpack_from("<I", source, offset)
            offset += 4 + ((length + 3) & ~3)
            width, height = max(1, width // 2), max(1, height // 2)
            levels -= 1
        struct.pack_into("<II", header, 36, width, height)
        struct.pack_into("<I", header, 56, levels)
        (OUT / f"{name}.far.{kind}.ktx").write_bytes(header + source[offset:])


def main(folder, prefix, size="2048"):
    OUT.mkdir(parents=True, exist_ok=True)
    for base in sorted(Path(folder).expanduser().glob(f"{prefix}*_BC*.png")):
        name = re.sub(r"^T_|_BC|\.png$", "", base.name)
        side = 4096 if "Shell" in name else int(size)

        def read(kind, mode="RGB"):
            image = Image.open(base.with_name(base.name.replace("_BC", kind))).convert(mode)
            return image.resize((side, side), Image.LANCZOS)

        compress(read("_BC"), OUT / f"{name}.color.ktx", True)
        normal, orm = np.asarray(read("_N")), np.asarray(read("_ORM"))
        # The sources point green down (DirectX). The game points it up.
        packed = np.dstack([normal[..., 0], 255 - normal[..., 1], orm[..., 1], orm[..., 0]])
        compress(Image.fromarray(packed, "RGBA"), OUT / f"{name}.surface.ktx", False)
        if name.startswith("Boats_"):
            distant(name)
        print(name, side, "metal", round(float(orm[..., 2].mean() / 255), 2), flush=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
