"""Where needles stand and where leaves do, from the forest mix rate of the national forest inventory.

Reads the 10 m survey of the FOEN and WSL that Art/Lake/fetch.py brings, and gives the tall trees of
Assets/Forest/Plants.bin the kinds that grow at each place. Places and heights stay. It can run again on its own result.
Also writes Assets/Forest/Mixture.png for the woods too far for single trees: share of conifers, 12 m a texel.
"""

import sys
from pathlib import Path

import numpy as np
import rasterio
from PIL import Image
from scipy import ndimage

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Lake"))
import survey  # noqa: E402

from grow import KINDS, OUT  # noqa: E402

FIR = ("Spruce", "Fir", "Larch")
BROAD = ("Beech", "Maple", "Lime", "Ash")
# Texels and metres of the picture. It is as wide as the basin.
SIZE, SPACING = 2048, 12.0
# Metres from the lake within which the survey took water for needles.
SHORE = 25.0


def conifers():
    """Share of conifers, 0 to 1, on the grid of the picture. Places without wood take after the nearest wood."""
    file = next((survey.CACHE / "mixture").glob("*.tif"))
    bounds = survey.square(SIZE, SPACING)
    with rasterio.open(file) as data:
        window = rasterio.windows.from_bounds(*bounds, data.transform)
        leaves = data.read(1, window=window, out_shape=(SIZE, SIZE), resampling=rasterio.enums.Resampling.nearest)
    ground = survey.tiles("ground", SIZE, SPACING)[0] - survey.LEVEL
    land = ndimage.distance_transform_edt(~(ground < 0.3)) * SPACING
    known = (leaves >= 0) & (land > SHORE)
    nearest = ndimage.distance_transform_edt(~known, return_distances=False, return_indices=True)
    return 1 - leaves[tuple(nearest)].astype(np.float32) / 100


def pick(chance, choices):
    """One of the kinds for each number from 0 to 1."""
    names, weights = zip(*choices.items())
    ends = np.cumsum(weights) / np.sum(weights)
    kinds = list(KINDS)
    return np.array([kinds.index(name) for name in names])[np.searchsorted(ends[:-1], chance)]


def sorted_out(plants, share):
    """The same trees with needles where the survey has them. `share` is what `conifers` gives."""
    names = list(KINDS)
    own = np.array([next((i for i, kin in enumerate((FIR, BROAD)) if name.startswith(kin)), 2) for name in names]
                   + [2] * (256 - len(names)))
    x, y, z = plants["place"].T
    cell = lambda v: np.clip((v / SPACING + SIZE / 2).astype(int), 0, SIZE - 1)
    # Three numbers that stay with the place of a tree.
    chance = [np.modf(np.abs(np.sin(x * a + z * b) * 43758.5453))[0] for a, b in ((12.99, 78.23), (39.35, 11.14), (73.16, 52.24))]
    wants = chance[0] < share[cell(z), cell(x)]
    tall = (plants["height"] > 9) & (own[plants["kind"]] < 2)
    high = np.clip((y - 380) / 450, 0, 1)
    fir = np.where(chance[1] < 0.23 * high, pick(chance[2], {"LarchA": 3, "LarchB": 3, "LarchC": 2, "LarchD": 2}),
                   np.where(chance[1] > 0.84 - 0.26 * high, pick(chance[2], {"FirA": 3, "FirB": 3, "FirC": 2, "FirD": 2}),
                            pick(chance[2], {"SpruceA": 3, "SpruceB": 3, "SpruceC": 2})))
    # Kinds gather in groups, limes and maples low on the slope and beeches everywhere.
    drift = 0.5 + 0.3 * np.sin(x / 61 + np.sin(z / 83) * 2) + 0.2 * np.sin(z / 37 + x / 140)
    broad = np.where(chance[1] < 0.2 + 0.45 * drift,
                     np.where(chance[1] * 7 % 1 < 0.54 - 0.43 * high,
                              pick(chance[2], {"LimeA": 3, "LimeB": 3, "LimeC": 2, "LimeD": 1}),
                              pick(chance[2], {"MapleA": 3, "MapleB": 2, "MapleC": 1, "MapleD": 1})),
                     pick(chance[2], {"BeechA": 3, "BeechB": 3, "BeechC": 2}))
    out = plants.copy()
    out["kind"] = np.where(tall & wants & (own[plants["kind"]] == 1), fir,
                           np.where(tall & ~wants & (own[plants["kind"]] == 0), broad, plants["kind"]))
    return out


def main():
    from plant import RECORD

    share = conifers()
    Image.fromarray(np.round(np.clip(share, 0, 1) * 255).astype(np.uint8)).save(OUT / "Mixture.png")
    plants = np.fromfile(OUT / "Plants.bin", RECORD)
    out = sorted_out(plants, share)
    out.tofile(OUT / "Plants.bin")
    print("Plants.bin", int((out["kind"] != plants["kind"]).sum()), "of", len(plants), "changed their kind")


if __name__ == "__main__":
    main()
