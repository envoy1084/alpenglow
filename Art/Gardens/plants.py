"""Model what people plant in Iseltwald: fruit trees, walnuts, clipped hedges, shrubs and beds.

Each kind has four levels of detail in the format of Art/Forest/foliage.py. Sizes are true: a hedge is modelled in lengths
of LENGTH metres that join end to end, and `KINDS` gives the height each kind was modelled at.
"""

import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Forest"))
from broadleaf import broadleaf  # noqa: E402
from foliage import (ALDER_BARK, APPLE, ASH, ASH_BARK, BEECH, BEECH_BARK, HAZEL_BARK, LAUREL, MAPLE, MAPLE_BARK,  # noqa: E402
                     THUJA)
from beds import bed, border, hydrangea  # noqa: E402
from clipped import LENGTH, bush, hedge, topiary  # noqa: E402

# Trees that also have pictures for the distance, in the order of `Forest.gardenTrees`.
TREES = {
    # Half standards of apple: a short stem, then a crown as wide as it is high.
    "AppleA": lambda l: broadleaf(211, l, 5.2, APPLE, ALDER_BARK, 0.28, 2.5, spray=0.38, size=0.62, step=0.26, skirt=0.80, stout=1.7, garden=True),
    "AppleB": lambda l: broadleaf(212, l, 4.4, APPLE, ALDER_BARK, 0.32, 2.4, spray=0.38, size=0.58, step=0.24, skirt=0.85, stout=1.9, lean=0.5, garden=True),
    # Pears grow taller than wide.
    "PearA": lambda l: broadleaf(213, l, 7.4, APPLE, ALDER_BARK, 0.20, 2.1, spray=0.40, size=0.68, step=0.30, skirt=0.62, stout=1.4, garden=True),
    "PearB": lambda l: broadleaf(214, l, 6.0, APPLE, ALDER_BARK, 0.24, 2.2, spray=0.40, size=0.64, step=0.28, skirt=0.70, stout=1.5, lean=-0.4, garden=True),
    # Walnut leaves are like those of the ash with larger leaflets. The crown is a wide dome on a pale, short trunk.
    "WalnutA": lambda l: broadleaf(221, l, 15.0, ASH, ASH_BARK, 0.17, 5.6, spray=0.86, size=1.35, step=0.42, skirt=0.75, stout=1.7, garden=True),
    "WalnutB": lambda l: broadleaf(222, l, 12.5, ASH, ASH_BARK, 0.15, 5.2, spray=0.84, size=1.25, step=0.40, skirt=0.80, stout=1.8, lean=0.9, garden=True),
    "WalnutC": lambda l: broadleaf(223, l, 17.0, ASH, ASH_BARK, 0.20, 6.0, spray=0.88, size=1.45, step=0.45, skirt=0.70, stout=1.6, garden=True),
    "WalnutD": lambda l: broadleaf(224, l, 10.0, ASH, ASH_BARK, 0.18, 4.1, spray=0.80, size=1.10, step=0.36, skirt=0.80, stout=1.7, lean=-0.6, garden=True),
    # Maples kept to a dense crown on a bare stem line the promenade and the square.
    "GlobeA": lambda l: broadleaf(231, l, 5.8, MAPLE, MAPLE_BARK, 0.36, 1.60, spray=0.40, size=0.64, step=0.25, skirt=0.95, dense=1.45, stout=1.5, garden=True),
    "GlobeB": lambda l: broadleaf(232, l, 5.0, MAPLE, MAPLE_BARK, 0.40, 1.50, spray=0.38, size=0.60, step=0.23, skirt=1.0, dense=1.45, stout=1.6, garden=True),
    "CopperA": lambda l: broadleaf(241, l, 16.0, BEECH, BEECH_BARK, 0.06, 5.8, spray=0.62, size=1.35, step=0.42, skirt=0.85, stout=1.5, garden=True),
    "CopperB": lambda l: broadleaf(245, l, 4.0, BEECH, BEECH_BARK, 0.10, 1.5, spray=0.36, size=0.52, step=0.20, skirt=0.95, dense=1.5, garden=True),
}
# These keep a mesh at every distance, in the order of `Forest.gardenPlants`.
PLANTS = {
    "HedgeBeechLowA": lambda l: hedge(311, l, BEECH, BEECH_BARK, 1.2, 0.74, 0.76),
    "HedgeBeechLowB": lambda l: hedge(312, l, BEECH, BEECH_BARK, 1.2, 0.74, 0.76, ragged=1.7),
    "HedgeBeechTallA": lambda l: hedge(313, l, BEECH, BEECH_BARK, 2.2, 1.00, 0.86),
    "HedgeBeechTallB": lambda l: hedge(314, l, BEECH, BEECH_BARK, 2.2, 1.00, 0.86, ragged=1.6),
    "HedgeThujaLowA": lambda l: hedge(321, l, THUJA, HAZEL_BARK, 1.2, 0.72, 0.74),
    "HedgeThujaLowB": lambda l: hedge(322, l, THUJA, HAZEL_BARK, 1.2, 0.72, 0.74, ragged=1.5),
    "HedgeThujaTallA": lambda l: hedge(323, l, THUJA, HAZEL_BARK, 2.2, 0.98, 0.86),
    "HedgeThujaTallB": lambda l: hedge(324, l, THUJA, HAZEL_BARK, 2.2, 0.98, 0.86, ragged=1.5),
    "HedgeLaurelLowA": lambda l: hedge(331, l, LAUREL, HAZEL_BARK, 1.2, 0.80, 0.80, ragged=1.3),
    "HedgeLaurelLowB": lambda l: hedge(332, l, LAUREL, HAZEL_BARK, 1.2, 0.80, 0.80, ragged=2.0),
    "HedgeLaurelTallA": lambda l: hedge(333, l, LAUREL, HAZEL_BARK, 2.2, 1.10, 0.92, ragged=1.3),
    "HedgeLaurelTallB": lambda l: hedge(334, l, LAUREL, HAZEL_BARK, 2.2, 1.10, 0.92, ragged=2.0),
    "LaurelA": lambda l: bush(341, l, LAUREL, HAZEL_BARK, 2.2, 1.15, 0.95),
    "LaurelB": lambda l: bush(342, l, LAUREL, HAZEL_BARK, 1.7, 1.05, 0.90),
    "TopiaryBall": lambda l: topiary(351, l, THUJA, HAZEL_BARK, 1.3, 0.66),
    "TopiaryCone": lambda l: topiary(352, l, THUJA, HAZEL_BARK, 2.6, 0.62, cone=True),
    "HydrangeaA": lambda l: hydrangea(361, l, 1.35, 0.85, 0),
    "HydrangeaB": lambda l: hydrangea(362, l, 1.25, 0.90, 1),
    "HydrangeaC": lambda l: hydrangea(363, l, 1.10, 0.75, 0),
    "HydrangeaD": lambda l: hydrangea(364, l, 1.20, 0.80, 2),
    "BedSalad": lambda l: bed(371, l, "salad"),
    "BedBeans": lambda l: bed(372, l, "beans"),
    "BedCabbage": lambda l: bed(373, l, "cabbage"),
    "BedMixed": lambda l: bed(374, l, "mixed"),
    "BorderA": lambda l: border(381, l, (0, 1, 3)),
    "BorderB": lambda l: border(382, l, (2, 3, 1)),
    "BorderC": lambda l: border(383, l, (0, 2)),
}
KINDS = TREES | PLANTS


def grow(name):
    crown = None
    for level in range(4):
        mesh, height, clump = KINDS[name](level)
        crown = mesh.finish(f"{name}{level}.tree", height, clump, crown)


if __name__ == "__main__":
    with ProcessPoolExecutor(max_workers=4) as pool:
        list(pool.map(grow, sys.argv[1:] or KINDS))
    print("hedges come in lengths of", LENGTH, "m")
