"""Grow the trees of the shore as game meshes, at four levels of detail each.

Trees stand on Y = 0 at their true size and are scaled to the measured height of each real tree.
"""

import sys
from concurrent.futures import ProcessPoolExecutor

from broadleaf import broadleaf
from foliage import (ALDER, ALDER_BARK, ASH, ASH_BARK, BEECH, BEECH_BARK, FIR, HAZEL, HAZEL_BARK, LARCH,
                     LIME, MAPLE, MAPLE_BARK, OUT, SPRUCE_BARK, WHITEBEAM, WILLOW, WILLOW_BARK, YEW)
from spruce import conifer

# In the order of `Forest.kinds` in Game/World/Shore/Forest.swift.
KINDS = {
    "SpruceA": lambda l: conifer(11, l, 31, 0.08, 4.8),
    "SpruceB": lambda l: conifer(12, l, 26, 0.03, 4.6),
    "SpruceC": lambda l: conifer(13, l, 34, 0.22, 4.2),
    "SpruceYoung": lambda l: conifer(14, l, 8, 0.02, 1.7),
    "BeechA": lambda l: broadleaf(21, l, 24, BEECH, BEECH_BARK, 0.14, 5.6),
    "BeechB": lambda l: broadleaf(22, l, 27, BEECH, BEECH_BARK, 0.24, 5.0),
    "BeechC": lambda l: broadleaf(23, l, 19, BEECH, BEECH_BARK, 0.02, 5.2, skirt=0.80),
    "BeechYoung": lambda l: broadleaf(24, l, 7, BEECH, BEECH_BARK, 0.04, 2.0, spray=0.42, size=0.60, step=0.30, skirt=0.6),
    "MapleA": lambda l: broadleaf(31, l, 22, MAPLE, MAPLE_BARK, 0.12, 5.6, spray=0.60, size=1.45),
    "MapleB": lambda l: broadleaf(32, l, 17, MAPLE, MAPLE_BARK, 0.02, 4.8, spray=0.58, size=1.25, skirt=0.75),
    "AshA": lambda l: broadleaf(51, l, 25, ASH, ASH_BARK, 0.18, 5.2, spray=0.72, size=1.20, dense=1.2),
    "AshB": lambda l: broadleaf(52, l, 18, ASH, ASH_BARK, 0.04, 4.6, spray=0.68, size=1.10, skirt=0.65, dense=1.2),
    "HazelA": lambda l: broadleaf(41, l, 5.2, HAZEL, HAZEL_BARK, 0.0, 2.6, 7, spray=0.40, size=0.55, step=0.30, skirt=0.8),
    "HazelB": lambda l: broadleaf(42, l, 3.6, HAZEL, HAZEL_BARK, 0.0, 2.2, 6, spray=0.36, size=0.42, step=0.26, skirt=0.9),
    "Overhang": lambda l: broadleaf(43, l, 4.6, BEECH, BEECH_BARK, 0.0, 2.3, 5, spray=0.40, size=0.52, step=0.28, lean=3.6,
                                    skirt=0.8),
    "Thicket": lambda l: broadleaf(44, l, 1.7, HAZEL, HAZEL_BARK, 0.0, 1.7, 8, spray=0.30, size=0.30, step=0.20, skirt=1.0),
    "FirA": lambda l: conifer(61, l, 31, 0.21, 4.5, FIR),
    "FirB": lambda l: conifer(62, l, 29, 0.08, 4.7, FIR),
    "FirC": lambda l: conifer(63, l, 35, 0.34, 4.3, FIR),
    "FirD": lambda l: conifer(64, l, 22, 0.17, 3.8, FIR),
    "LarchA": lambda l: conifer(71, l, 24, 0.05, 4.6, LARCH),
    "LarchB": lambda l: conifer(72, l, 23, 0.17, 3.8, LARCH),
    "LarchC": lambda l: conifer(73, l, 29, 0.28, 4.6, LARCH),
    "LarchD": lambda l: conifer(74, l, 18, 0.06, 3.7, LARCH),
    "MapleC": lambda l: broadleaf(33, l, 18, MAPLE, MAPLE_BARK, 0.24, 6.2, spray=0.57, size=1.32),
    "MapleD": lambda l: broadleaf(34, l, 13, MAPLE, MAPLE_BARK, 0.12, 4.8, spray=0.53, size=1.10),
    "AshC": lambda l: broadleaf(53, l, 21, ASH, ASH_BARK, 0.30, 5.4, spray=0.68, size=1.3),
    "AshD": lambda l: broadleaf(54, l, 16, ASH, ASH_BARK, 0.21, 4.2, spray=0.64, size=1.08),
    "HazelC": lambda l: broadleaf(45, l, 4, HAZEL, HAZEL_BARK, 0.03, 2.5, 6, spray=0.36, size=0.47, step=0.24),
    "WillowA": lambda l: broadleaf(81, l, 11, WILLOW, WILLOW_BARK, 0.10, 4.0, 3, spray=0.47, size=0.85, lean=2.2),
    "WillowB": lambda l: broadleaf(82, l, 8, WILLOW, WILLOW_BARK, 0.06, 3.6, 4, spray=0.42, size=0.79, lean=2.8),
    "WillowC": lambda l: broadleaf(83, l, 13, WILLOW, WILLOW_BARK, 0.14, 4.8, 2, spray=0.45, size=0.9, lean=1.2),
    "WillowD": lambda l: broadleaf(84, l, 6, WILLOW, WILLOW_BARK, 0.08, 2.7, 3, spray=0.40, size=0.60, lean=2.0),
    "AlderA": lambda l: broadleaf(91, l, 14, ALDER, ALDER_BARK, 0.18, 3.9, 1, size=0.94),
    "AlderB": lambda l: broadleaf(92, l, 10, ALDER, ALDER_BARK, 0.12, 3.4, 3, size=0.81, lean=1.3),
    "AlderC": lambda l: broadleaf(93, l, 18, ALDER, ALDER_BARK, 0.22, 4.8, size=1.1),
    "AlderD": lambda l: broadleaf(94, l, 8, ALDER, ALDER_BARK, 0.08, 2.8, 2, size=0.7, lean=1.0),
    "SnagA": lambda l: conifer(101, l, 26, 0.16, 3.4, dead=True),
    "SnagB": lambda l: conifer(102, l, 18, 0.09, 2.8, dead=True),
    "LimeA": lambda l: broadleaf(111, l, 26, LIME, MAPLE_BARK, 0.17, 5.4, size=1.31, spray=0.57),
    "LimeB": lambda l: broadleaf(112, l, 22, LIME, MAPLE_BARK, 0.08, 4.8, size=1.16, spray=0.55, skirt=0.72),
    "LimeC": lambda l: broadleaf(113, l, 17, LIME, MAPLE_BARK, 0.07, 4.1, 2, size=1.09, lean=1.0),
    "LimeD": lambda l: broadleaf(114, l, 14, LIME, MAPLE_BARK, 0.14, 3.4, size=0.96, spray=0.47),
    "WhitebeamA": lambda l: broadleaf(121, l, 11, WHITEBEAM, BEECH_BARK, 0.26, 2.9, size=0.84),
    "WhitebeamB": lambda l: broadleaf(122, l, 8, WHITEBEAM, BEECH_BARK, 0.08, 2.2, 2, size=0.67),
    "WhitebeamC": lambda l: broadleaf(123, l, 13, WHITEBEAM, BEECH_BARK, 0.14, 3.1, size=0.91),
    "WhitebeamD": lambda l: broadleaf(124, l, 6, WHITEBEAM, BEECH_BARK, 0.02, 1.7, 2, size=0.52),
    "YewA": lambda l: broadleaf(131, l, 12, YEW, SPRUCE_BARK, 0.14, 3.8, 2, size=0.88, spray=0.44),
    "YewB": lambda l: broadleaf(132, l, 7, YEW, SPRUCE_BARK, 0.02, 2.8, 3, size=0.64, spray=0.37),
    "YewC": lambda l: broadleaf(133, l, 9, YEW, SPRUCE_BARK, 0.08, 3.1, 2, size=0.76, spray=0.41),
    "YewD": lambda l: broadleaf(134, l, 4, YEW, SPRUCE_BARK, 0.02, 1.8, 4, size=0.49, spray=0.36),
}


def grow(name):
    crown = None
    for level in range(4):
        mesh, height, clump = KINDS[name](level)
        crown = mesh.finish(f"{name}{level}.tree", height, clump, crown)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    with ProcessPoolExecutor(max_workers=4) as pool:
        list(pool.map(grow, sys.argv[1:] or KINDS))
