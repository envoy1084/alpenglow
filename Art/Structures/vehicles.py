"""Cars, caravans and boat trailers, at the size of ordinary ones. No maker's shapes or marks."""

import numpy as np
import shapely
from scipy.interpolate import PchipInterpolator

from mesh import swatch

PAINTS = [swatch(k) for k in ("C9CBCC", "E4E4E0", "1B1D20", "3A3F45", "7B8086", "1F2F4A", "6A1A1C", "2C3A33", "B9B4A8")]
RUBBER, GLASS, ALLOY, LAMP = (0.02, 0.02, 0.022), (0.03, 0.035, 0.04), (0.6, 0.6, 0.62), (0.9, 0.9, 0.88)
# Side view in (ahead, height): the body's upper line and the cabin, for a hatchback, an estate and a van.
BODIES = {
    "hatch": dict(long=4.15, wide=1.76, line=[(-2.07, 0.55), (-2.03, 0.98), (-0.6, 1.0), (0.85, 0.98), (1.75, 0.82), (2.05, 0.6)],
                  cabin=[(-1.98, 0.98), (-1.62, 1.42), (-0.7, 1.5), (0.15, 1.46), (1.0, 0.98)]),
    "estate": dict(long=4.7, wide=1.82, line=[(-2.34, 0.55), (-2.3, 1.0), (-0.6, 1.0), (1.0, 0.97), (2.05, 0.8), (2.33, 0.58)],
                   cabin=[(-2.28, 1.0), (-1.95, 1.4), (-0.8, 1.49), (0.2, 1.45), (1.15, 0.97)]),
    "van": dict(long=5.0, wide=1.95, line=[(-2.5, 0.55), (-2.48, 1.15), (-0.6, 1.15), (1.5, 1.13), (2.3, 0.92), (2.48, 0.6)],
                cabin=[(-2.47, 1.15), (-2.38, 1.9), (-0.8, 1.97), (0.75, 1.9), (1.62, 1.13)]),
}


def wheel(spot, x, z, r=0.32, wide=0.2):
    out = np.sign(x)
    def turned(skin, profile, tint, sides=38):
        path = [[x + out * a, r, z] for a, _ in profile]
        spot.tube(skin, path, [b * r for _, b in profile], sides, tint=tint)
    if not spot.near:
        turned("Built_Paint", [(0, 1), (-wide, 1)], RUBBER)
        turned("Built_Gloss", [(0.005, 0.66), (-0.05, 0.66)], ALLOY)
        return
    # Sidewall bead, radiused shoulder and two circumferential grooves.
    profile = [(0, 0.68), (0.012, 0.80), (0.005, 0.93), (-0.016, 0.99), (-0.03, 1)]
    for offset in (0.34 * wide, 0.68 * wide):
        profile.extend([(-offset + 0.005, 1), (-offset + 0.003, 0.971), (-offset - 0.004, 0.971), (-offset - 0.006, 1)])
    profile.extend([(-wide + 0.026, 1), (-wide, 0.945)])
    turned("Built_Paint", profile, RUBBER)
    turned("Built_Metal", [(0.004, 0.645), (0.013, 0.681), (0.018, 0.663), (0.019, 0.631)], ALLOY)
    turned("Built_Paint", [(0.021, 0.614), (0.019, 0.614)], (0.042, 0.046, 0.048))
    turned("Built_Metal", [(0.019, 0.204), (0.039, 0.18)], ALLOY, 24)
    for k in range(5):
        a = k * 2 * np.pi / 5
        for b in (-0.14, 0.14):
            def point(t, h, depth):
                return [x + out * depth, r + np.sin(t) * r * h, z + np.cos(t) * r * h]
            spot.tube("Built_Metal", [point(a, 0.126, 0.029), point(a + b, 0.52, 0.025), point(a + b, 0.68, 0.015)],
                      [0.016, 0.013, 0.017], 6, tint=ALLOY)
        spot.tube("Built_Metal", [point(a, 0.131, 0.037), point(a, 0.131, 0.046)], 0.009, 6, tint=(0.19, 0.2, 0.225))


def section(z, foot, top, half, tuck, crown):
    """One slice across a body: flat floor, rounded flanks that lean in towards the top."""
    right = [(half * 0.94, foot), (half, foot + (top - foot) * 0.35), (half * 0.985, foot + (top - foot) * 0.75), (half * tuck, top - crown), (half * tuck * 0.9, top)]
    return [(x, y, z) for x, y in right] + [(-x, y, z) for x, y in right[::-1]]


def shell(line, half, foot, tuck, crown, count):
    """Slices along a side view. The nose and tail draw in, seen from above."""
    line = np.array(line)
    ahead = np.linspace(line[0, 0], line[-1, 0], count)
    tops = PchipInterpolator(*line.T)(ahead) if count > 10 else np.interp(ahead, line[:, 0], line[:, 1])
    ends = np.minimum(ahead - line[0, 0], line[-1, 0] - ahead)
    narrow = 1 - 0.13 * np.exp(-ends / 0.22)
    rings = np.array([section(-a, foot, max(t, foot + 0.02), half * n, tuck, crown) for a, t, n in zip(ahead, tops, narrow)])
    if count > 10:
        u = np.linspace(0, 1, rings.shape[1])
        rings = PchipInterpolator(u, rings, axis=1)(np.linspace(0, 1, 28))
    return rings[:, ::-1]


