"""Steamer landing stages. The ship lies along X in front of Z = 0, the land is at +Z."""

import numpy as np

from fittings import RUST, ZINC, arc, bench, bollard, lifebuoy, railing, sag
from jetties import planks
from lettering import spot
from mesh import shift, spin
from quays import coping, face
from roofs import boarded, gable

WHITE, GREEN, DARK = (0.95, 0.95, 0.93), (0.16, 0.30, 0.20), (0.05, 0.06, 0.07)


def fender_pile(m, x, z, top, r=0.17):
    """A steel tube driven in front of the quay, white on top, with a hardwood rubbing strip towards the ship."""
    m.tube(ZINC, [[x, -6, z], [x, top - 0.55, z]], r, 20, (0.6, 0.62, 0.62), scale=0.6)
    m.tube("Paint", [[x, top - 0.55, z], [x, top, z]], r + 0.004, 20, WHITE)
    m.lathe_at("Paint", (x, top, z), [(r + 0.02, -0.02), (r + 0.02, 0.02), (r + 0.02, 0.02), (r * 0.7, 0.07), (0, 0.09)], 20, WHITE)
    m.box("Pile", x, (top - 1.0) / 2, z - r - 0.05, 0.16, top - 0.2, 0.1, (0.6, 0.6, 0.6))
    if not m.far:
        for y in np.linspace(0.18, top - 0.73, 4):
            m.lathe_at(ZINC, (x, y, z), [(r, 0), (r + 0.009, 0.002), (r + 0.009, 0.064), (r, 0.069)], 32)
            m.box(RUST, x, y + 0.033, z - r - 0.101, 0.167, 0.071, 0.012)
            for offset in (-0.044, 0.044):
                m.bolt(x + offset, y + 0.033, z - r - 0.106, 0.012, "-z", skin=ZINC)
        for h in (0.08, 0.29):
            m.lathe_at("Paint", (x, top - h, z), [(r + 0.003, 0), (r + 0.011, 0.004), (r + 0.011, 0.031),
                       (r + 0.003, 0.033)], 32, GREEN)
    m.solid(x, 0, z, 2 * r + 0.1, 2 * top, 2 * r + 0.2)


def gangway(m, x, y, z, turn=0):
    """An aluminium boarding bridge on two wheels, 3.6 by 1.3 m, waiting on the quay."""
    with m.at(shift(x, y, z), spin(turn)):
        for side in (-0.62, 0.62):
            m.box(ZINC, side, 0.22, 0, 0.05, 0.14, 3.6, bevel=0.004)
            railing(m, (side, 0.29, -1.7), (side, 0.29, 1.7), 0.95, 1.1, rails=(0.48,), radius=0.019)
        m.box(ZINC, 0, 0.27, 0, 1.2, 0.02, 3.6, (0.75, 0.75, 0.75))
        if not m.far:
            for k in range(12):
                m.box(ZINC, 0, 0.287, -1.62 + k * 0.295, 1.16, 0.014, 0.03)
        for side in (-0.5, 0.5):
            with m.at(shift(side, 0.13, 0.7), spin(90, "z")):
                m.lathe("Rust", [(0.03, -0.04), (0.10, -0.04), (0.13, -0.03), (0.13, 0.03), (0.10, 0.04), (0.03, 0.04)], 18, DARK)


def station_sign(m, name, x, y, z, high=2.6, wide=1.9):
    """Name board on two posts, readable from the ship and from the land."""
    for side in (-1, 1):
        m.tube(ZINC, [[x + side * wide * 0.44, y, z], [x + side * wide * 0.44, y + high + 0.45, z]], 0.032, 12)
    m.box("Paint", x, y + high + 0.2, z, wide + 0.04, wide * 0.1875 + 0.04, 0.05, (0.05, 0.12, 0.3), 0.004)
    for turn in (0, 180):
        with m.at(shift(x, y + high + 0.2, z), spin(turn)):
            m.sign(spot(name), 0, 0, 0.0265, wide, wide * 0.1875)


def timetable(m, x, y, z, turn=0):
    """A glazed case with the summer timetable and a map of the shore path."""
    with m.at(shift(x, y, z), spin(turn)):
        for side in (-0.82, 0.82):
            m.tube(ZINC, [[side, 0, 0], [side, 2.05, 0]], 0.03, 12)
        m.box("Paint", 0, 1.42, 0, 1.58, 1.16, 0.07, (0.07, 0.10, 0.13), 0.008)
        m.sign(spot("timetable"), -0.38, 1.42, 0.0365, 0.72, 1.03)
        m.sign(spot("map"), 0.38, 1.62, 0.0365, 0.72, 0.535)
        m.sign(spot("bathing"), 0.38, 1.12, 0.0365, 0.6, 0.27)
        m.box("Paint", 0, 2.03, 0.02, 1.68, 0.03, 0.16, (0.07, 0.10, 0.13))


