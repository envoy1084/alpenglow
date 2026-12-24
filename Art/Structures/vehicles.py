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


def cabin(spot, body, half, paint):
    """The window seals, pillars and roof share the same edges. A side window is wound down."""
    (back, sill), (rear, tail), (peak, high), (front, brow), (nose, belt) = body["cabin"]
    van = high > 1.75
    shoulder, roof = half * 0.915, half * (0.873 if van else 0.784)
    sill -= 0.042
    belt -= 0.042
    glass, trim = "Built_Gloss", "Built_Paint"
    top = PchipInterpolator([rear, peak, front], [tail, high, brow])
    for end, a, b, low, upper in ((-1, back, rear, sill, tail), (1, nose, front, belt, brow)):
        def screen(u, v):
            x = u * (shoulder + v * (roof - shoulder))
            bow = 1 - u * u
            return [x, low + v * (upper - low) + 0.045 * bow * v, -a + v * (a - b) - end * 0.08 * bow]
        across = np.linspace(-1, 1, 13)
        spot.loft(glass, [[screen(u, v) for u in across] for v in np.linspace(0, 1, 6)], tint=GLASS)
        for v in (0.045, 0.98):
            spot.tube(trim, [screen(u, v) for u in across], 0.019, 7, tint=RUBBER)
        if end > 0:
            for shift in (-0.95, -0.08):
                p = np.array([screen(shift + u, 0.135 + 0.035 * u) for u in np.linspace(0, 0.79, 7)])
                spot.tube(trim, p - [0, 0, 0.019], 0.012, 6, tint=RUBBER)
                spot.tube(trim, [screen(shift + 0.72, 0.03), p[3] - [0, 0, 0.023]], 0.013, 6, tint=RUBBER)
    across = np.linspace(-1, 1, 15)
    stations = np.linspace(rear - 0.081, front + 0.081, 22)
    spot.loft(glass, [[(u * roof, t + 0.046 * (1 - u * u), -a) for u in across]
                      for a, t in zip(stations, top(stations))], tint=paint)
    # Each line joins a point on the belt to the corresponding one on the roof.
    limits = [(back, rear), (back + 0.21, rear + 0.16)]
    if van or body["long"] > 4.6:
        limits.append((-1.35, -1.32))
    limits.extend([(-0.29, -0.35), (nose, front)])
    for side in (-1, 1):
        def edge(mark, v):
            a, b = mark
            low = sill + (belt - sill) * (a - back) / (nose - back)
            return [side * (shoulder + v * (roof - shoulder)), low + v * (top(b) - low), -a + v * (a - b)]
        for i, (p, q) in enumerate(zip(limits, limits[1:])):
            open_ = side < 0 and q == limits[-1]
            cuts = np.linspace(p, q, 6)
            spot.loft(glass, [[edge(mark, v) for mark in cuts] for v in (0, 0.27 if open_ else 1)],
                      tint=GLASS if i else paint)
            for v, size, tone in ((0, 0.051, paint), (0.066, 0.018, RUBBER), (0.953, 0.019, RUBBER), (1, 0.052, paint)):
                spot.tube(trim if tone is RUBBER else glass, [edge(mark, v) for mark in cuts], size, 9, tint=tone)
        for k, mark in enumerate(limits):
            size = 0.058 if k in (0, len(limits) - 1) else 0.052 if mark == limits[-2] else 0.031
            tone = RUBBER if k == 2 and len(limits) == 5 else paint
            spot.tube(glass, [edge(mark, v) for v in (0, 1)], size, 10, tint=tone)
        for z in ((0.08, 1.04, 1.89) if van else (0.08, 1.04)):
            x, y = side * 0.46, sill + (0.41 if van else 0.23)
            spot.box(trim, (x - 0.25, sill - 0.05, z), (x + 0.25, y, z + 0.126), tint=(0.052, 0.049, 0.045))
            for dx in (-0.065, 0.065):
                spot.tube("Built_Metal", [[x + dx, h, z + 0.054] for h in (y, y + 0.081)], 0.008, 6, tint=ALLOY)
            spot.box(trim, (x - 0.139, y + 0.053, z - 0.008), (x + 0.139, y + 0.208, z + 0.134), tint=RUBBER)
    wheel = np.array([[-0.42 + np.cos(t) * 0.176, sill + 0.107 + np.sin(t) * 0.131, -front - 0.146 + np.sin(t) * 0.096]
                      for t in np.linspace(0, 2 * np.pi, 22)])
    spot.tube(trim, wheel, 0.018, tint=RUBBER)
    hub = np.mean(wheel[:-1], axis=0)
    for spoke in (0, 10, 16):
        spot.tube(trim, [wheel[spoke], hub], 0.022, tint=RUBBER)
    spot.tube(trim, [hub, hub - [0, 0.136, 0.195]], 0.058, tint=RUBBER)
    spot.box(trim, (-0.66, belt - 0.072, -nose + 0.12), (0.66, belt + 0.118, -front - 0.14), tint=RUBBER)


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
    if spot.near:
        cabin(spot, body, half, paint)
    else:
        top = shell(body["cabin"], half * 0.93, body["cabin"][0][1] - 0.06, 0.8, 0.03, count)
        spot.loft("Built_Gloss", top, tint=GLASS)
        spot.loft("Built_Gloss", top[1:-1, 3:-3] + [0, 0.024, 0], tint=paint)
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
        # Lamps and mirrors.
        spot.box("Built_Gloss", (s * half * 0.5, 0.62, -long + 0.06), (s * half * 0.88, 0.76, -long + 0.35), tint=LAMP)
        spot.box("Built_Gloss", (s * half * 0.62, 0.76, long - 0.25), (s * half * 0.9, 0.95, long - 0.02), tint=(0.35, 0.01, 0.01))
        x, y, z = half, body["cabin"][-1][1] + 0.075, 0.32 - body["cabin"][-1][0]
        spot.tube("Built_Gloss", [[s * x * 0.85, y - 0.102, z - 0.08], [s * (x + 0.122), y - 0.03, z]], 0.032, tint=RUBBER)
        spot.tube("Built_Gloss", [[s * (x + offset), y, z] for offset in (0.021, 0.116, 0.195)],
                  [0.044, 0.078, 0.055], 12, tint=paint)
        spot.box("Built_Gloss", (s * (x + 0.046), y - 0.045, z + 0.057), (s * (x + 0.183), y + 0.043, z + 0.07), tint=ALLOY)
        if kind == "van":
            spot.box("Built_Paint", (s * x * 0.947, 0.302, -1.28), (s * x, 0.476, 1.28), tint=(0.06, 0.065, 0.072))
            spot.tube("Built_Paint", [[s * x, 0.92, d] for d in (0.394, 1.838)], 0.029, 7, tint=RUBBER)
            spot.box("Built_Paint", (s * 0.156, 0.28, -long - 0.012), (s * 0.851, 0.592, -long + 0.137), tint=RUBBER)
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