def car(spot, kind="hatch", paint=None):
    body = BODIES[kind]
    paint = PAINTS[spot.random.integers(len(PAINTS))] if paint is None else paint
    half, count = body["wide"] / 2, 52 if spot.near else 7
    lower = shell(body["line"], half, 0.3, 0.93, 0.05, count)
    spot.loft("Built_Gloss", lower, tint=paint)
    for ring, turn in ((lower[0], 1), (lower[-1], -1)):
        left, right = np.split(ring, 2)
        right = right[::-1]
        ends = np.stack([left[:-1], right[:-1], right[1:], left[1:]], 1)
        spot.quads("Built_Gloss", ends[:, ::turn], tint=paint)
    cabin = shell(body["cabin"], half * 0.93, body["cabin"][0][1] - 0.06, 0.8, 0.03, count)
    spot.loft("Built_Gloss", cabin, tint=GLASS)
    # The painted roof, folded a little down the sides.
    ahead, w = np.linspace(body["cabin"][1][0] - 0.06, body["cabin"][3][0] + 0.04, count), half * 0.93
    tops = PchipInterpolator(*np.array(body["cabin"]).T)(ahead)
    edge = [(w * 0.845, -0.1), (w * 0.83, -0.05), (w * 0.8, 0.0), (w * 0.72, 0.022), (w * 0.4, 0.035)]
    spot.loft("Built_Gloss", [[(x, t + y, -a) for x, y in edge] + [(-x, t + y, -a) for x, y in edge[::-1]] for a, t in zip(ahead, tops)], tint=paint)
    axle = body["long"] / 2 - 0.82
    for z in (-axle, axle):
        for s in (-1, 1):
            spot.tube("Built_Paint", [[s * (half + 0.001), 0.36, z], [s * (half - 0.12), 0.36, z]], 0.385, 18, tint=(0.012, 0.012, 0.013))
            wheel(spot, s * (half + 0.006), z)
    spot.box("Built_Paint", (-half * 0.88, 0.2, -body["long"] / 2 + 0.15), (half * 0.88, 0.34, body["long"] / 2 - 0.15), tint=RUBBER)
    if not spot.near:
        return
    long = body["long"] / 2
    for s in (-1, 1):
        for z in (-axle, axle):
            arch = [[s * (half + 0.012), 0.357 + 0.379 * np.sin(a), z + 0.391 * np.cos(a)] for a in np.linspace(0, np.pi, 24)]
            spot.tube("Built_Gloss", arch, 0.017, 7, tint=paint)
        shoulder = body["cabin"][0][1] - 0.143
        for z in (-0.41, 0.78):
            x = s * (half + 0.014)
            spot.tube("Built_Metal", [[x, shoulder, z + dz] for dz in (-0.087, 0.089)], 0.017, 8, tint=ALLOY)
            for dz in (-0.076, 0.076):
                spot.tube("Built_Metal", [[x, shoulder, z + dz], [x - s * 0.079, shoulder, z + dz]], 0.015, 6, tint=ALLOY)
        for z in (-0.78, 0.29, 1.05):
            seam = [[s * (half * t + 0.004), 0.3 + h * shoulder, z + drift] for t, h, drift in
                    ((0.965, 0.1, 0), (1.0, 0.266, 0), (0.994, 0.47, 0.012), (0.985, 0.64, 0.018), (0.94, 0.724, 0.02))]
            spot.tube("Built_Paint", seam, 0.005, 5, tint=RUBBER)
        spot.box("Built_Metal", (s * (half - 0.01), 0.302, -axle + 0.398), (s * (half + 0.006), 0.347, axle - 0.398), tint=ALLOY)
        for dy in (0, 0.046):
            spot.tube("Built_Gloss", [[s * half * u, 0.639 + dy, -long + d] for u, d in ((0.51, 0.052), (0.69, 0.068), (0.85, 0.114))],
                      0.018, 7, tint=(1.32, 1.23, 1.09))
    # Recessed intake behind the number plate.
    spot.box("Built_Paint", (-half * 0.63, 0.316, -long - 0.002), (half * 0.63, 0.562, -long + 0.048), tint=RUBBER)
    for y in np.linspace(0.337, 0.54, 6):
        spot.box("Built_Metal", (-half * 0.608, y, -long - 0.009), (half * 0.608, y + 0.012, -long + 0.03), tint=(0.23, 0.23, 0.26))
    for s in (-1, 1):
        # Pillars, lamps, mirrors.
        rear, front = body["cabin"][:2], body["cabin"][:2:-1]
        for (a0, low), (a1, high), r in ((*rear, 0.075), (*front, 0.05), ((-0.3, front[0][1]), (-0.36, 1.45 * body["cabin"][2][1] / 1.5), 0.045)):
            spot.tube("Built_Gloss", [[s * half * 0.9, low - 0.02, -a0], [s * half * 0.775, high - 0.05, -a1]], r, 6, tint=paint)
        spot.box("Built_Gloss", (s * half * 0.5, 0.62, -long + 0.06), (s * half * 0.88, 0.76, -long + 0.35), tint=LAMP)
        spot.box("Built_Gloss", (s * half * 0.62, 0.76, long - 0.25), (s * half * 0.9, 0.95, long - 0.02), tint=(0.35, 0.01, 0.01))
        spot.tube("Built_Gloss", [[s * half * 0.85, 0.953, -0.71], [s * (half + 0.122), 1.016, -0.677]], 0.032, tint=RUBBER)
        spot.tube("Built_Gloss", [[s * x, 1.039, -0.637] for x in (half + 0.021, half + 0.116, half + 0.195)],
                  [0.044, 0.078, 0.055], 12, tint=paint)
        spot.box("Built_Gloss", (s * (half + 0.046), 0.994, -0.58), (s * (half + 0.183), 1.082, -0.567), tint=ALLOY)
    for z in (-long - 0.012, long + 0.012):
        spot.box("Built_Paint", (-0.26, 0.42, z - 0.01), (0.26, 0.53, z + 0.01), tint=(1, 1, 1))


