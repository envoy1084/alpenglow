"""Six log irradiances per texel. Light maps have constant chromaticities, applied at runtime."""

import numpy as np
from scipy.ndimage import gaussian_filter
from sources import BUILD


def pack():
    layers = []
    for name in ["table", "boat", "wall", "bench", "open", "shut"]:
        values = np.load(BUILD / (name + ".npy"))
        # Work in log space to keep isolated bright paths out of deep shade.
        codes = np.log2(1 + np.maximum(0, values) * 2048) / 16
        filtered = gaussian_filter(codes, 0.77)
        layers.append(np.clip(np.rint(filtered * 255), 0, 255).astype("u1"))
    with (BUILD / "Boathouse.light").open("wb") as file:
        for maps in [layers[:4], layers[4:]]:
            np.stack(maps, axis=2).tofile(file)


if __name__ == "__main__":
    pack()
