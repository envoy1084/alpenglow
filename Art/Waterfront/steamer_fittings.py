"""Close fittings on the Lötschberg, in the same model frame as her swinging paddle wheels."""

import numpy as np

from mesh import shift, spin, unit

WHITE = (0.95, 0.94, 0.91)
BRASS, OAK = (0.74, 0.45, 0.17), (0.94, 0.56, 0.39)
DARK, RED = (0.05, 0.055, 0.06), (0.33, 0.03, 0.025)
WATERLINE = .216
BOW_LEADS = -24.86, -19.4


def rivets(m, base, normal, tint, radius=0.016):
    """A die-formed head with a flat outer skirt. Share one index pattern for a whole run."""
    base = np.asarray(base)
    normal = np.broadcast_to(normal, base.shape)
    if not len(base):
        return
    u = unit(np.cross(normal, [0, 1, 0]))
    v = np.cross(normal, u)
    sides = 12
    a = np.arange(sides) * np.pi * 2 / sides
    radial = np.cos(a)[:, None] * u[:, None] + np.sin(a)[:, None] * v[:, None]
    rings, facing = [], []
    for width, rise, tilt in ((1, -0.29, 0.16), (0.97, 0.15, 0.4), (0.73, 0.43, 0.87), (0.36, 0.56, 0.97)):
        rings.append(base[:, None] + radius * (radial * width + normal[:, None] * rise))
        facing.append(unit(radial * (1 - tilt**2)**0.5 + normal[:, None] * tilt))
    p = np.concatenate([*rings, (base + radius * 0.59 * normal)[:, None]], 1)
    nf = np.concatenate([*facing, normal[:, None]], 1)
    i = np.arange(sides)
    j = (i + 1) % sides
    band = np.stack([i, j, j + sides, i, j + sides, i + sides], 1).reshape(-1, 3)
    faces = np.vstack([band, band + sides, band + 2 * sides, np.stack([i + 36, j + 36, i * 0 + 48], 1)])
    faces = faces + np.arange(len(base))[:, None, None] * p.shape[1]
    m.add("Enamel", p.reshape(-1, 3), nf.reshape(-1, 3), p[..., [2, 1]].reshape(-1, 2), faces, tint)


def transom(m, hull):
    """Edge fasteners and the butt strap where the two stern plates meet."""
    z = hull.length / 2
    half = hull.point(1, np.linspace(0, 1, 90))
    y = np.arange(.971, 2.01, .077)
    edge = np.interp(y, half[:, 1], half[:, 0]) - .042
    for sign in (-1, 1):
        rivets(m, np.stack([sign * edge, y, np.full_like(y, z)], 1), [0, 0, 1], WHITE, .015)
    m.box("Enamel", 0, 1.46, z + .004, .838, .123, .012, WHITE, .003)
    x = np.linspace(-.351, .351, 10)
    for height in (1.433, 1.487):
        rivets(m, np.stack([x, np.full_like(x, height), np.full_like(x, z + .01)], 1), [0, 0, 1], WHITE, .014)


def plating(m, hull, sign):
    """Stagger butt joints from course to course. Keep the rows of heads clear of the portlights."""
    def surface(z, r, depth):
        s = np.asarray(z) / (hull.length / 2)
        low, top = hull.keel(s), hull.sheer(s)
        base = np.maximum(WATERLINE + .013, low + .018)
        y = base + (top - base - 0.034) * r
        t = 2 / np.pi * np.arccos(np.clip((top - y) / (top - low), 0, 1) ** (1 / (2 - hull.full)))
        points = hull.point(s, t)
        points[..., 0] = (points[..., 0] + depth) * sign
        return points

    def row(z, r, depth):
        ports = np.r_[np.arange(-23, -5, 1.55), np.arange(8.5, 21, 1.55)]
        gap = np.abs(z[:, None] - ports[None]).min(1)
        visible = (gap > 0.235) | (np.abs((1 - r) * (hull.sheer(z / 27.3) - 0.207) - 0.58) > 0.24)
        base = surface(z, r, depth)
        across = surface(z + 0.015, r, depth) - base
        upward = surface(z, r + 0.006, depth) - base
        rivets(m, base[visible], unit(np.cross(upward, across))[visible] * sign, WHITE, 0.0145)

    for k in range(3):
        edges = np.arange(-26.95 + k * 0.92, 26.69, 3.39)
        edges = np.r_[-26.95, edges[edges > -26.95], 27.30]
        for a, b in zip(edges, edges[1:]):
            z = np.linspace(a + 0.002, b - 0.002, max(4, round((b - a) / 0.21)))
            r = (k + np.array([0, 0.03, 0.12, 0.4, 0.7, 0.96, 1])[:, None]) / 3
            depth = np.array([0.006, 0.016, 0.013, 0.012, 0.01, 0.009, 0.005])[:, None]
            points = surface(z, r, depth)
            # The course narrows around the stern. Keep the enamel at metre scale across plate boundaries.
            m.grid("Enamel", points, WHITE, points[..., [2, 1]], flip=sign < 0)
            if b - a > 0.3:
                row(np.full(7, a + 0.038), (k + np.linspace(0.16, 0.86, 7)) / 3, 0.012)
        z = np.arange(-26.89, 27.27, 0.083)
        for band, depth in ((0.079, 0.014), (0.935, 0.009)):
            row(z, np.full_like(z, (k + band) / 3), depth)