def caravan(spot, awning=True):
    """A white touring caravan on its corner steadies, with the striped front tent of a seasonal pitch."""
    outline = shapely.Polygon([(-2.4, 0.55), (2.1, 0.55), (2.45, 1.1), (2.2, 2.35), (1.9, 2.6), (-2.1, 2.6), (-2.45, 2.2)])
    spot.side("Built_Gloss", outline, -1.1, 2.2, tint=(0.95, 0.95, 0.92), grime=0.3)
    for s in (-1, 1):
        for z in (-1.35, 0.95):
            spot.box("Built_Gloss", (s * 1.095, 1.4, z), (s * 1.115, 1.95, z + 0.9), tint=GLASS)
        spot.box("Built_Paint", (s * 1.1, 1.05, -2.2), (s * 1.108, 1.14, 2.2), tint=(0.25, 0.3, 0.35))
        wheel(spot, s * 1.08, 0.3)
    spot.box("Built_Metal", (-0.05, 0.42, -3.4), (0.05, 0.5, -2.2), tint=(0.5, 0.5, 0.5))
    if awning:
        for k in range(8):
            z = -2 + 0.5 * k
            tint = [(0.75, 0.72, 0.62), (0.2, 0.33, 0.3)][k % 2]
            spot.quads("Built_Paint", [[[1.1, 2.5, z + 0.5], [3.5, 2.05, z + 0.5], [3.5, 2.05, z], [1.1, 2.5, z]],
                                       [[3.5, 2.05, z + 0.5], [3.5, 0, z + 0.5], [3.5, 0, z], [3.5, 2.05, z]]], tint=tint)


def boat_trailer(spot, cover=swatch("1E4E9C")):
    """An open boat under a tied cover on a galvanised trailer."""
    ahead = np.linspace(-2.5, 2.6, 16 if spot.near else 6)
    rings = []
    for a in ahead:
        full = np.clip((2.65 - a) / 2.2, 0, 1) ** 0.55 * 0.92
        turn = np.linspace(-0.35, np.pi + 0.35, 11)
        y = 0.95 + np.where(np.sin(turn) > 0, 0.42, 0.55) * np.sin(turn) * (0.35 + 0.65 * full) + 0.08 * max(a, 0)
        rings.append(np.stack([np.cos(turn) * full, y, np.full(11, -a)], 1))
    spot.loft("Built_Paint", rings, tint=cover, grime=0.3)
    back = np.array(rings[0])
    spot.mesh.add("Built_Paint", spot.world(back), np.tile(spot.axes[2], (11, 1)), np.zeros((11, 2)), np.array([[0, k, k + 1] for k in range(1, 10)]), tint=cover)
    spot.loft("Built_Gloss", [[(np.cos(t) * w, 0.42 + (1 - np.sin(-t) ** 2) * 0.05 + 0.5 * (1 + np.sin(t)), -a) for t in np.linspace(-np.pi, 0, 7)]
                              for a, w in zip(ahead, np.clip((2.6 - ahead) / 2.2, 0, 1) ** 0.6 * 0.85)], tint=(0.9, 0.9, 0.87))
    for x in (-0.5, 0.5):
        spot.box("Built_Metal", (x - 0.04, 0.4, -2.4), (x + 0.04, 0.48, 2.4), tint=(0.6, 0.6, 0.6))
        wheel(spot, np.sign(x) * 1.02, 0.5, 0.29, 0.17)
    spot.box("Built_Metal", (-0.05, 0.4, -3.7), (0.05, 0.48, -2.3), tint=(0.6, 0.6, 0.6))
    spot.box("Built_Metal", (-0.95, 0.27, 0.46), (0.95, 0.33, 0.54), tint=(0.6, 0.6, 0.6))
