"""The paddle steamer Lötschberg of 1914: 55.7 m long, 12.8 m over the wheel boxes. Y = 0 is her waterline."""

import numpy as np

from fittings import arc
from hulls import Hull, curve
from lettering import spot
from mesh import shift, spin, unit
import steamer_fittings
import steamer_joinery
from steamer_rig import AXLE, awning_frames, boat_in_davits, bench_row, flag, funnel, lifebuoy, mast, paddle_wheel, railing

STRIPE, WHITE = (0.027, 0.048, 0.066), (0.95, 0.94, 0.91)
RED, DARK, CREAM = (0.33, 0.03, 0.025), (0.05, 0.055, 0.06), (0.86, 0.82, 0.70)
ANTIFOULING = (0.52, 0.036, 0.023)
UPPER, WHEEL = 4.75, 1.0

deck_edge = curve((-27.9, 0), (-26, 0.85), (-22, 2.25), (-17, 3.45), (-11, 4.35), (-7, 5.6), (-4, 6.35), (6, 6.4), (10, 5.5),
                  (15, 4.5), (20, 3.85), (24, 3.1), (26.5, 2.0), (27.5, 1.1), (27.8, 0))
deck_level = curve((-28, 3.05), (-22, 2.35), (-14, 1.85), (0, 1.62), (14, 1.72), (28, 2.15))
upper_edge = curve((-15.6, 1.6), (-15.2, 2.7), (-13.5, 3.5), (-9, 4.3), (-6, 5.7), (-4, 6.1), (6, 6.1), (9, 5.1), (14, 4.3), (20, 3.6),
                   (22.5, 2.7), (23.6, 1.2), (23.8, 0.05))


