"""Grow the trees of the shore as game meshes, at four levels of detail each.

Trees stand on Y = 0 at their true size and are scaled to the measured height of each real tree.
"""

import sys
from concurrent.futures import ProcessPoolExecutor

from broadleaf import broadleaf
from foliage import ASH, BEECH, BEECH_BARK, HAZEL, MAPLE, MAPLE_BARK, OUT
from spruce import spruce

# In the order of `Forest.kinds` in Game/World/Forest.swift.
KINDS = {
    "SpruceA": lambda l: spruce(11, l, 31, 0.08, 4.8),
    "SpruceB": lambda l: spruce(12, l, 26, 0.03, 4.6),
    "SpruceC": lambda l: spruce(13, l, 34, 0.22, 4.2),
    "SpruceYoung": lambda l: spruce(14, l, 8, 0.02, 1.7),
    "BeechA": lambda l: broadleaf(21, l, 24, BEECH, BEECH_BARK, 0.14, 5.6),
    "BeechB": lambda l: broadleaf(22, l, 27, BEECH, BEECH_BARK, 0.24, 5.0),
    "BeechC": lambda l: broadleaf(23, l, 19, BEECH, BEECH_BARK, 0.02, 5.2, skirt=0.80),
    "BeechYoung": lambda l: broadleaf(24, l, 7, BEECH, BEECH_BARK, 0.04, 2.0, spray=0.42, size=0.60, step=0.30, skirt=0.6),
    "MapleA": lambda l: broadleaf(31, l, 22, MAPLE, MAPLE_BARK, 0.12, 5.6, spray=0.60, size=1.45),
    "MapleB": lambda l: broadleaf(32, l, 17, MAPLE, MAPLE_BARK, 0.02, 4.8, spray=0.58, size=1.25, skirt=0.75),
    "AshA": lambda l: broadleaf(51, l, 25, ASH, MAPLE_BARK, 0.18, 5.2, spray=0.72, size=1.20, dense=1.2),
    "AshB": lambda l: broadleaf(52, l, 18, ASH, MAPLE_BARK, 0.04, 4.6, spray=0.68, size=1.10, skirt=0.65, dense=1.2),
    "HazelA": lambda l: broadleaf(41, l, 5.2, HAZEL, BEECH_BARK, 0.0, 2.6, 7, spray=0.40, size=0.55, step=0.30, skirt=0.8),
    "HazelB": lambda l: broadleaf(42, l, 3.6, HAZEL, BEECH_BARK, 0.0, 2.2, 6, spray=0.36, size=0.42, step=0.26, skirt=0.9),
    "Overhang": lambda l: broadleaf(43, l, 4.6, BEECH, BEECH_BARK, 0.0, 2.3, 5, spray=0.40, size=0.52, step=0.28, lean=3.6,
                                    skirt=0.8),
    "Thicket": lambda l: broadleaf(44, l, 1.7, HAZEL, BEECH_BARK, 0.0, 1.7, 8, spray=0.30, size=0.30, step=0.20, skirt=1.0),
}


def grow(name):
    bright = None
    # The level of whole sprays sets how light the crown is, and the others follow it.
    for level in (1, 0, 2, 3):
        mesh, height, clump = KINDS[name](level)
        share = mesh.finish(f"{name}{level}.tree", height, clump, bright, 0.8 if level == 0 else 0.55)
        bright = bright or share


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    with ProcessPoolExecutor() as pool:
        list(pool.map(grow, sys.argv[1:] or KINDS))