def shelter(m, wide=5.4, deep=2.7):
    """An open timber waiting shelter with a tiled roof. The open side looks along -Z."""
    half, eave, ridge = deep / 2, 2.35, 3.15
    timber = (0.95, 0.72, 0.5)
    with m.at(spin(90)):
        for z in np.linspace(-wide / 2 + 0.1, wide / 2 - 0.1, 4):
            for x in (-half + 0.1, half - 0.1):
                m.box("Timber", x, eave / 2, z, 0.14, eave, 0.14, timber)
                m.box("Concrete", x, 0.03, z, 0.26, 0.12, 0.26)
            m.box("Timber", 0, eave - 0.05, z, deep, 0.16, 0.12, timber)
            m.beam("Timber", (0, eave, z), (0, ridge - 0.14, z), 0.12, 0.12, timber)
            for side in (-1, 1):
                m.beam("Timber", (half - 0.1, eave - 0.75, z), (half - 0.65, eave - 0.1, z), 0.09, 0.09, timber)
        for x in (-half + 0.1, half - 0.1):
            m.box("Timber", x, eave + 0.03, 0, 0.14, 0.16, wide + 0.3, timber)
        gable(m, half, eave, ridge, -wide / 2, wide / 2, over=0.5)
        # Boards to breast height at the ends and to the plate at the back.
        warm = (1.0, 0.82, 0.62)
        boarded(m, (-half + 0.05, -wide / 2), (-half + 0.05, wide / 2), 0.12, eave - 0.02, tint=warm)
        boarded(m, (half - 0.2, -wide / 2 + 0.04), (-half, -wide / 2 + 0.04), 0.12, 1.15, tint=warm)
        boarded(m, (-half, wide / 2 - 0.04), (half - 0.2, wide / 2 - 0.04), 0.12, 1.15, tint=warm)
    m.box("Deck", 0, 0.46, half - 0.42, wide - 0.4, 0.045, 0.42, (0.95, 0.75, 0.55), board=2)
    for x in np.linspace(-wide / 2 + 0.5, wide / 2 - 0.5, 4):
        m.box("Timber", x, 0.22, half - 0.42, 0.08, 0.44, 0.36, timber)
    with m.at(shift(0, 1.62, half - 0.17), spin(180)):
        m.box("Paint", 0, 0, 0, 0.76, 1.08, 0.02, (0.5, 0.5, 0.48))
        m.sign(spot("timetable"), 0, 0, 0.012, 0.72, 1.03)


def lamp(m, x, y, z, high=4.2):
    m.lathe_at("Paint", (x, y, z), [(0.13, 0), (0.13, 0.25), (0.13, 0.25), (0.07, 0.34), (0.05, 0.6), (0.038, high)], 16, GREEN)
    m.lathe_at("Paint", (x, y + high, z), [(0.04, 0), (0.11, 0.05), (0.14, 0.1)], 16, GREEN)
    m.lathe_at("Paint", (x, y + high + 0.1, z), [(0.12, 0), (0.16, 0.2), (0.15, 0.3)], 16, (0.9, 0.9, 0.85))
    m.lathe_at("Paint", (x, y + high + 0.38, z), [(0.24, 0), (0.22, 0.03), (0.10, 0.10), (0.03, 0.14), (0, 0.18)], 16, GREEN)


def iseltwald(m):
    """The landing stage in front of the Strandhotel: 22.7 m of quay, three gangways, a shelter and a name board."""
    top, half = 1.78, 11.35
    face(m, -half, half, top - 0.35, -7)
    for side in (-1, 1):
        with m.at(shift(side * half, 0, 3.1), spin(side * -90)):
            face(m, -3.1, 3.1, top - 0.3, -5)
    m.box("Concrete", 0, top - 0.16, 2.1, 2 * half, 0.32, 4.5, bevel=0.02)
    coping(m, -half, half, top + 0.02, 0.6)
    for x in np.linspace(-half + 0.4, half - 0.4, 7):
        fender_pile(m, x, -0.42, top + 1.35)
    # Rails with two boarding gaps closed by chains.
    gaps = [(-4.9, -2.9), (2.9, 4.9)]
    for a, b in ((-half + 0.2, gaps[0][0]), (gaps[0][1], gaps[1][0]), (gaps[1][1], half - 0.2)):
        railing(m, (a, top, 0.45), (b, top, 0.45), 1.08, 1.6, rails=(0.28, 0.54, 0.8))
    for a, b in gaps:
        for level in (0.55, 1.0):
            m.rope(sag((a, top + level, 0.45), (b, top + level, 0.45), 0.09), 0.008, (0.75, 0.12, 0.08))
    for side in (-half + 0.2, half - 0.2):
        railing(m, (side, top, 0.45), (side, top, 4.2), 1.08, 1.6, rails=(0.28, 0.54, 0.8))
    gangway(m, -6.7, top, 2.0, 8)
    gangway(m, -8.5, top, 2.05, 6)
    gangway(m, 7.6, top, 2.1, -5)
    for x in (-10.2, 0.0, 10.2):
        bollard(m, x, top, 0.95)
    station_sign(m, "iseltwald", 0.2, top, 1.3)
    with m.at(shift(1.0, top, 6.2)):
        shelter(m)
    m.box("Concrete", 1.0, top - 0.1, 6.0, 6.2, 0.2, 3.6)
    timetable(m, -3.4, top, 4.1, 180)
    lamp(m, -5.4, top, 4.0)
    lamp(m, 9.6, top, 3.9)
    m.tube(ZINC, [[5.6, top, 1.2], [5.6, top + 1.6, 1.2]], 0.03, 10)
    with m.at(shift(5.6, top + 1.25, 1.15), spin(180)):
        lifebuoy(m, 0, 0, 0.06)
    with m.at(shift(-9.8, top, 5.6), spin(0)):
        bench(m)
    # At the east end the roadbed drops into the lake behind the landing. Return the retaining
    # wall under the verge, following the bend until the bank rises above the coping.
    with m.at(shift(half - 0.14, 0, 5.79), spin(-9)):
        face(m, 0, 4.22, top - 0.22)
        coping(m, 0, 4.22, top - 0.06, 0.81)
        with m.at(shift(4.22, 0, 1.1), spin(-90)):
            face(m, -1.1, 1.1, top - 0.22)
            coping(m, -1.1, 1.1, top - 0.06)
    m.box("Concrete", half - 0.5, top - 0.17, 5.12, 1.0, 0.29, 1.65, bevel=0.018)