def planks(m, edge, height):
    """Staggered caulk seams with a run of fastenings at each butt."""
    for i in range(-43, 43):
        x = (i + 0.5) * 0.14
        z = np.linspace(-15.52, 23.66, 740)
        run = z[edge(z) > abs(x) + 0.122]
        if len(run) < 2:
            continue
        joints = np.arange(run[0] + 0.5 + i % 4 * 0.91, run[-1] - 0.42, 4.21)
        for a, b in zip(np.r_[run[0], joints], np.r_[joints, run[-1]]):
            if b - a < 0.15 or abs(x) < 1.88 and a >= -4.6 and b <= 4.6:
                continue
            m.box("Deck", x, height + 0.023, (a + b) / 2, 0.136, 0.012, b - a - 0.006,
                  (0.88, 0.82, 0.75), 0.0025, board=(i + int(a * 3)) % 8)
            for dx in (-0.038, 0.038):
                m.tube("SteelZinc", [[x + dx, height + y, a + 0.042] for y in (0.028, 0.031)], 0.006, 6)


def skylight(m, x, z, y):
    """Varnished coaming, two glazed leaves, brass hinges and a protective grille."""
    m.box("Deck", x, y + 0.12, z, 1.32, 0.24, 1.86, OAK, 0.014, board=3)
    for s in (-1, 1):
        with m.at(shift(x + 0.325 * s, y + 0.34, z), spin(-s * 16, "z")):
            m.box("Window", 0, 0, 0, 0.673, 0.054, 1.84)
            for edge in (-1, 1):
                m.box("Deck", edge * 0.326, 0, 0, 0.055, 0.078, 1.9, OAK, board=2)
                m.box("SteelZinc", -s * 0.315, 0.05, 0.63 * edge, 0.07, 0.023, 0.109, BRASS)
            for bar in np.linspace(-0.91, 0.91, 5):
                m.box("Deck", 0, 0, bar, 0.65, 0.075, 0.052, OAK, board=3)
            for rail in np.linspace(-0.24, 0.24, 7):
                m.tube("SteelZinc", [[rail, 0.048, side] for side in (-0.93, 0.93)], 0.0095, 8, BRASS)


def cowl(m, x, y, z):
    """Air trunk turning towards the bow. The rolled lip is red inside."""
    angle = np.linspace(0, np.pi / 2, 13)
    p = np.stack([x + 0 * angle, y + 0.69 + 0.23 * np.sin(angle), z - 0.23 * (1 - np.cos(angle))], 1)
    m.tube("Paint", np.vstack([[x, y, z], p, [x, y + 0.92, z - 0.43]]),
           np.r_[0.127, 0.124 + 0.055 * np.sin(angle)**4, 0.254], 24, WHITE, caps=False)
    with m.at(shift(x, y + 0.92, z - 0.43), spin(-90, "x")):
        m.lathe("Paint", [(0.25, -0.02), (0.257, 0.008), (0.241, 0.022), (0.229, 0.011)], 32, WHITE)
        m.lathe("Paint", [(0.232, 0.012), (0.147, -0.22), (0, -0.25)], 32, RED)
    m.lathe_at("SteelZinc", (x, y, z), [(0.216, 0), (0.216, 0.039), (0.128, 0.054)], 20)


def bridge_gear(m, deck):
    for s in (-1, 1):
        skylight(m, s * 2.85, 2.63, deck + 0.033)
        cowl(m, s * 2.38, deck + 0.03, 4.22)
        for z in (-3.78, 1.35):
            for x in np.linspace(1.62, 3.98, 5):
                m.tube("Paint", [[x * s, 7.34, z], [x * s, 8.43, z]], 0.021, 8, WHITE)
        m.tube("Paint", [[s * 4.05, 8.43, 1.48], [s * 4.05, 8.43, -3.88]], 0.027, 10, WHITE)
        for x in (-1, 1):
            z = -1.2 + 2.64 * x
            m.tube("Deck", [[s * 4.05, 8.43, z], [s * 1.49, 8.43, z]], 0.027, 10, OAK)
        for z in np.linspace(-3.69, 1.34, 23):
            m.tube("SteelZinc", [[s * 4.082, 8.31, z], [s * 4.082, 8.46, z + 0.033]], 0.006, 5)
        # Navigation lantern with stepped cap and retaining cage.
        tint = (0.42, 0.012, 0.019) if s < 0 else (0.011, 0.22, 0.058)
        with m.at(shift(3.92 * s, 8.435, -3.77)):
            m.lathe("SteelZinc", [(0.158, 0), (0.158, 0.04), (0.125, 0.07), (0.125, 0.11)], 24, BRASS)
            m.lathe("Paint", [(0.127, 0.1), (0.138, 0.22), (0.122, 0.328)], 24, tint)
            m.lathe("SteelZinc", [(0.157, 0.316), (0.157, 0.35), (0.08, 0.412), (0, 0.425)], 24, BRASS)
            for a in np.arange(6) * np.pi / 3:
                m.tube("SteelZinc", [[0.141 * np.cos(a), h, 0.141 * np.sin(a)] for h in (0.057, 0.34)], 0.009, 8, BRASS)
        for i in range(3):
            z = -3.08 + i * 1.03
            m.tube("SteelZinc", [[1.49 * s, 9.34, z + 0.36], [1.49 * s, 8.59, z - 0.16]], 0.013, 8)
            m.tube("Paint", [[1.502 * s, 8.57, z + k] for k in (-0.42, 0.19)], 0.015, 8, DARK)