def band(m, skin, tint, edge, low, high, a, b, out=0.0, n=90, inside=False, rows=2, scale=None):
    """A wall that follows an edge on both sides of the ship. `low` and `high` are heights or curves."""
    z = np.linspace(a, b, max(8, n // 3) if m.far else n)
    bottom = low(z) if callable(low) else np.full_like(z, low)
    top = high(z) if callable(high) else np.full_like(z, high)
    y = np.linspace(bottom, top, rows)
    width = edge(z)
    for sign in (-1, 1):
        x = np.where(width > 1e-6, np.maximum(width + out, 0.0), 0.) * sign
        m.grid(skin, np.stack(np.broadcast_arrays(x, y, z), 2), tint, scale=scale, flip=(sign < 0) != inside)


def floor(m, skin, tint, edge, level, a, b, out=0.0, n=70, up=True):
    z = np.linspace(a, b, n // 3 if m.far else n)
    across = np.linspace(-1, 1, 7)[:, None]
    y = level(z) if callable(level) else np.full_like(z, level)
    width = np.maximum(edge(z) + out, 0)
    # Taper the crown to zero where the sides meet at the stem and stern.
    crown = .05 * np.minimum(width, 1) * (1 - across**2)
    points = np.stack(np.broadcast_arrays(width * across, y + crown, z), 2)
    uv = points[..., [2, 0]]
    if skin == "Deck":
        uv *= [.5, .9]
    m.grid(skin, points, tint, uv, flip=up)


def windows(m, x, z0, z1, y, high, count, sign, frame=WHITE, gap=0.16):
    """A row of windows in a wall that faces to the side."""
    pitch = (z1 - z0) / count
    for i in range(count):
        z = z0 + (i + 0.5) * pitch
        steamer_joinery.pane(m, (x + sign * .024, y, z), pitch - gap, high, sign * 90, i + 1)
        if m.far:
            continue
        for dz in (-1, 1):
            m.box("Paint", x + sign * 0.022, y, z + dz * (pitch - gap) / 2, 0.05, high + 0.08, 0.05, frame, 0.004)
        for dy in (-1, 1):
            m.box("Paint", x + sign * 0.022, y + dy * high / 2, z, 0.05, 0.05, pitch - gap, frame, 0.004)
        m.box("Paint", x + sign * 0.018, y + high * 0.22, z, 0.04, 0.035, pitch - gap, frame, 0)
        m.box("Paint", x + sign * .047, y - high / 2 - .025, z, .105, .044, pitch - gap + .109, frame, .006)


def house(m, half, z0, z1, low, high, tint, front=True):
    """Walls of a deck house with a coved top."""
    m.box("Paint", 0, (low + high) / 2, (z0 + z1) / 2, half * 2, high - low, z1 - z0, tint, 0.02)
    if not m.far:
        for sign in (-1, 1):
            for z in np.arange(z0 + 0.6, z1 - 0.3, 1.2):
                m.box("Paint", sign * (half + 0.008), (low + high) / 2, z, 0.02, high - low, 0.045, tint, 0.003)
        for z in (z0, z1):
            m.box("Paint", 0, high - 0.04, z, half * 2 + 0.1, 0.08, 0.1, tint)


def lines():
    return Hull(54.6, curve((-1, 0.05), (-0.9, 0.75), (-0.7, 2.0), (-0.4, 3.25), (0, 3.6), (0.4, 3.45), (0.75, 2.6), (0.93, 1.5), (1, 0.5)),
             curve((-1, -1.1), (-0.95, -1.35), (0.75, -1.35), (0.9, -0.5), (1, 0.9)),
             curve((-1, 3.05), (-0.8, 2.35), (-0.5, 1.85), (0, 1.62), (0.5, 1.72), (1, 2.15)), full=0.42, flare=0.10)


def close_fittings(m):
    h = lines()
    steamer_fittings.transom(m, h)
    for side in (-1, 1):
        steamer_joinery.guard(m, side, WHEEL)
        steamer_joinery.wheel_iron(m, side, AXLE, WHEEL)
        steamer_fittings.plating(m, h, side)
        steamer_fittings.falls(m, side, -5.8, UPPER)
    steamer_fittings.wale(m, deck_edge, deck_level)
    steamer_fittings.planks(m, upper_edge, UPPER)
    steamer_fittings.bridge_gear(m, UPPER)
    steamer_joinery.saloon(m, UPPER)
    steamer_joinery.bridge_trim(m)
    steamer_joinery.stack(m)


def hull(m):
    h = lines()
    # Join the bottom paint and topsides at one row of vertices. Two overlapping shells
    # used to pierce each other at the stern where the keel rises through the water.
    s = np.linspace(-1, 1, 40 if m.far else 320)
    top, low = h.sheer(s), h.keel(s)
    waterline = np.clip((top - steamer_fittings.WATERLINE) / (top - low), 0, 1)
    split = 2 / np.pi * np.arccos(waterline ** (1 / (2 - h.full)))
    for tint, start, end in ((ANTIFOULING, np.zeros_like(s), split), (WHITE, split, np.ones_like(s))):
        grid = h.point(s, np.linspace(start, end, 6 if m.far else 29))
        uv = grid[..., [2, 1]]
        for sign in (-1, 1):
            m.grid("Enamel", grid * [sign, 1, 1], tint, uv, flip=sign < 0)
        for i in (0, -1):
            half = grid[:, i]
            if half[-1, 1] > half[0, 1]:
                cap = np.stack([half * [-1, 1, 1], half], 1)
                m.grid("Enamel", cap, tint, cap[..., :2], flip=i == -1)
    portlights(m, h)
    return h


def portlights(m, h):
    # The plates stand up to 16 mm proud. A vertical pane cuts into them at the flared bow.
    samples = np.linspace(0, 1, 80)
    sides = 14 if m.far else 36
    for z in [*np.arange(-23, -5, 1.55), *np.arange(8.5, 21, 1.55)]:
        s = z / (h.length / 2)
        t = np.interp(deck_level(z) - 0.62, h.point(s, samples)[:, 1], samples)
        centre = h.point(s, t)
        along = unit(h.point(s + .001, t) - h.point(s - .001, t))
        normal = unit(np.cross(h.point(s, t + .001) - h.point(s, t - .001), along))
        for sign in (-1, 1):
            mirror = np.array([sign, 1, 1])
            frame = shift(*(centre * mirror))
            frame[:3, 0] = along * mirror * sign
            frame[:3, 1] = normal * mirror
            frame[:3, 2] = np.cross(frame[:3, 0], frame[:3, 1])
            with m.at(frame):
                m.lathe("Window", [(.151, .029), (0, .029)], sides)
                m.lathe("Paint", [(.20, -.018), (.19, .051), (.15, .051), (.15, 0)], sides, WHITE)


def main_deck(m):
    top = lambda z: deck_level(z) + 1.12  # noqa: E731
    floor(m, "Deck", (0.8, 0.8, 0.8), deck_edge, lambda z: deck_level(z) + 0.03, -27.9, 27.8, n=160)
    floor(m, "Enamel", WHITE, deck_edge, lambda z: deck_level(z) - 0.10, -27.9, 27.8, n=160, up=False)
    band(m, "Enamel", WHITE, deck_edge, lambda z: deck_level(z) - 0.10, top, -27.9, 27.8, n=160)
    band(m, "Paint", WHITE, deck_edge, deck_level, top, -27.9, 27.8, -0.06, 160, inside=True)
    band(m, "Paint", STRIPE, deck_edge, lambda z: deck_level(z) - 0.10, lambda z: deck_level(z) + 0.045, -27.9, 27.8, 0.004, 160)
    band(m, "Deck", (0.8, 0.45, 0.25), deck_edge, lambda z: top(z) - 0.01, lambda z: top(z) + 0.05, -27.9, 27.8, 0.04, 160)
    floor_rail = lambda z: top(z) + 0.05  # noqa: E731
    for sign in (-1, 1):
        z = np.linspace(-27.9, 27.8, 40 if m.far else 160)
        x = deck_edge(z)
        strip = np.stack([np.stack([sign * np.maximum(x + d, 0), floor_rail(z), z], 1) for d in (-0.09, 0.045)])
        m.grid("Deck", strip, (0.8, 0.45, 0.25), flip=sign < 0)
        for z, name, wide, high in ((WHEEL, "ship", 6.4, 0.80), (-23.6, "scroll", 3.4, 0.62)):
            p, q = deck_edge(z - wide / 2), deck_edge(z + wide / 2)
            turn = np.degrees(np.arctan2(q - p, wide))
            x = deck_edge(np.linspace(z - wide / 2, z + wide / 2, 20)).max() + 0.02 if name == "ship" else deck_edge(z) + 0.05
            with m.at(shift(sign * x, deck_level(z) + 0.53, z), spin(sign * (90 - turn))):
                if name == "ship" and not m.far:
                    m.box("Paint", 0, 0, -.046, wide + .033, high + .033, .089, WHITE, .009)
                    for x0 in (-3.11, 3.11):
                        for y0 in (-.334, .334):
                            m.bolt(x0, y0, .001, .014, "z", "SteelZinc")
                m.sign(spot(name), 0, 0, 0, wide, high, (0.96, 0.95, 0.93))
    with m.at(shift(0, deck_level(27) + 0.5, 27.86)):
        m.plate("Paint", [(-0.3, 0.32), (-0.3, -0.05), (0, -0.38), (0.3, -0.05), (0.3, 0.32)], 0.04, (0.55, 0.02, 0.02))
        m.box("Paint", 0, 0.03, 0.022, 0.32, 0.1, 0.01, WHITE)
        m.box("Paint", 0, 0.03, 0.022, 0.1, 0.32, 0.01, WHITE)


def houses(m):
    # Aft saloon and fore companion on the main deck, dim behind their glass.
    low = 1.65
    house(m, 3.0, 8.2, 20.5, low, UPPER - 0.15, WHITE)
    house(m, 3.1, -9.5, -5.2, low, UPPER - 0.15, WHITE)
    for sign in (-1, 1):
        windows(m, sign * 3.0, 8.6, 20.1, 3.55, 1.15, 9, sign)
        windows(m, sign * 3.1, -9.2, -5.5, 3.5, 1.2, 3, sign)
    for i, x in enumerate(np.linspace(-2.2, 2.2, 4)):
        steamer_joinery.pane(m, (x, 3.5, -9.53), .9, 1.2, 180, i + 3)
        if not m.far:
            for dx in (-.45, .45):
                m.box("Paint", x + dx, 3.5, -9.536, .053, 1.28, .078, WHITE)
            for y in (2.9, 3.81, 4.1):
                m.box("Paint", x, y, -9.536, .93, .05, .078, WHITE)
            m.box("Deck", x, 2.84, -9.57, 1.04, .05, .14, board=3)
    # Wheel boxes: white walls flush with the bulwark, a fan of slats over each wheel.
    for sign in (-1, 1):
        z = np.linspace(-5.4, 7.4, 30)
        band_edge = deck_edge(z) - 0.02
        y = np.linspace(2.72, UPPER - 0.1, 2)[:, None]
        m.grid("Paint", np.stack(np.broadcast_arrays(sign * band_edge, y, z), 2), WHITE, flip=sign < 0)
        for end in (-5.4, 7.4):
            wide = float(deck_edge(end)) - 3.0
            m.box("Paint", sign * (3.0 + wide / 2), 3.2, end, wide, 3.0, 0.05, WHITE)
        x = 6.37
        windows(m, sign * x, -4.6, -2.0, 3.82, 1.05, 3, sign)
        windows(m, sign * x, 4.0, 6.6, 3.82, 1.05, 3, sign)
        with m.at(shift(sign * (x + 0.05), 2.86, WHEEL), spin(sign * 90)):
            a = np.linspace(0, np.pi, 25)
            fan = lambda r: np.stack([r * 1.12 * np.cos(a), r * 0.98 * np.sin(a), 0 * a], 1)  # noqa: E731
            m.grid("Window", np.stack([fan(0.0), fan(1.35)]) + [0, 0, 0.01], flip=True)
            m.tube("Paint", fan(1.42) + [0, 0, 0.02], 0.06, 8, WHITE)
            for angle in np.linspace(0, np.pi, 9):
                m.beam("Paint", (0.28 * np.cos(angle), 0.26 * np.sin(angle), 0.03), (1.5 * np.cos(angle), 1.32 * np.sin(angle), 0.03), 0.06, 0.05, WHITE)
            m.lathe_at("Paint", (0, 0, 0.0), [(0.3, 0), (0.3, 0.05)], 16, WHITE)
        # Under the box the wheel turns in shadow.
        m.box("Paint", sign * 3.72, 0.9, WHEEL, 0.05, 1.6, 5.4, DARK)
        for end in (-1, 1):
            m.beam("Paint", (sign * 3.7, 0.5, WHEEL + end * 3.1), (sign * 6.3, 1.48, WHEEL + end * 3.1), 0.12, 0.16, RED)
        m.box("Paint", sign * 6.31, 1.32, WHEEL, 0.08, 0.33, 6.12, RED)


def upper_deck(m):
    floor(m, "Deck", (0.85, 0.85, 0.85), upper_edge, UPPER + 0.02, -15.55, 23.7)
    floor(m, "Paint", WHITE, upper_edge, UPPER - 0.12, -15.55, 23.7, up=False)
    band(m, "Paint", WHITE, upper_edge, UPPER - 0.2, UPPER + 0.14, -15.6, 23.8, 0.02, 120)
    band(m, "Paint", STRIPE, upper_edge, UPPER + 0.12, UPPER + 0.18, -15.6, 23.8, 0.05, 120)
    railing(m, upper_edge, UPPER + 0.16, -15.5, 23.6)
    for sign in (-1, 1):
        for z in np.arange(-14, 23, 2.6):
            x = float(upper_edge(z)) - 0.25
            if not -5.5 < z < 7.5:
                m.tube("Paint", [[sign * x, deck_level(z), z], [sign * x, UPPER - 0.1, z]], 0.045, 8, WHITE)
        for z in (9.2, 11.4, 13.6, -11.5):
            lifebuoy(m, sign * (float(upper_edge(z)) + 0.10), UPPER + 0.68, z, sign)
    # Aft saloon on the upper deck, its dark ribbed roof and the canvas beyond.
    house(m, 2.7, 7.6, 16.4, UPPER, 7.15, WHITE)
    for sign in (-1, 1):
        windows(m, sign * 2.7, 7.9, 16.1, 6.15, 1.2, 7, sign)
    cover = curve((4.8, 3.9), (16.5, 3.75), (20, 3.5), (23.4, 2.7))
    for a, b, skin, tint in ((4.8, 16.6, "Paint", (0.10, 0.115, 0.13)), (16.6, 23.4, "Canvas", CREAM)):
        z = np.linspace(a, b, 8 if m.far else 60)
        across = np.linspace(-1, 1, 5 if m.far else 21)[:, None]
        sagging = 0.03 * np.cos((z - a) * 2 * np.pi / 1.7) * (skin == "Canvas")
        points = np.stack(np.broadcast_arrays(cover(z) * across, 7.32 + 0.34 * (1 - across**2) + sagging, z), 2)
        m.grid(skin, points, tint)
        m.grid("Paint", points - [0, 0.05, 0], WHITE, flip=True)
        for sign in (-1, 1):
            valance = np.stack([np.stack([sign * cover(z), np.full_like(z, y), z], 1) for y in (7.10, 7.33)])
            if skin == "Canvas":
                valance[:, :, 1] += sagging
                valance[0, :, 1] -= .049 * np.sin((z - a) * np.pi / .49) ** 2
                valance[0, :, 0] += sign * .024 * np.sin(z * 13)
                if not m.far:
                    m.rope(valance[0], .011, CREAM)
            m.grid(skin, valance, tint if skin == "Canvas" else WHITE, flip=sign < 0)
        if skin == "Paint" and not m.far:
            for zz in np.arange(a + 0.4, b, 0.62):
                x = np.linspace(-3.75, 3.75, 15)
                m.tube("Paint", np.stack([x, 7.34 + 0.34 * (1 - (x / 3.8) ** 2), np.full(15, zz)], 1), 0.022, 5, (0.13, 0.145, 0.16))
    for sign in (-1, 1):
        for z in np.arange(5.0, 23.3, 2.05):
            x = float(cover(z)) - 0.08
            m.tube("Paint", [[sign * min(x, float(upper_edge(z)) - 0.08), UPPER, z], [sign * x, 7.3, z]], 0.032, 7, WHITE)
    for z in np.arange(17.6, 22.4, 1.5):
        bench_row(m, z, min(2.3, float(upper_edge(z)) - 1.0), UPPER + 0.05)
    for z in np.arange(-13.5, -7.0, 1.5):
        bench_row(m, z, float(upper_edge(z)) - 1.3, UPPER + 0.05)
    awning_frames(m, upper_edge, UPPER, np.arange(-15.0, -6.0, 1.7))


def bridge(m):
    """Officers' house, wheelhouse with its wings, and the funnel behind."""
    house(m, 1.9, -4.6, 4.6, UPPER, 7.25, WHITE)
    for sign in (-1, 1):
        windows(m, sign * 1.9, -4.3, 0.2, 6.2, 0.95, 4, sign)
        m.box("Deck", sign * 1.92, 5.75, 2.6, 0.05, 1.9, 0.75, (0.8, 0.42, 0.22), board=3)
    m.box("Paint", 0, 7.3, -1.2, 8.2, 0.1, 5.4, WHITE)
    m.box("Deck", 0, 7.36, -1.2, 8.0, 0.03, 5.2, (0.85, 0.85, 0.85))
    for sign in (-1, 1):
        for z in (-3.7, 1.3):
            m.tube("Paint", [[sign * 3.9, UPPER, z], [sign * 3.9, 7.3, z]], 0.05, 8, WHITE)
        # Canvas dodgers along the wings.
        m.box("Paint", sign * 4.05, 7.88, -1.2, 0.04, 1.05, 5.3, WHITE)
        m.box("Paint", sign * 2.75, 7.88, -3.85, 2.6, 1.05, 0.04, WHITE)
        m.box("Paint", sign * 2.75, 7.88, 1.45, 2.6, 1.05, 0.04, WHITE)
        lifebuoy(m, sign * 2.7, 7.9, -3.90, 0)
    house(m, 1.45, -3.7, -0.4, 7.35, 9.75, WHITE)
    for sign in (-1, 1):
        windows(m, sign * 1.45, -3.6, -0.5, 8.95, 0.95, 3, sign)
    for x in (-.95, 0., .95):
        steamer_joinery.pane(m, (x, 8.95, -3.73), .8, .95, 180, 0)
        steamer_joinery.pane(m, (x, 8.95, -.37), .8, .95, 0, 0)
    m.box("Paint", 0, 9.80, -2.05, 3.4, 0.1, 3.9, WHITE, 0.03)
    for sign in (-1, 1):
        m.tube("Paint", [[sign * 1.6, 9.85, -3.8], [sign * 1.6, 10.6, -3.8], [sign * 1.6, 10.6, -0.4], [sign * 1.6, 9.85, -0.4]], 0.02, 6, WHITE)
    m.lathe_at("Paint", (0.8, 9.85, -3.2), [(0.05, 0), (0.05, 0.4), (0.2, 0.45), (0.22, 0.7), (0, 0.75)], 14, WHITE)


def lotschberg(m):
    hull(m)
    main_deck(m)
    houses(m)
    upper_deck(m)
    bridge(m)
    funnel(m, 2.9, 7.3)
    mast(m, -8.3, UPPER)
    for sign in (-1, 1):
        boat_in_davits(m, sign, -7.0 + 1.2, UPPER)
        paddle_wheel(m, sign, WHEEL)
    # Fore awning, stretched low over the bow deck.
    z = np.linspace(-23.2, -15.0, 6 if m.far else 40)
    across = np.linspace(-1, 1, 5 if m.far else 17)[:, None]
    wide = np.maximum(deck_edge(z) - 0.15, 0.3)
    y = np.interp(z, [-23.2, -15], [4.55, 4.85]) + 0.42 * (1 - np.abs(across)) - 0.05 * np.sin((z + 23.2) / 8.2 * 4 * np.pi) ** 2
    canvas = np.stack(np.broadcast_arrays(wide * across, y, z), 2)
    m.grid("Canvas", canvas, CREAM)
    if not m.far:
        for hem in (canvas[0], canvas[-1], canvas[0:, 0]):
            m.rope(hem, .017, CREAM)
        for i in range(2, len(z), 6):
            m.tube("Canvas", canvas[:, i] + [0, .004, 0], .009, 6, CREAM)
    for zz in np.linspace(-23, -15.2, 5):
        for sign in (-1, 1):
            x = sign * (float(deck_edge(zz)) - 0.18)
            m.tube("Paint", [[x, deck_level(zz), zz], [x, np.interp(zz, [-23.2, -15], [4.5, 4.8]), zz]], 0.03, 7, WHITE)
    for zz in np.arange(-21, -11, 1.6):
        bench_row(m, zz, float(deck_edge(zz)) - 1.1, float(deck_level(zz)) + 0.06)
    # Jack staff, ensign staff, bitts and anchor chain hawse.
    m.tube("Paint", [[0, 3.0, -27.4], [0, 6.6, -27.5]], [0.04, 0.02], 8, WHITE)
    m.tube("Paint", [[0, 2.2, 26.9], [0, 7.4, 29.6]], [0.06, 0.03], 10, WHITE)
    flag(m, (0, 7.2, 29.5), 2.6)
    for zz in (-25, 25):
        for x in (-0.4, 0.4):
            m.lathe_at("Paint", (x, float(deck_level(zz)), zz), [(0.10, 0), (0.09, 0.5), (0.13, 0.52), (0.13, 0.6), (0, 0.62)], 14, DARK)
    for sign in (-1, 1):
        p = [[sign * (float(deck_edge(z)) + 0.06), y, z] for z, y in zip(np.linspace(-26.2, -21, 13), 3.6 - 1.7 * np.sin(np.linspace(0, np.pi, 13)))]
        m.tube("Paint", p, 0.028, 6, DARK)
    m.tube("Paint", arc(0, 3.4, -27.7, 0.09, 0, 360, 13, "xy"), 0.02, 6, DARK, closed=True)
