"""Stone quay walls. The face looks along -Z at Z = 0 and the land is behind it."""

import numpy as np

from fittings import bollard, ring
from lettering import spot
from mesh import shift, spin

COPING = (0.95, 0.95, 0.93)


def coping(m, x0, x1, top, deep=0.55):
    """Sawn granite slabs with worn arrises."""
    at = x0
    while at < x1 - 0.05:
        wide = min(m.rng.uniform(0.95, 1.5), x1 - at)
        if x1 - at - wide < 0.5:
            wide = x1 - at
        m.box("Concrete", at + wide / 2, top - 0.075 + m.rng.normal(0, 0.003), deep / 2 - 0.05, wide - 0.008, 0.16, deep,
              np.array(COPING) * m.rng.uniform(0.9, 1.08), 0.016)
        at += wide


def face(m, x0, x1, top, bottom=-2.0, deep=0.5):
    """The wall itself leans back a little and is uneven, stone by stone."""
    n, k = (2, 2) if m.far else (int((x1 - x0) / 0.22) + 1, int((top - bottom) / 0.18) + 1)
    x, y = np.meshgrid(np.linspace(x0, x1, n), np.linspace(bottom, top, k))
    z = (y - bottom) * 0.05 - 0.05 + (0 if m.far else m.rng.normal(0, 0.012, x.shape))
    height = y + m.place[1, 3]
    uv = np.stack([-(x + m.place[0, 3] * 0.37) / 3.6, (1.6 - height) / 3.6], 2)
    m.grid("Wall", np.stack([x, y, z], 2), uv=uv, flip=False)
    if m.wear is not None:
        m.wear.stone(m.place, x, y, z, uv)
    m.solid((x0 + x1) / 2, (top + bottom) / 2, deep / 2, x1 - x0, top - bottom, deep)


def wall(m):
    """Eight metres of quay with two iron rings."""
    top = 1.62
    with m.at(spin(180)):
        with m.at(shift(0, 0, 0), spin(180)):
            face(m, -4, 4, top - 0.14)
            coping(m, -4, 4, top)
        for x in (-2.1, 2.3):
            ring(m, x, 0.92, 0.02)
    m.box("Concrete", 0, top - 0.10, 1.35, 8, 0.12, 1.8, (0.8, 0.8, 0.78), 0)


def pier(m):
    """Dressed stone at the change of direction between two lengths of quay."""
    m.box("Wall", 0, -0.26, 0.32, 1.32, 3.52, 1.16, (0.78, 0.78, 0.74), 0.015)
    m.box("Concrete", 0, 1.565, 0.32, 1.46, 0.186, 1.28, COPING, 0.025)
    if not m.far:
        for i in range(9):
            y = 1.478 - 0.247 * (i + 0.5)
            width = 1.36 + m.rng.uniform(-0.014, 0.014)
            m.box("Wall", 0, y, 0.21, width, 0.242, 0.998, m.rng.uniform(0.91, 1.13), 0.012)
    m.solid(0, -0.2, 0.31, 1.36, 3.64, 1.2)


def steps(m):
    """Eight metres of quay with a flight going down into the water, a ring, a bollard and a height gauge."""
    top = 1.62
    face(m, -4, -1.6, top - 0.14)
    face(m, 1.6, 4, top - 0.14)
    coping(m, -4, -1.6, top)
    coping(m, 1.6, 4, top)
    rise, tread = 0.18, 0.30
    for i in range(14):
        y = top - i * rise
        z = 3.1 - i * tread
        for k in range(2):
            m.box("Wall" if y < 0.35 else "Concrete", -0.8 + 1.6 * k, y - rise * 0.75, z + tread / 2, 1.59, rise * 1.5, tread + 0.05,
                  np.array(COPING) * m.rng.uniform(0.86, 1.05), 0.02)
        m.solid(0, y - rise, z + tread / 2, 3.2, rise * 2, tread)
    # The whole head stands out from the wall, so its sides show too.
    for side in (-1, 1):
        with m.at(shift(side * 4, 0, 1.65), spin(side * -90)):
            face(m, -1.65, 1.65, top - 0.14)
        m.box("Concrete", side * 3.82, top - 0.075, 1.75, 0.40, 0.16, 3.4, COPING, 0.016)
    # Cheeks beside the flight.
    for side in (-1, 1):
        with m.at(shift(side * 1.6, 0, 1.55), spin(side * 90)):
            face(m, -1.55, 1.55, top - 0.14)
        m.box("Concrete", side * 1.78, top - 0.075, 1.75, 0.40, 0.16, 3.4, COPING, 0.016)
    m.tube("SteelZinc", [[-1.45, top + 0.9, 3.0], [-1.45, top + 0.9, 2.7], [-1.45, 0.75, -0.0], [-1.45, 0.45, -0.1]], 0.02, 10)
    for z, y in ((2.7, top), (1.35, top - 6 * rise), (0.0, top - 10.5 * rise)):
        m.tube("SteelZinc", [[-1.45, y - 0.1, z], [-1.45, y + 0.9, z]], 0.018, 8)
    with m.at(spin(180)):
        ring(m, 2.7, 0.92, 0.02)
        m.sign(spot("gauge"), -2.6, 0.32, 0.055, 0.12, 1.77)
        m.box("Timber", -2.6, 0.32, 0.03, 0.15, 1.8, 0.04)
    bollard(m, 3.0, top, 0.32)
    m.box("Concrete", 0, top - 0.10, 4.0, 8, 0.12, 1.8, (0.8, 0.8, 0.78), 0)
    for side in (-1, 1):
        m.box("Concrete", side * 2.8, top - 0.10, 1.75, 2.0, 0.12, 3.1, (0.8, 0.8, 0.78), 0)
