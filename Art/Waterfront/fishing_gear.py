"""The working deck, net and console of the lake fishing boat."""

import numpy as np

from fittings import arc
from mesh import shift, spin


def sole(m, hull):
    """Each tread ends inside the frames. A rectangular floor sticks out through the chines at the bow."""
    s = np.linspace(-.72, .96, 16 if m.far else 72)
    low, high = hull.keel(s), hull.sheer(s)
    t = 2 / np.pi * np.arccos(np.clip((high - .027) / (high - low), 0, 1) ** (1 / (2 - hull.full)))
    edge = hull.point(s, t)
    grey = (.66, .68, .68)
    w = np.maximum(0, edge[:, 0] - .026)
    m.grid("SteelZinc", np.stack([np.stack([d * w, np.full_like(s, .027), edge[:, 2]], 1) for d in (-1, 1)]),
           grey, flip=True)
    if m.far:
        return
    for x in np.arange(-5, 6) * .14:
        z = edge[w > abs(x) + .02, 2]
        m.box("SteelZinc", x, .033, (z[0] + z[-1]) / 2, .02, .012, np.ptp(z), grey)
    for s in np.linspace(-.68, .90, 10):
        for side in (-1, 1):
            p = hull.point(s, np.linspace(.29, .98, 18))
            p[:, 0] = side * (p[:, 0] - .034)
            m.tube("SteelZinc", p, .019, 6, grey)
            for h in (.45, .85):
                q = hull.point(s, h)
                m.bolt(side * q[0], q[1], q[2], .011, "x" if side > 0 else "-x", "SteelZinc")


def gill_net(m):
    """Two crossing families of twine follow the same ridges as the folded net."""
    n = 13 if m.far else 97
    u, v = np.meshgrid(np.linspace(0, 2 * np.pi, n), np.linspace(0, 1, n // 2))
    rng = np.random.default_rng(4)
    heap = sum(np.sin(u * a + v * b + phase) * w for a, b, phase, w in
               zip((3, 5, 8, 13, 21), (7, 11, 5, 19, 27), rng.uniform(0, 6, 5), (.05, .04, .035, .025, .018)))
    r = .59 * (1 - v**2.2) + heap * v * (1 - v) * 2
    net = np.stack([r * np.cos(u), .46 * v**.65 + heap * .65, r * np.sin(u) * 1.15], 2)
    m.grid("Rope", net, (.085, .21, .19), scale=.13, closed=True)
    if m.far:
        return
    for direction, colour in ((1, (.28, .56, .49)), (-1, (.59, .64, .52))):
        rows = np.arange(len(net))
        for start in range(0, n - 1, 2):
            path = net[rows, (start + rows * direction) % (n - 1)] * [1.012, 1.01, 1.012]
            m.rope(path[:-2], .0027, colour, sides=4)
    # A cork line snakes across the pile. Each float threads over the line.
    cols = np.arange(144)
    path = net[17 + (cols * .16).astype(int), cols % (n - 1)] * [1.025, 1.04, 1.025]
    m.rope(path, .007, (.92, .85, .63))
    for i in range(4, len(path), 7):
        m.tube("Paint", path[i - 1:i + 2], [.018, .033, .018], 10, (.94, .36, .05))
    m.lathe("Paint", [(0, -.004), (.635, 0), (.654, .182), (.657, .203), (.635, .212), (.62, .205),
                      (.618, .18), (.61, 0)], 48, (.13, .26, .27))


def console(m):
    with m.at(shift(.55, .895, 1.5)):
        m.box("Paint", 0, 0, 0, .625, .04, .46, (.13, .17, .23), .014)
        for x in (-.29, .29):
            m.tube("SteelZinc", [[x, .005, -.14], [x, .31, -.14], [x, .31, -.12], [x, .015, .21]], .016, 10)
        m.tube("SteelZinc", [[x, .31, -.14] for x in (-.29, .29)], .016, 10)
        for x in (-.12, .12):
            m.tube("SteelZinc", [[x, y, .06] for y in (0, .06)], .009, 8)
        m.box("Paint", 0, .104, .06, .265, .152, .039, (.042, .045, .05))
        m.box("Window", 0, .105, .081, .215, .12, .008)
        for i in range(4):
            m.ball("Paint", .118, .06 + i * .029, .082, .008, (.77, .67, .49), 8)
        for y in (-.26, -.49):
            m.box("SteelZinc", -.301, y, 0, .017, .134, .334, (.24, .26, .31))
            for z in (-.09, 0, .09):
                m.tube("SteelZinc", arc(-.315, y, z, .04, 0, 180, 12, "yz"), .007, 7)
