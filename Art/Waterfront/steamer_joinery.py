"""Deck fittings and ironwork visible from alongside the steamer."""

import numpy as np

from fittings import arc
from mesh import shift, spin
from steamer_fittings import BRASS, DARK, OAK, RED, WHITE, rivets


def wheel_iron(m, side, axle, z):
    """Float brackets, hinge pins and diagonal stays turn with the wheel."""
    with m.moving("Wheel", side * 5., axle, z):
        for k in range(10):
            with m.at(shift(side * 5, axle, z), spin(-36 * k, "x")):
                for x in (-.95, .95):
                    m.beam("Paint", (x, 0, .83), (x, .94, 1.39), .036, .047, RED)
                    m.tube("Paint", [[x + d, 0, 1.72] for d in (-.055, .055)], .072, 12, RED)
                    m.tube("SteelZinc", [[x + d, 0, 1.72] for d in (-.063, .063)], .034, 12, BRASS)
                    with m.at(shift(x, 0, 1.72), spin(12, "x")):
                        m.box("Paint", 0, .037, 0, .083, .023, .552, RED)
                        for end in (-.22, .22):
                            m.bolt(0, .05, end, .014, skin="SteelZinc")
                for dx in (-1, 1):
                    m.tube("Paint", [[dx * .83, 0, .44], [dx * .95, 0, 1.60]], .019, 7, RED)


def guard(m, side, z):
    """Rolled edges, removable panels and drain slots on the wheel guard."""
    with m.at(shift(6.31 * side, 1.32, z), spin(side * 90)):
        for y in (-.155, .155):
            m.tube("Paint", [[x, y, .041] for x in (-3.05, 3.05)], .026, 10, DARK)
        for x in np.linspace(-3.02, 3.02, 7):
            m.box("Paint", x, 0, .045, .067, .316, .028, RED)
            for y in (-.10, .10):
                m.bolt(x, y, .062, .011, "z", "SteelZinc")
        for x in np.linspace(-2.66, 2.66, 14):
            m.box("Paint", x, -.081, .042, .213, .034, .008, DARK, .004)
        line = np.linspace(-3, 3, 72)
        rivets(m, np.stack([line, np.full_like(line, .105), np.full_like(line, .042)], 1), [0, 0, 1], RED, .011)


def pane(m, centre, wide, high, heading, number):
    """Glazing with one UV square per pane. Its integer U picks the cabin behind the sash."""
    with m.moving("Cabin", 0, 0, 0), m.at(shift(*centre), spin(heading)):
        u = np.array([[0, 0], [1, 0], [1, 1], [0, 1]])
        corners = np.column_stack([(u - .5) * [wide, high], np.zeros(4)])
        m.add("Window", corners, [[0, 0, 1]] * 4, u + [number, 0], [0, 1, 2, 0, 2, 3])


def saloon(m, deck):
    """A pair of glazed doors with brass pulls and the windows either side."""
    with m.at(shift(0, deck, 16.408)):
        m.box("Deck", 0, .1, .14, 1.82, .12, .28, OAK, board=4)
        for side in (-1, 1):
            with m.at(shift(side * .396, 1.15, .036)):
                m.box("Deck", 0, 0, 0, .785, 2.12, .067, OAK, board=1)
                pane(m, (0, .32, .048), .629, 1.226, 0, 2 + side)
                m.box("Deck", 0, -.643, .038, .601, .508, .016, (.54, .27, .12), board=3)
                for x in (-.325, .325):
                    m.box("Deck", x, .32, .052, .054, 1.32, .035, OAK, board=2)
                for y in (-.31, .57, .95):
                    m.box("Deck", 0, y, .052, .64, .042, .035, OAK, board=2)
                m.tube("SteelZinc", [[-.329 * side, y, z] for y, z in
                                      ((-.19, .06), (-.19, .141), (.067, .141), (.067, .06))], .016, 10, BRASS)
            for centre in (1.32, 2.17):
                x = side * centre
                pane(m, (x, 1.41, .027), .726, 1.02, 0, int(centre * 2) + side)
                for dx in (-.38, .38):
                    m.box("Paint", x + dx, 1.41, .043, .058, 1.1, .065, WHITE)
                for y in (.89, 1.65, 1.94):
                    m.box("Paint", x, y, .043, .762, .045, .065, WHITE)
                m.box("Deck", x, .853, .071, .867, .048, .14, OAK, board=6)
            m.tube("Paint", [[side * .86, .09, .05], [side * .86, 2.31, .05]], .046, 12, WHITE)
        m.lathe_at("SteelZinc", (0, 2.23, .121), [(.065, 0), (.103, .024), (.08, .094), (0, .112)], 16, BRASS)


def bridge_trim(m):
    for end, z in ((-1, -3.727), (1, -.373)):
        with m.at(shift(0, 8.95, z), spin(90 - end * 90)):
            for x in (-.95, 0., .95):
                for dx in (-.423, .423):
                    m.box("Paint", x + dx, 0, .018, .053, 1.038, .063, WHITE)
                for y in (-.494, .486):
                    m.box("Paint", x, y, .018, .822, .043, .063, WHITE)
                m.box("Deck", x, -.549, .048, .924, .06, .135, OAK, board=4)
                m.tube("SteelZinc", [[x - .285, .461, .066], [x + .14, -.346, .066]], .011, 8)
                m.tube("Paint", [[x + d, -.341, .078] for d in (-.23, .329)], .014, 8, DARK)
                m.tube("Paint", arc(x - .285, .461, .069, .042, 0, 360, 16), .012, 8, WHITE, closed=True)
    for sign in (-1, 1):
        x = sign * 4.05
        m.tube("Deck", [[x, 8.42, k] for k in (-3.861, 1.452)], .034, 10, OAK)
        for zz in np.linspace(-3.8, 1.4, 8):
            m.box("Paint", x + sign * .017, 7.87, zz, .035, 1.047, .042, WHITE)
            for y in (7.45, 8.31):
                m.bolt(x + sign * .036, y, zz, .011, "x" if sign > 0 else "-x", "SteelZinc")


def stack(m):
    with m.at(shift(0, 7.3, 2.9), spin(4, "x")):
        for x in (-.169, .169):
            m.tube("Paint", [[x, y, .73] for y in (.45, 7.27)], .023, 10, DARK)
            for y in (.68, 2.64, 4.62, 6.95):
                m.tube("Paint", [[x, y, z] for z in (.574, .73)], .022, 8, DARK)
        for y in np.arange(.62, 7.26, .289):
            m.tube("SteelZinc", [[x, y, .73] for x in (-.176, .176)], .014, 8)
        for y in (1.64, 3.44, 5.24, 6.74):
            a = np.linspace(0, np.pi * 2, 56, endpoint=False)
            n = np.stack([np.sin(a), np.zeros_like(a), np.cos(a)], 1)
            rivets(m, n * .655 + [0, y, 0], n, DARK, .013)
