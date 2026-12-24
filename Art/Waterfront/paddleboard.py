"""An inflatable hire board laid flat on the jetty, with its fin removed for storage."""

import numpy as np

from fittings import arc
from mesh import shift, spin

INK = (.022, .036, .047)
LAGOON = (.015, .39, .47)
ORANGE = (.98, .23, .055)
IVORY = (.97, .935, .84)


def width(s):
    return .412 * np.maximum(0, 1 - np.abs(s) ** 3.35) ** .47 * (1 + .045 * s)


def rocker(s):
    return .146 + .105 * np.maximum(-s, 0) ** 4 + .026 * np.maximum(s, 0) ** 6


def board(m):
    # A 10 ft 6 in all-round board. The welded rails curve up with the nose.
    s = np.linspace(-1, 1, 22 if m.far else 121)
    top = rocker(s)
    w = width(s)
    rail = np.minimum(.06, w)
    a = np.linspace(0, np.pi, 6 if m.far else 19)[:, None]
    for side in (-1, 1):
        points = np.stack(np.broadcast_arrays(side * (w - rail + rail * np.sin(a)), top - .073 + .073 * np.cos(a), s * 1.6), 2)
        m.grid("Paint", points, LAGOON, flip=side > 0)
        if not m.far:
            for edge in (2, -3):
                m.tube("Paint", points[edge], .004, 7, IVORY)
    for dy in (0, -.146):
        face = np.stack([np.stack([side * (w - rail), top + dy, s * 1.6], 1) for side in (-1, 1)])
        m.grid("Paint", face, IVORY, flip=dy == 0)
    if m.far:
        m.box("Canvas", 0, .151, .295, .62, .012, 1.63, INK)
        return
    # Strips of EVA stop short of the carry handle and leave shallow drainage channels.
    for k in range(-18, 19):
        x = k * .017
        reach = np.sqrt(1 - (k / 20) ** 2)
        lo, hi = -.35 - reach * .26, .97 + reach * .31
        tint = ORANGE if abs(k) >= 16 else INK if abs(k) > 2 else LAGOON
        for start, end in ([(lo, -.11), (.11, hi)] if abs(k) <= 2 else [(lo, hi)]):
            z = np.linspace(start, end, 16)
            profile = np.array([[-.008, .001], [-.007, .009], [.007, .009], [.008, .001]])
            p = np.stack(np.broadcast_arrays(x + profile[:, :1], rocker(z / 1.6) + profile[:, 1:], z), 2)
            m.grid("Canvas", p, tint, scale=.22, flip=True)
    strap = np.array([[0, y, z] for y, z in ((.15, -.11), (.18, -.07), (.18, .07), (.15, .11))])
    m.tube("Canvas", strap, .016, 12, INK)
    for z in (-.103, .103):
        m.box("Paint", 0, .154, z, .083, .012, .039, INK)
    ends = []
    for i, z in enumerate((-1.24, -.98, -.72)):
        for side in (-1, 1):
            x, y = side * (.18 + i * .039), rocker(z / 1.6)
            m.lathe_at("Paint", (x, y, z), [(.045, 0), (.041, .006), (0, .008)], 18, ORANGE)
            m.tube("SteelZinc", arc(x, y + .006, z, .019, 0, 180, 12, "zy"), .003, 7)
            ends.append([x, y + .019, z])
    m.rope([ends[i] for i in (0, 3, 4, 5, 2, 1, 0)], .004, INK)
    m.lathe_at("Paint", (0, .155, 1.383), [(.072, 0), (.064, .018), (.046, .019), (.042, .029), (0, .029)], 28, INK)
    m.tube("SteelZinc", arc(0, .17, 1.50, .024, 0, 180, 14), .005, 8)
    a = np.linspace(0, 26 * np.pi, 360)
    m.tube("Paint", np.stack([.021 * np.cos(a), .199 + .021 * np.sin(a), .52 + a * .009], 1), .0035, 6, ORANGE)
    m.rope([[.021, .199, .52 + a[-1] * .009], [.067, .179, 1.41], [0, .188, 1.50]], .005, INK)
    m.box("Canvas", .025, .168, .495, .21, .022, .067, INK)
    with m.at(shift(.53, .02, 0), spin(-4)):
        m.tube("Paint", [[0, 0, -1.12], [0, 0, .52]], .015, 12, INK)
        m.tube("Paint", [[-.065, 0, -1.12], [.065, 0, -1.12]], .021, 12, INK)
        z = np.linspace(.44, 1., 24)
        x = np.interp(z, [.44, .66, .92, .98, 1.], [.014, .085, .10, .075, .008])
        faces = []
        for y in (-.004, .004):
            blade = np.stack([np.stack([x * q, -.007 - .006 * q**2 + .018 * (z - .75) ** 2 + y, z], 1)
                              for q in np.linspace(-1, 1, 9)])
            m.grid("Paint", blade, ORANGE, flip=y > 0)
            faces.append(np.concatenate([blade[0], blade[1:, -1], blade[-1, -2::-1], blade[-2::-1, 0]]))
        m.grid("Paint", faces, ORANGE, closed=True)
        m.tube("Paint", [[0, 0, z] for z in (-.8, -.748, -.741, -.711)], [.016, .016, .021, .021], 14, LAGOON)
