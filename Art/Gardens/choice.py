"""Which kind of plant fits what the lidar and the aerial photograph show of it.

Height, breadth and colour narrow it down. What photographs from the lake show by name is in KNOWN.
"""

import numpy as np

# Trees that a photograph from the lake or the aerial view tells apart: X, Z, how far to look, and the kinds.
KNOWN = [
    (-713, 632, 9, ("WalnutC", "WalnutA")), (-438, 507, 5, ("CopperA",)), (-659, 640, 14, ("CopperB",)), (-966, 708, 12, ("WalnutA", "MapleB")),
    (-896, 556, 6, ("SpruceB",)), (-482, 594, 4, ("CopperB",)), (-896, 730, 4, ("CopperB",)), (-891, 751, 3, ("CopperB",)), (-675, 429, 3, ("CopperB",)),
    (-838, 576, 24, ("GlobeA", "GlobeB")), (-808, 566, 10, ("GlobeA", "GlobeB")), (-330, 465, 45, ("GlobeA", "GlobeB")),
    (-712, 460, 14, ("SpruceB", "SpruceYoung", "YewA")),
]
# The hedges whose kind is seen from the water: X, Z, how far to look, kind.
SEEN = [(-459, 498, 24, "HedgeBeech"), (-925, 618, 14, "HedgeThuja"), (-606, 656, 20, "HedgeBeech"), (-674, 641, 8, "HedgeLaurel")]


# What the survey calls a shrub is a tree from this height on.
TALLEST = 3.6


def known(table, place, height=99.0):
    x, z = place
    for a, b, reach, *what in table:
        if np.hypot(x - a, z - b) < reach:
            return what[0]
    return None


def hedging(found):
    """Thuja is dark and even, cherry laurel dark and broad, hornbeam and beech a fresh green."""
    middle = np.mean(found["line"], 0)
    kind = known(SEEN, middle)
    if kind:
        return kind
    red, green, blue = found["colour"]
    fresh = green - 0.5 * (red + blue)
    turn = (abs(np.sin(middle[0] * 12.9 + middle[1] * 78.2)) * 43758.5) % 1
    if fresh > 0.135:
        return "HedgeBeech"
    if fresh < 0.09:
        return "HedgeThuja" if turn < 0.7 else "HedgeLaurel"
    return ("HedgeThuja", "HedgeBeech", "HedgeLaurel")[int(turn * 3)]


def fits(name, found, sizes):
    """How far the plant must be stretched sideways to be as broad as the crown that was seen."""
    height, radius = sizes[name]
    return found["radius"] * 1.06 / (radius * found["height"] / height)


def best(names, found, sizes, beside, rng, low=0.80):
    """The kind that needs the least stretching. A twin beside its twin costs more than a poor fit."""
    cost = [abs(np.log(np.clip(fits(n, found, sizes), 0.3, 3))) + 0.7 * beside.count(n) + rng.uniform(0, 0.35) for n in names]
    name = names[int(np.argmin(cost))]
    return name, float(np.clip(fits(name, found, sizes), low, 1.26))


def single(found, sizes, beside, rng):
    """A tree that stands by itself."""
    height, radius = found["height"], found["radius"]
    red, green, blue = found["colour"]
    names = known(KNOWN, found["place"])
    if names and not (names[0].startswith("Globe") and not 3.0 < height < 7.5):
        return best(names, found, sizes, beside, rng)
    slim, dark = height / (2 * radius), (red + green + blue) / 3 < 0.27
    if red > green * 1.03 and height < 8:
        return best(("CopperB",), found, sizes, beside, rng)
    if height > 11:
        if slim > 2.1 and dark:
            names = ("SpruceA", "SpruceB", "SpruceC", "LarchA")
        elif slim < 1.15:
            names = ("WalnutA", "WalnutB", "WalnutC", "LimeC", "BeechC", "MapleB")
        else:
            names = ("LimeB", "LimeC", "MapleB", "MapleB", "AshB", "BeechC", "WalnutA")
    elif height > 6.2:
        if slim > 1.9:
            names = ("SpruceYoung", "PearA", "LimeD") if dark else ("PearA", "WhitebeamB", "LimeD", "PearB")
        else:
            names = ("PearA", "PearB", "WalnutD", "WalnutB", "MapleD", "LimeD", "WhitebeamA", "WhitebeamB", "BeechYoung")
    elif slim > 1.7:
        names = ("PearA", "PearB", "WhitebeamD", "TopiaryCone", "SpruceYoung", "LimeD")
    elif dark:
        names = ("AppleA", "AppleB", "PearB", "HazelA", "HazelC") + (("LaurelA",) if height < 4.2 else ())
    else:
        names = ("AppleA", "AppleB", "AppleA", "PearB", "HazelC", "WhitebeamD", "GlobeA", "MapleD")
    return best(names, found, sizes, beside, rng)


def bush(found, sizes, house, rng):
    """Shrubs: flowers and hydrangeas near the walls, laurel and hazel farther out."""
    height = found["height"]
    if height > TALLEST:
        return single(found, sizes, [], rng)
    red, green, _ = found["colour"]
    # Few people keep shears for a ball.
    ball = ("TopiaryBall",) if rng.random() < 0.12 else ()
    if red > green * 1.02 and height < 1.7:
        names = ("HydrangeaA", "HydrangeaC", "HydrangeaA") + (("BorderB",) if height < 1.0 else ())
    elif height > 1.75:
        names = ("LaurelA", "LaurelB", "HazelB", "HazelC", "HazelA")
    elif height > 0.95:
        names = ("HydrangeaA", "HydrangeaB", "HydrangeaC", "HydrangeaD", "LaurelB", *ball) if house < 5 else \
            ("LaurelB", "Thicket", *ball, "HydrangeaB", "HazelB", "LaurelA")
    else:
        names = ("BorderA", "BorderB", "BorderC", "HydrangeaC", "Thicket") if house < 6 else ("Thicket", "BorderC", "BorderA", "LaurelB")
    return best(names, found, sizes, [], rng)
