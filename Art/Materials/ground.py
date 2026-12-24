"""Pack scanned ground (Poly Haven, CC0) into one colour strip and one relief strip.

Relief holds slope X, slope Y, height and roughness. Layer order matches `Matter` in Shaders/Terrain.metal.
"""

import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Models"))
from skins import compress_layers  # noqa: E402

LIBRARY = Path(os.environ.get("KAYAK_ASSETS", Path.home() / "Projects/kayak-assets")) / "Poly Haven"
OUT = Path(__file__).resolve().parents[2] / "Assets/Ground"
# Scan, how much of its own hue it keeps, and its mean brightness in linear light. One valley, one light grey rock.
LAYERS = [("Bark and soil/leaves_forest_ground", 0.42, 0.045), ("Bark and soil/forrest_ground_01", 1.0, 0.14),
          ("Beds/ganges_river_pebbles", 0.28, 0.125), ("Cliffs/rock_boulder_dry", 0.22, 0.215),
          ("Cliffs/rocks_ground_01", 0.35, 0.145), ("Bark and soil/forest_ground_04", 0.7, 0.055),
          ("Cliffs/rocky_trail", 0.6, 0.17), ("Cliffs/rock_face_03", 0.12, 0.19), ("Cliffs/mossy_rock", 0.8, 0.11),
          ("Bark and soil/forest_leaves_03", 0.9, 0.045)]
SIZE = 1024


def read(folder, name, mode):
    file = next(p for p in (LIBRARY / folder).iterdir() if p.stem.lower() == name.lower())
    return np.asarray(Image.open(file).convert(mode).resize((SIZE, SIZE), Image.LANCZOS))


# Joints of the limestone here are this much darker than its faces, between the 5th and the 95th percentile.
SPREAD = 6.0
STONE = {2, 3, 4, 7}


def tone(image, keep, brightness, stone):
    linear = (image / 255.0) ** 2.2
    luma = linear @ np.array([0.2126, 0.7152, 0.0722])
    # Weathered limestone is grey. Soil and litter lean to brown.
    hue = np.array([1.0, 1.0, 0.965] if stone else [1.03, 1.0, 0.925])
    if stone:
        low, high = np.percentile(luma, [5, 95])
        power = max(1.0, np.log(SPREAD) / np.log(high / max(low, 1e-4)))
        spread = (luma / luma.mean()) ** (power - 1)
        linear, luma = linear * spread[..., None], luma * spread
    grey = luma[..., None] * hue
    toned = (grey + (linear - grey) * keep) * brightness / luma.mean()
    return np.round(np.clip(toned, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    colors, reliefs = [], []
    for index, (folder, keep, brightness) in enumerate(LAYERS):
        colors.append(tone(read(folder, "Diffuse", "RGB"), keep, brightness, index in STONE))
        normal = read(folder, "nor_gl", "RGB")
        height = np.asarray(Image.open(LIBRARY / folder / "Displacement.jpg").convert("L").resize((SIZE, SIZE)), float)
        low, high = np.percentile(height, [1, 99])
        height = np.clip((height - low) / max(1, high - low) * 255, 0, 255).astype(np.uint8)
        reliefs.append(np.dstack([normal[..., :2], height, read(folder, "arm", "RGB")[..., 1]]))
    compress_layers(Image.fromarray(np.vstack(colors)), OUT / "Ground", True)
    compress_layers(Image.fromarray(np.vstack(reliefs), "RGBA"), OUT / "GroundRelief", False)
    print("ground", len(LAYERS), "layers")


if __name__ == "__main__":
    sys.exit(main())
