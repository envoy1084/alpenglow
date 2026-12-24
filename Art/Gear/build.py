"""Models the gear that has no Blender source: bow lantern, stern flag, fishing rod, wing blades, Greenland paddle.
Also the legs that show when the spray deck is off.

python Art/Gear/build.py
Writes Assets/Models/ExtraGear, Legs, PaddleWing and PaddleGreenland, each with its Far version. Part names as in export.py.
Boat axes: X right, Y up, -Z towards the bow. Paddle axes: X towards the right blade, Z out of the power face.
"""

import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "Waterfront"))
from mesh import Mesh, shift, spin, unit, write_model  # noqa: E402

MODELS = HERE.parents[1] / "Assets/Models"
BRASS, BLACK, GLASS = (0.55, 0.30, 0.09), (0.02, 0.02, 0.022), (1.0, 0.62, 0.28)
RED, WHITE, CORK = (0.70, 0.015, 0.02), (0.88, 0.88, 0.86), (0.44, 0.27, 0.13)
NOWHERE = (0.0, 0.0, 0.0)


def lantern(m):
    """A small storm lantern lashed to the foredeck behind the bow toggle."""
    sides = 10 if m.far else 28
    m.part = ("+Lantern", NOWHERE)
    with m.at(shift(0, 0.2405, -1.84), spin(-5, "x")):
        m.lathe("Paint", [(0, 0), (0.040, 0), (0.042, 0.004), (0.042, 0.018), (0.034, 0.024), (0.026, 0.026)],
                sides, BRASS)
        m.lathe("Paint", [(0.027, 0.084), (0.040, 0.086), (0.041, 0.090), (0.024, 0.104), (0.013, 0.108),
                          (0.013, 0.116), (0, 0.118)], sides, BRASS)
        for turn in np.radians([45, 135, 225, 315]):
            x, z = 0.0345 * np.cos(turn), 0.0345 * np.sin(turn)
            m.tube("Paint", [[x, 0.018, z], [x, 0.088, z]], 0.0016, 6, BRASS)
        arc = np.linspace(-0.2, np.pi + 0.2, 7 if m.far else 21)
        m.tube("Paint", [[0.040 * np.cos(a), 0.094 + 0.052 * np.sin(a), 0] for a in arc], 0.0016, 6, BRASS)
        # Two turns of cord over the foot hold it to the deck.
        for z in (-0.030, 0.030):
            span = np.linspace(-1, 1, 9 if m.far else 25)
            m.tube("Paint", [[x * 0.058, 0.0245 - 0.034 * abs(x) ** 3, z] for x in span], 0.0024, 6, BLACK)
        m.part = ("Lamp+Lantern", NOWHERE)
        m.lathe("Paint", [(0.024, 0.025), (0.030, 0.040), (0.031, 0.056), (0.028, 0.072), (0.023, 0.085)], sides, GLASS)


def flag(m):
    """A square flag on a raked staff, held still in a light breeze from ahead."""
    m.part = ("+Flag", NOWHERE)
    foot, lean = np.array([0, 0.158, 1.885]), unit(np.array([0, 1, 0.34]))
    m.tube("Timber", [foot, foot + lean * 0.46], 0.0045, 8, (0.75, 0.55, 0.36))
    m.tube("Paint", [foot - lean * 0.004, foot + lean * 0.05], 0.0085, 10, BLACK)
    size, top = 0.22, foot + lean * 0.45

    def cloth(across, down, lift):
        """A place on the cloth, both ways from 0 to 1, and off its middle by `lift`."""
        wave = 0.017 * across * np.sin(across * 7.5 + down * 1.6)
        sag = 0.035 * across**2
        return top - lean * size * down + np.array([wave + lift, -sag, size * across])

    def sheet(tint, a, b, c, d, lift):
        n = 6 if m.far else 26
        points = [[cloth(x, y, lift) for x in np.linspace(a, b, n)] for y in np.linspace(c, d, n)]
        m.grid("Canvas", points, tint)

    sheet(RED, 0, 1, 0, 1, 0)
    for lift in (-0.0009, 0.0009):
        # Arms a sixth longer than they are wide.
        sheet(WHITE, 0.1875, 0.8125, 0.40625, 0.59375, lift)
        sheet(WHITE, 0.40625, 0.59375, 0.1875, 0.8125, lift)


