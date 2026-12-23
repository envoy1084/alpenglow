"""Pack a model's texture sets for the game: colour, and one map with normal XY, roughness and occlusion.

python Art/Models/skins.py FOLDER PREFIX [SIZE]    e.g. ~/Projects/kayak-ue5/assets/kayak/textures T_Kayak_
"""

import re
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
        print(name, side, "metal", round(float(orm[..., 2].mean() / 255), 2), flush=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