def scrollwork(m, sign, edge, sheer):
    """Gilt relief follows the curved bulwark. A flat painted panel cuts through the bow."""
    def vine(z, rise, radius):
        points = np.stack([sign * (edge(z) + .006), sheer(z) + .65 + rise, z], 1)
        m.tube("SteelZinc", points, radius, 7, BRASS)

    vine(np.linspace(-24.45, -20.63, 28), 0, .014)
    t = np.linspace(0, 1, 28)
    angle = 1.84 * np.pi * t
    for i, start in enumerate(np.linspace(-24.23, -20.87, 8)):
        r = .179 - i * .011
        curl = r * (1 - .76 * t)
        vine(start + curl * np.sin(angle), (-1)**i * (r - curl * np.cos(angle)), .019 - .011 * t)


def wale(m, edge, sheer):
    """Riveted upper strake. The handrail follows its sheer, with oval fairleads fore and aft."""
    for s in (-1, 1):
        z = np.arange(-27.38, 27.35, 0.078)
        x = edge(z)
        n = unit(np.stack([s * np.ones_like(z), z * 0, -np.gradient(x, z)], 1))
        for y in (0.075, 1.041):
            p = np.stack([s * (x + 0.003), sheer(z) + y, z], 1)
            rivets(m, p, n, WHITE, 0.016)
        scrollwork(m, s, edge, sheer)
        for place in (-25.6, *BOW_LEADS, 17.23, 24.2, 24.96):
            slope = (edge(place + 0.1) - edge(place - 0.1)) / 0.2
            with m.at(shift(s * (edge(place) + 0.014), sheer(place) + 0.61, place),
                      spin(s * (90 + np.degrees(np.arctan(slope))))):
                angle = np.linspace(0, 2 * np.pi, 33)
                rim = np.stack([0.231 * np.cos(angle), 0.096 * np.sin(angle), 0 * angle], 1)
                m.disc("Paint", rim[:-1], [0, 0, 1], DARK)
                m.tube("SteelZinc", rim, 0.024, 10, closed=True)
        for z in (-1.91, 3.94):
            x = s * (edge(z) + 0.027)
            for height in (3.12, 3.55, 4.01, 4.43):
                m.tube("SteelZinc", [[x + s * dx, height, z + dz] for dx, dz in
                                     ((-0.05, -0.14), (0.07, -0.14), (0.07, 0.14), (-0.05, 0.14))], 0.014, 8)
        for z in (-2.8, 4.85):
            for y in np.linspace(1.74, 2.55, 9):
                m.tube("Paint", [[s * (edge(z) - 0.014), y, z], [s * (edge(z) + 0.018), y, z]],
                       [0.027, 0.021], 10, WHITE)


def falls(m, s, z, deck):
    """Twin blocks and tackle of the lifeboat."""
    for end in (-1, 1):
        x, at = s * 5.32, z + end * 2.2
        for y in (deck + 1.84, deck + 2.34):
            m.tube("SteelZinc", [[x - 0.054, y, at], [x + 0.054, y, at]], 0.094, 20)
            for dx in (-0.057, 0.057):
                m.box("Deck", x + dx, y, at, 0.024, 0.196, 0.155, OAK, 0.011, board=5)
        for dx in (-0.027, 0.027):
            for dz in (-0.078, 0.078):
                m.rope([[x + dx, y, at + dz] for y in (deck + 1.84, deck + 2.34)], 0.012, WHITE)
        p = np.array([s * 4.75, deck, at])
        m.lathe_at("Paint", p, [(0.18, 0.02), (0.18, 0.068), (0.12, 0.092), (0.069, 0.41)], 22, WHITE)
        for y in (0.48, 1.53):
            m.lathe_at("SteelZinc", p, [(0.063, y), (0.069, y + 0.014), (0.069, y + 0.061), (0.055, y + 0.068)], 20)
