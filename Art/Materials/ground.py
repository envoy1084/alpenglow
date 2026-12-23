"""Pack scanned ground (Poly Haven, CC0) into one colour strip and one relief strip.

Relief holds slope X, slope Y, height and roughness. Layer order matches `Matter` in Shaders/Terrain.metal.
"""

import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image

LIBRARY = Path(os.environ.get("KAYAK_ASSETS", Path.home() / "Projects/kayak-assets")) / "Poly Haven"
OUT = Path(__file__).resolve().parents[2] / "Assets/Ground"
LAYERS = ["Bark and soil/forest_leaves_03", "Bark and soil/forrest_ground_01", "Cliffs/rocks_ground_01",
          "Cliffs/rock_boulder_dry"]
SIZE = 1024


def read(folder, name, mode):
    file = next(p for p in (LIBRARY / folder).iterdir() if p.stem.lower() == name.lower())
    return np.asarray(Image.open(file).convert(mode).resize((SIZE, SIZE), Image.LANCZOS))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    colors, reliefs = [], []
    for folder in LAYERS:
        colors.append(read(folder, "Diffuse", "RGB"))
        normal = read(folder, "nor_gl", "RGB")
        height = np.asarray(Image.open(LIBRARY / folder / "Displacement.jpg").convert("L").resize((SIZE, SIZE)), float)
        low, high = np.percentile(height, [1, 99])
        height = np.clip((height - low) / max(1, high - low) * 255, 0, 255).astype(np.uint8)
        reliefs.append(np.dstack([normal[..., :2], height, read(folder, "arm", "RGB")[..., 1]]))
    Image.fromarray(np.vstack(colors)).save(OUT / "Ground.png")
    Image.fromarray(np.vstack(reliefs), "RGBA").save(OUT / "GroundRelief.png")
    print("ground", len(LAYERS), "layers")


if __name__ == "__main__":
    sys.exit(main())