def giessbach(m):
    """The quay below the Giessbach falls, in front of the waiting hall: 25 m of masonry, a boarding gap and a name board."""
    top, half = 1.62, 12.4
    face(m, -half, half, top - 0.14, -6)
    coping(m, -half, half, top, 0.7)
    m.box("Concrete", 0, top - 0.12, 2.6, 2 * half, 0.2, 4.4, (0.85, 0.84, 0.8), 0)
    for x in np.linspace(-half + 0.7, half - 0.7, 6):
        fender_pile(m, x, -0.4, top + 1.2)
    for a, b in ((-half + 0.2, -1.1), (1.5, half - 0.2)):
        railing(m, (a, top, 0.5), (b, top, 0.5), 1.05, 2.0, rails=(0.28, 0.54, 0.8), tint=(0.5, 0.55, 0.52))
        flower_boxes(m, a + 1, b - 1, top)
    m.rope(sag((-1.1, top + 0.95, 0.5), (1.5, top + 0.95, 0.5), 0.1), 0.008, (0.75, 0.12, 0.08))
    station_sign(m, "giessbach", -5.2, top, 1.2, wide=2.3)
    timetable(m, 5.2, top, 1.6, 180)
    gangway(m, 0.9, top, 2.4, 0)
    gangway(m, -1.0, top, 2.5, 2)
    for x in (-9.5, 8.6):
        bollard(m, x, top, 1.0)
    m.tube(RUST, [[10.6, top, 1.0], [10.6, top + 1.6, 1.0]], 0.03, 10)
    with m.at(shift(10.6, top + 1.25, 0.95), spin(180)):
        lifebuoy(m, 0, 0, 0.06)


def flower_boxes(m, x0, x1, top):
    """Red geraniums on the rail, as the station keeps them."""
    for x in np.arange(x0, x1, 2.6):
        m.box("Siding", x, top + 1.0, 0.36, 1.1, 0.2, 0.22, board=3)
        for _ in range(0 if m.far else 70):
            p = [x + m.rng.uniform(-0.52, 0.52), top + 1.12 + m.rng.uniform(0, 0.17), 0.34 + m.rng.uniform(-0.15, 0.12)]
            red = m.rng.random() < 0.45
            m.ball("Paint", *p, m.rng.uniform(0.018, 0.04), (0.62, 0.02, 0.03) if red else (0.05, 0.13, 0.02), 6)


def giessbach_wall(m):
    """The low lake wall that carries on along the roofed ramp, with round lamps and a small jetty for rowing boats."""
    top, half = 1.35, 20.5
    face(m, -half, half, top - 0.1, -5)
    coping(m, -half, half, top, 0.55)
    m.box("Wall", 0, top - 0.5, 0.9, 2 * half, 0.8, 1.2, bevel=0)
    for x in (-15.5, -3.0, 8.5, 17.5):
        m.tube("Paint", [[x, top, 0.3], [x, top + 0.75, 0.3]], 0.035, 10, DARK)
        m.ball("Paint", x, top + 0.93, 0.3, 0.19, WHITE, 16)
    for z in (-1.2, -3.2):
        for x in (-4.9, -4.1):
            m.pile(x, z, 0.08, -4, 0.75)
    planks(m, -5.0, -4.0, 0.1, -3.4, 0.62, (-4.85, -4.15))
    m.solid(-4.5, 0.5, -1.6, 1.0, 0.25, 3.4)