def rod(m):
    """A spinning rod in a holder behind the seat, leaning out over the starboard quarter."""
    m.part = ("+FishingRod", NOWHERE)
    foot, way = np.array([0.185, 0.128, 0.53]), unit(np.array([0.16, 0.86, 0.48]))
    side = unit(np.cross(way, [0, 1, 0]))
    under = np.cross(side, way)

    def at(along, out=0.0):
        return foot + way * along + under * out

    m.tube("Paint", [at(-0.01), at(0.17)], 0.019, 16, BLACK)
    m.tube("Paint", [at(0.16), at(0.40)], 0.0125, 14, CORK)
    bend = np.linspace(0, 1, 8 if m.far else 22)
    blank = [at(0.38 + 1.42 * t, 0.10 * t**3) for t in bend]
    for a, b, radius in zip(blank, blank[1:], 0.0052 * (1 - bend[:-1]) + 0.0011):
        m.tube("Paint", [a, b], radius, 8, (0.03, 0.045, 0.04))
    for t in (0.08, 0.27, 0.46, 0.64, 0.80, 0.93, 1.0):
        centre, size = at(0.38 + 1.42 * t, 0.10 * t**3), 0.013 * (1 - t) + 0.004
        turn = np.linspace(0, 2 * np.pi, 13)
        ring = [centre + under * (size + size * np.cos(a)) + side * size * np.sin(a) for a in turn]
        m.tube("SteelZinc", ring, 0.0009, 5, closed=True)
    # The reel hangs below the grip: foot, body, spool, bail and crank.
    m.tube("Paint", [at(0.30, 0.010), at(0.30, 0.062)], 0.005, 8, BLACK)
    m.tube("Paint", [at(0.265, 0.066), at(0.31, 0.066)], 0.021, 16, BLACK)
    m.tube("SteelZinc", [at(0.31, 0.066), at(0.345, 0.066)], 0.019, 18)
    m.tube("Paint", [at(0.316, 0.066), at(0.338, 0.066)], 0.0205, 18, (0.55, 0.72, 0.30))
    crank = at(0.285, 0.066)
    m.tube("SteelZinc", [crank, crank + side * 0.045, crank + side * 0.047 - way * 0.045], 0.003, 6)
    m.tube("Paint", [crank + side * 0.043 - way * 0.045, crank + side * 0.070 - way * 0.045], 0.007, 10, BLACK)


def legs(m):
    """Waist, thighs and shins in dark trousers, knees out under the deck. The paddler's own body ends at the vest."""
    m.part = ("+Legs", NOWHERE)

    def limb(path, radii, steps):
        t, s = np.linspace(0, 1, len(path)), np.linspace(0, 1, 5 if m.far else steps)
        smoothed = [np.interp(s, t, np.array(path)[:, i]) for i in range(3)]
        kernel = np.ones(5) / 5
        if not m.far:
            smoothed = [np.convolve(np.pad(c, 2, mode="edge"), kernel, "valid") for c in smoothed]
        m.tube("Canvas", np.stack(smoothed, 1), np.interp(s, t, radii), 20, (1, 1, 1))

    with m.at(np.diag([1.42, 1, 1, 1])):
        limb([[0, -0.03, 0.13], [0, 0.10, 0.13], [0, 0.22, 0.12], [0, 0.36, 0.105]], [0.085, 0.118, 0.110, 0.106], 14)
    for side in (-1, 1):
        limb([[side * 0.085, 0.045, 0.12], [side * 0.125, 0.095, -0.10], [side * 0.165, 0.150, -0.33],
              [side * 0.155, 0.105, -0.55], [side * 0.125, 0.030, -0.80]], [0.088, 0.080, 0.063, 0.052, 0.040], 26)


