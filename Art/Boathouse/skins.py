"""Pigment and tangent normal with roughness and metal. Mip chains stay compressed on the GPU."""

import json
import subprocess
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image, ImageFilter
from sources import BUILD, HERE, MODELS, PH, WOOD


def compress(name, kind, image, block):
    temp = BUILD / f"{name}.{kind}.png"
    target = BUILD / f"Boathouse_{name}.{kind}.ktx"
    gamma = "sRGB" if kind == "color" else "1"
    image.save(temp, compress_level=1)
    subprocess.run(
        [
            "xcrun",
            "TextureConverter",
            f"--compression_format=ASTC{block}x{block}",
            "--compression_quality=Normal",
            "--compressor=ISPC",
            "--alpha_mode=Preserve",
            f"--gamma_in={gamma}",
            f"--gamma_out={gamma}",
            "--wrap_mode=Repeat",
            f"--output={target}",
            str(temp),
        ],
        check=True,
        stdout=subprocess.DEVNULL,
    )
    temp.unlink()
    print(target.name, target.stat().st_size, flush=True)


def pack(name, diffuse, normal=None, rough=None, metal=0):
    block = 6 if name in WOOD or name == "Journal" else 8
    side = 2048

    def read(path):
        image = Image.open(path).convert("RGB").resize((side, side), Image.Resampling.LANCZOS)
        if name == "modified_thermos":
            # Carry the chipped enamel over the maker's badge in all three maps.
            patch = image.crop((384, 1544, 544, 1800))
            mask = Image.new("L", patch.size)
            mask.paste(255, (14, 10, 146, 246))
            image.paste(patch, (552, 1544), mask.filter(ImageFilter.GaussianBlur(4)))
        return image

    compress(name, "color", read(diffuse), block)
    surface = Image.new("RGBA", (side, side), (128, 128, 128, int(255 * metal)))
    if normal:
        pixels = np.array(surface)
        pixels[:, :, :2] = np.asarray(read(normal))[:, :, :2]
        if rough:
            arm = np.asarray(read(rough))
            pixels[:, :, 2] = arm[:, :, 1]
            if metal:
                pixels[:, :, 3] = arm[:, :, 2]
        surface = Image.fromarray(pixels)
    compress(name, "surface", surface, 8)


def maps(name):
    folder = PH / name
    if name in WOOD:
        return pack(name, folder / "diff.jpg", folder / "nor.jpg", folder / "rough.jpg")
    model = json.loads((folder / (name + ".gltf")).read_text())

    def image(ref):
        if ref:
            return folder / model["images"][model["textures"][ref["index"]]["source"]]["uri"]

    for mat in model["materials"]:
        pbr = mat["pbrMetallicRoughness"]
        color = image(pbr.get("baseColorTexture"))
        if color and not mat["name"].endswith(("_glass", "_flame")):
            pack(
                mat["name"],
                color,
                image(mat.get("normalTexture")),
                image(pbr.get("metallicRoughnessTexture")),
                pbr.get("metallicFactor", 1),
            )


if __name__ == "__main__":
    compress("Bed", "color", Image.open(BUILD / "Bed.png").convert("RGB"), 6)
    with ThreadPoolExecutor(2) as workers:
        list(workers.map(maps, WOOD + MODELS))
    pack("Journal", HERE / "Journal.jpg")
