"""Fittings at arm's length on the hire boats and their moorings."""

import numpy as np

from fittings import HEMP_LINE, arc, coil
from lettering import spot
from mesh import Mesh, shift, spin

CREAM = (0.95, 0.93, 0.86)
NAVY = (0.034, 0.076, 0.16)
BRASS = (1, 0.64, 0.24)


def plaque(m, name, at, wide, turn=0):
    if m.far:
        return
    with m.at(shift(*at), spin(turn)):
        high = wide * 0.234
        m.box("Deck", 0, 0, -0.012, wide, high, 0.026, (0.62, 0.31, 0.12), 0.008, board=1)
        m.sign(spot(name), 0, 0, 0.002, wide - 0.017, high - 0.013)
        for x in (-1, 1):
            m.ball("SteelZinc", x * (wide / 2 - 0.019), 0, 0.002, 0.005, BRASS, 10)


def whipping(m, centre, radius, width, tint=HEMP_LINE):
    """Close turns around the end of a line or a thimble."""
    if m.far:
        return
    t = np.linspace(0, 1, 86)
    ring = np.stack([radius * np.cos(t * 12 * np.pi), width * (t - .5), radius * np.sin(t * 12 * np.pi)], 1)
    m.rope(centre + ring, width / 11, tint, 6)


def fender(m, at, anchor):
    """Ribbed vinyl with a reinforced eye. The lanyard ends on the rail."""
    with m.at(shift(*at)):
        steps = 14 if m.far else 36
        m.lathe("Paint", [(0, -0.246), (0.05, -0.24), (0.085, -0.20), (0.10, -0.14),
                          (0.10, 0.14), (0.085, 0.20), (0.05, 0.24), (0, 0.246)], steps, CREAM)
        for sign in (-1, 1):
            with m.at(spin(90 - sign * 90, "x")):
                m.lathe("Paint", [(0.091, .19), (0.071, .226), (.037, .25), (0, .25)], steps, NAVY)
                m.tube("Paint", arc(0, .252, 0, .024, -35, 215, 18, "zy"), .013, 9, NAVY)
        if not m.far:
            for angle in np.linspace(0, 2 * np.pi, 16, endpoint=False):
                m.tube("Paint", [[.099 * np.cos(angle), y, .099 * np.sin(angle)] for y in (-.148, .148)],
                       [.003, .003], 6, CREAM)
        end = np.array(anchor) - at
        m.rope([[0, .257, 0], [.022, .257, 0], [.018, .287, 0], [0, .304, 0], end], .006, HEMP_LINE)
        whipping(m, [.002, .301, 0], .012, .028)


def row_fittings(model, groups):
    """The owner's hull and its existing gear stay in the Blender export."""
    m = Mesh()
    classic = model == "RowClassic"
    covered = model == "RowLakeCovered"
    name = "Linde" if classic else "Moos" if covered else "Fluh"
    z = 2.405 if classic else 2.084
    plaque(m, name, (0, .29 if classic else .215, z + .006), .405 if classic else .355)
    if not covered:
        floor = .066 if classic else .052
        coil(m, -.13, floor, .97, .137, 7, .006, HEMP_LINE)
        # Three wraps of the spliced tail over the working end.
        with m.at(shift(-.018, floor + .009, .97), spin(90, "x")):
            whipping(m, [0, 0, 0], .007, .038, NAVY)
    for key, pieces in m.groups.items():
        groups.setdefault(key, []).extend(pieces)


def mooring_eye(m, y, wide):
    """An inset valve, stainless backing cup and shackle for the painter."""
    if m.far:
        return
    with m.at(shift(0, y, 0)):
        m.lathe("SteelZinc", [(.08, -.025), (.073, .005), (.059, .012), (.02, .012), (.018, 0)], 32)
        for angle in np.arange(6) * np.pi / 3:
            m.ball("SteelZinc", .051 * np.cos(angle), .012, .051 * np.sin(angle), .0065, BRASS, 8)
        m.lathe_at("Paint", (0, -.012, wide), [(.024, -.02), (.025, 0), (.022, .01), (0, .01)], 18, NAVY)
        m.lathe_at("SteelZinc", (0, -.002, wide), [(.011, 0), (.011, .006), (0, .006)], 12)


def wheel_reel(m):
    """Gill net drum, crank, line guide and a loose tail on its stand."""
    with m.at(shift(-.58, .63, -1.56)):
        for sign in (-1, 1):
            x = sign * .25
            m.beam("SteelZinc", (x, -.58, 0), (x, 0, 0), .04, .06)
            with m.at(shift(x, 0, 0), spin(90, "z")):
                m.lathe("Paint", [(0, -.014), (.226, -.014), (.231, 0), (.226, .014), (0, .014)], 32, NAVY)
        m.tube("SteelZinc", [[x, 0, 0] for x in (-.30, .34)], .031, 18)
        m.tube("Rope", [[x, 0, 0] for x in (-.246, .246)], .14, 32, HEMP_LINE, scale=.06)
        t = np.linspace(0, 1, 760)
        m.rope(np.stack([.47 * (t - .5), .143 * np.cos(76 * np.pi * t), .143 * np.sin(76 * np.pi * t)], 1),
               .0064, HEMP_LINE, 6)
        m.beam("SteelZinc", (.33, 0, 0), (.33, .11, .09), .02, .03)
        m.tube("Deck", [[x, .11, .09] for x in (.33, .43)], .021, 12, (.72, .35, .13))
        m.rope([[.235, .143, 0], [.32, .12, -.34], [.58, .58, -1.77]], .006, HEMP_LINE)
