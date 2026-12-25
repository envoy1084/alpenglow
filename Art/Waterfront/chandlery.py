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
        m.lathe("Paint", [(0, -0.267), (0.05, -0.261), (0.085, -0.221), (0.103, -0.161),
                          (0.103, 0.161), (0.085, 0.221), (0.05, 0.261), (0, 0.267)], steps, CREAM)
        for sign in (-1, 1):
            with m.at(spin(90 - sign * 90, "x")):
                m.lathe("Paint", [(0.091, .211), (0.071, .247), (.037, .271), (0, .271)], steps, NAVY)
                m.tube("Paint", arc(0, .273, 0, .024, -35, 215, 18, "zy"), .013, 9, NAVY)
        if not m.far:
            for angle in np.linspace(0, 2 * np.pi, 16, endpoint=False):
                m.tube("Paint", [[.102 * np.cos(angle), y, .102 * np.sin(angle)] for y in (-.169, .169)],
                       [.003, .003], 6, CREAM)
        end = np.array(anchor) - at
        m.rope([[0, .278, 0], [.022, .278, 0], [.018, .308, 0], [0, .325, 0], end], .006, HEMP_LINE)
        whipping(m, [.002, .322, 0], .012, .028)


def row_fittings(model, groups):
    """The author's hull and its existing gear stay in the Blender export."""
    m = Mesh()
    classic = model == "RowClassic"
    covered = model == "RowLakeCovered"
    name = "Linde" if classic else "Moos" if covered else "Fluh"
    z = 2.405 if classic else 2.084
    height = .254 if classic else .166 if covered else .215
    plaque(m, name, (0, height, z + .006), .405 if classic else .355)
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


def outboard(m, z, y, size=1., tilt=0):
    """Cowling, tilt bracket, leg, anti-ventilation plate and propeller."""
    charcoal = (.026, .031, .038)
    with m.at(shift(0, y, z), spin(tilt, "x"), shift(0, 0, .12)):
        a = np.linspace(0, 2 * np.pi, 13 if m.far else 41)
        section = np.stack([np.cos(a), np.zeros_like(a), np.sin(a)], 1)
        section = np.sign(section) * abs(section) ** .70 * [.95, 0, 1.35]
        def ring(radius, height):
            return (section * radius + [0, height, 0]) * size

        profile = [(0, .055), (.115, .056), (.153, .085), (.169, .155), (.17, .29),
                   (.168, .354), (.147, .428), (.095, .466), (.034, .478), (0, .48)]
        m.grid("Paint", [ring(r, h) for r, h in profile], charcoal, closed=True)
        m.grid("Chrome", [ring(.173, h) for h in (.15, .167)], CREAM, closed=True)
        m.box("Paint", 0, -.215 * size, .02, .108 * size, .627 * size, .17 * size, charcoal, .032)
        m.box("Paint", 0, -.53 * size, .06, .22 * size, .016, .34 * size, charcoal, .007)
        m.box("SteelZinc", 0, .017, -.12, .2 * size, .24, .057, (.37, .38, .4))
        if m.far:
            return
        for sign in (-1, 1):
            x = sign * size * .093
            m.tube("SteelZinc", [[x, .033, -.14], [x, .13, -.23], [x, -.008, -.28]], .019, 10)
            m.bolt(x, .021, -.088, .014, "z", "SteelZinc")
            for h in np.linspace(.23, .33, 6):
                m.tube("Paint", ring(.172, h)[5:16] * [1, 1, sign], .005, 7, (.008, .01, .012))
        with m.at(shift(0, -.617 * size, .052), spin(90, "x")):
            m.lathe("Paint", [(0, -.172), (.048, -.104), (.055, .103), (.04, .195), (0, .204)], 18, charcoal)
            m.box("Paint", 0, -.04, .12, .016, .134, .164, charcoal)
            m.box("Paint", 0, 0, -.075, .065, .13, .115, charcoal, .015)
            for blade in range(3):
                with m.at(shift(0, .151, 0), spin(blade * 120), spin(65, "x")):
                    m.plate("SteelZinc", [(.028, -.018), (.099, -.045), (.139, -.031), (.146, .011),
                                          (.12, .041), (.034, .021)], .009, (.46, .48, .49))