def loft(m, skin, stations, tint, sides):
    """A solid through oval sections. Each: x, half height, half thickness, edges bent forward, middle y and z."""
    turn = np.linspace(0, 2 * np.pi, sides + 1)
    rows = []
    for x, tall, thick, camber, y, z in stations:
        # Thin edges and a round middle.
        rows.append(np.stack([
            np.full_like(turn, x), y + tall * np.cos(turn), z + camber * np.cos(turn) ** 2 + thick * np.sin(turn)], 1))
    flip = stations[-1][0] < stations[0][0]
    m.grid(skin, rows, tint, closed=True, flip=not flip)


def smooth(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def wing_blade(m, side):
    m.part = ("Right" if side > 0 else "Left", NOWHERE)
    stations = []
    for t in np.r_[np.linspace(0, 0.94, 12 if m.far else 36), 0.965, 0.985, 0.996, 1.0]:
        neck = smooth((t - 0.03) / 0.42)
        tip = np.sqrt(max(0, 1 - max(0, (t - 0.80) / 0.20) ** 2.4))
        # The lower edge is fuller than the upper one, so it enters the water long and leaves it short.
        tall = (0.0155 + (0.0825 - 0.0155) * neck) * tip
        thick = (0.0155 + (0.0032 - 0.0155) * smooth(t / 0.30)) * max(tip, 0.02)
        stations.append((side * (0.605 + 0.495 * t), max(tall, 1e-4), max(thick, 1e-4), 0.036 * neck * tip**2,
                         -0.012 * neck, -0.020 * neck + 0.020 * t**2))
    loft(m, "Paint", stations, (1, 1, 1), 16 if m.far else 44)


def greenland(m):
    sides, count = (10, 12) if m.far else (28, 40)
    m.part = ("Shaft", NOWHERE)
    loft(m, "Timber", [(x, 0.0185, 0.0150, 0, 0, 0) for x in np.linspace(-0.37, 0.37, 9)], (1, 1, 1), sides)
    for side in (1, -1):
        m.part = ("Right" if side > 0 else "Left", NOWHERE)
        stations = []
        for t in np.r_[np.linspace(0, 0.95, count), 0.968, 0.984, 0.994, 1.0]:
            shoulder = smooth(t / 0.075)
            tip = np.sqrt(max(0, 1 - max(0, (t - 0.93) / 0.07) ** 2.2))
            tall = (0.0185 + (0.0275 - 0.0185) * shoulder + 0.0165 * smooth((t - 0.05) / 0.85)) * tip
            thick = (0.0150 - 0.0100 * smooth(t / 0.85)) * max(tip, 0.02)
            stations.append((side * (0.368 + 0.732 * t), max(tall, 1e-4), max(thick, 1e-4), 0, 0, 0))
        loft(m, "Timber", stations, (1, 1, 1), sides)


def worn(m, skins):
    """The groups with the skins of the kayak's own set in place of the kit's, by (skin, tint)."""
    return {(part, origin, *skins.get(skin, (skin, tint))): made for (part, origin, skin, tint), made in m.groups.items()}


def save(name, build, skins=None):
    for far, suffix in ((False, ""), (True, "Far")):
        mesh = Mesh(far)
        build(mesh)
        print("MODEL", name + suffix, *write_model(MODELS / f"{name}{suffix}.model", worn(mesh, skins or {})))


if __name__ == "__main__":
    save("ExtraGear", lambda m: (lantern(m), flag(m), rod(m)))
    save("Legs", legs, {"Shore_Canvas": ("Gear_Nylon", (0.8, 0.85, 1.0))})
    save("PaddleWing", lambda m: [wing_blade(m, side) for side in (1, -1)],
         {"Shore_Paint": ("Paddle_Carbon", (1.0, 1.0, 1.0))})
    # The rowing boats' varnished mahogany, lightened to oiled cedar.
    save("PaddleGreenland", greenland, {"Shore_Timber": ("Boats_Timber", (1.75, 2.3, 2.5))})
