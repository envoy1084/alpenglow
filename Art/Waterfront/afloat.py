"""Small craft, buoys and the bathing raft. Y = 0 is each one's own waterline."""

import numpy as np

import fishing_gear
from chandlery import fender, mooring_eye, outboard, plaque, whipping, wheel_reel
from fittings import HEMP_LINE, ZINC, arc, cleat, coil, ladder, ring, sag
from hulls import Hull, curve
from jetties import planks
from lettering import spot
from mesh import shift, spin

WHITE, BLACK, VARNISH = (0.95, 0.95, 0.93), (0.035, 0.035, 0.04), (1.05, 0.52, 0.22)
BLUE_COVER = (0.035, 0.10, 0.36)


def motor_hull():
    return Hull(5.6, curve((-1, 0.03), (-0.85, 0.40), (-0.5, 0.86), (0, 1.04), (0.6, 1.04), (1, 0.97)),
                curve((-1, 0.10), (-0.8, -0.16), (-0.4, -0.29), (0.3, -0.30), (1, -0.24)),
                curve((-1, 0.92), (-0.4, 0.74), (0.3, 0.64), (1, 0.62)), full=0.62, flare=0.10)


def motorboat(m):
    """A 5.6 m runabout asleep under a blue cover, motor tilted, fenders out."""
    h = motor_hull()
    h.strakes(m, "Varnish", (1, .94, .88), 10, lap=.002)
    for sign in (-1, 1):
        h.side(m, "Paint", (0.92, 0.91, 0.85), 0.0, 0.39, sign, 0.007)
        h.side(m, "Chrome", WHITE, 0.76, 0.785, sign, 0.009, rows=3)
    h.stem(m, "Chrome", WHITE)
    h.rim(m, "Chrome", WHITE, .038, .034, .98, -.004)
    h.deck(m, "Varnish", WHITE, -1, -.26, .99, .05)
    h.transom(m, "Varnish", (1, .96, .93))
    plaque(m, "Elva", (.55, .32, 2.808), .44)
    # The cover: over a ridge pole, sinking between the bows, laced below the rail.
    n, k = (9, 9) if m.far else (90, 49)
    s, a = np.meshgrid(np.linspace(-.285, 1.008, n), np.linspace(-1, 1, k), indexing="ij")
    c = np.clip(s, -1, 1)
    edge = h.point(c, np.full_like(c, 0.99))
    ridge = np.interp(c, [-.285, -.15, .3, .65, 1], [.37, .46, .38, .32, .12])
    q = np.abs(a)
    skirt = np.clip((q - 0.86) / 0.14, 0, 1)
    across = np.minimum(q / 0.86, 1)
    pockets = 0.045 * np.sin((s + 1) * np.pi * 3.5) ** 2 * np.sin(across * np.pi)
    folds = 0.010 * np.sin(s * 34 + 5 * across) * across**2 + 0.006 * np.sin(s * 71 - a * 6)
    y = edge[..., 1] + ridge * (1 - across**1.35) - pockets + folds * (1 - skirt * 0.3) + 0.03 - 0.16 * skirt
    x = np.sign(a) * (edge[..., 0] * across**0.9 + 0.052 * np.clip(across * 4 - 3, 0, 1) + 0.009 * np.sin(s * 40) * skirt)
    cover = np.stack([x, y, s * 2.8 - .02], 2)
    m.grid("Canvas", cover, BLUE_COVER)
    for i in (0, -1):
        end = cover[i]
        foot = np.minimum(end[:, 1], edge[i, :, 1] - .01)
        bottom = np.stack([end[:, 0], foot, end[:, 2]], 1)
        if i == 0:
            bottom[:, 2] -= .154
            bottom[:, 0] *= .929
            bottom[:, 1] += .027
        m.grid("Window" if i == 0 else "Canvas", np.stack([bottom, end]),
               WHITE if i == 0 else BLUE_COVER, flip=i == -1)
        m.tube("Chrome" if i == 0 else "Canvas", end, .014, 9, WHITE if i == 0 else BLUE_COVER)
        if i == 0:
            m.tube("Chrome", bottom, .015, 9)
            for j in (0, len(end) // 2, -1):
                m.tube("Chrome", [bottom[j], end[j]], .012, 8)
    if not m.far:
        for x0 in np.arange(-.75, .751, .125):
            places = np.linspace(-.998, -.344, 50)
            deck = h.point(places, .99)
            deck = deck[deck[:, 0] > abs(x0) + .015]
            profile = deck[:, 1] + .051 - .05 * (x0 / deck[:, 0])**2
            m.tube("Paint", np.stack([np.full_like(profile, x0), profile, deck[:, 2]], 1), .003, 6, WHITE)
        for sign in (-1, 1):
            cleat(m, .49 * sign, .788, -1.24, 0, HEMP_LINE)
    if not m.far:
        for edge in (0, -1):
            seam = np.stack([x[:, edge], y[:, edge], s[:, edge] * 2.8 - .02], 1)
            m.rope(seam, .006, WHITE)
            line = []
            for i, eye in enumerate(seam[3:-2:3]):
                side = np.sign(eye[0])
                snap = eye + [.005 * side, .012, 0]
                m.tube("Chrome", [snap, snap + [.008 * side, 0, 0]], .012, 10)
                line.append(snap + [.009 * side, 0, 0])
                if i % 2:
                    line.append(eye + [.005 * side, -.06, .07])
            m.rope(line, .0035, WHITE)
    outboard(m, 2.83, 0.55, 1.05, 32)
    for sign in (-1, 1):
        for place in (-0.25, 0.45):
            p = h.point(place, 0.9)
            at = np.array([sign * (p[0] + .13), .271, p[2]])
            anchor = h.point(place, .97) * [sign, 1, 1]
            fender(m, at, anchor)
            m.tube("Chrome", [anchor, anchor + [.05 * sign, 0, 0]], .019, 12)
    bow = h.point(-0.86, 1.0)
    cleat(m, 0, bow[1] + 0.05, bow[2] + 0.02)
    ring_place = h.point(-0.99, 0.55)
    m.tube(ZINC, arc(0, ring_place[1], ring_place[2] - 0.05, 0.03, 0, 360, 13, "zy"), 0.006, 6, closed=True)
    for sign in (-1, 1):
        p = h.point(-0.55, 0.68)
        q_ = h.point(-0.45, 0.68)
        turn = np.degrees(np.arctan2((q_ - p)[0], (q_ - p)[2]))
        with m.at(shift(sign * (p[0] + 0.022), p[1] + 0.0, p[2]), spin(sign * (90 + turn)), spin(-13, "x")):
            m.sign(spot("number"), 0, 0, 0.0, 0.55, 0.144)


def dinghy(m):
    """A 4.8 m clinker sailing dinghy in varnish: spruce mast, tan sail furled on the boom, foredeck and thwarts."""
    h = Hull(4.8, curve((-1, 0.02), (-0.85, 0.27), (-0.5, 0.65), (0, 0.87), (0.5, 0.82), (1, 0.55)),
             curve((-1, 0.18), (-0.88, -0.10), (-0.4, -0.19), (0.3, -0.20), (1, -0.08)),
             curve((-1, 0.74), (-0.3, 0.52), (0.3, 0.46), (1, 0.55)), full=0.60)
    wood, light = VARNISH, (1.3, 0.8, 0.42)
    h.strakes(m, "Varnish", (1, 1.25, 1.34), 9, within=(1, 1.34, 1.52))
    plaque(m, "Silber", (.275, .345, 2.407), .36)
    for sign in (-1, 1):
        h.side(m, "Paint", (0.09, 0.14, 0.12), 0.0, 0.50, sign, 0.0165)
    h.stem(m, "Deck", light)
    h.transom(m, "Deck", (0.7, 0.26, 0.11))
    h.rim(m, "Deck", light, 0.055, 0.04, 1.0, 0.004)
    h.rim(m, "Rope", WHITE, 0.025, 0.03, 0.96, 0.03, scale=0.1)
    h.deck(m, "Deck", light, -0.985, -0.42, 0.99, 0.05)
    m.box("Deck", 0, 0.575, -1.0, 1.35, 0.09, 0.025, wood, board=2)
    if not m.far:
        for s in np.linspace(-0.4, 0.94, 22):
            t = np.linspace(0.03, 0.97, 9)
            p = h.point(np.full(9, s), t) - [0.014, 0, 0]
            ribs = np.concatenate([(p * [-1, 1, 1])[::-1], p])
            m.tube("Deck", ribs, 0.011, 5, light, scale=2)
    for k in range(-3, 4):
        m.box("Varnish", k * .113, .031, .445, .108, .023, 3.1 - .053 * abs(k), light, board=k + 3)
    for z, y in ((-0.2, 0.30), (0.85, 0.30), (1.85, 0.36)):
        w = h.point(z / 2.4, 0.6)[0] * 2 + 0.02
        m.box("Deck", 0, y, z, w, 0.028, 0.24, light, board=1)
        for sign in (-1, 1):
            m.beam("Deck", (sign * (w / 2 - 0.05), y + 0.02, z), (sign * (w / 2 + 0.02), y + 0.15, z), 0.03, 0.05, wood, board=4)
    m.box("Deck", 0, 0.08, 0.05, 0.055, 0.45, 1.1, wood, board=3)
    # Spars and rigging.
    foot, head = np.array([0, -0.12, -1.02]), np.array([0, 5.95, -0.86])
    t = np.linspace(0, 1, 9)[:, None]
    m.tube("Deck", foot + (head - foot) * t, 0.036 - 0.016 * t[:, 0] ** 2, 14, light, scale=2)
    boom = np.array([[0, 0.98, -0.95], [0, 1.03, 1.95]])
    m.tube("Deck", boom, 0.024, 12, light, scale=2)
    n = 5 if m.far else 60
    s = np.linspace(0, 1, n)
    a = np.linspace(0, 2 * np.pi, 7 if m.far else 25)
    swell = (0.075 + 0.055 * np.sin(np.pi * s**0.7) + 0.012 * np.sin(s * 44))[:, None]
    crease = 1 + 0.10 * np.sin(a * 4 + s[:, None] * 9) + 0.05 * np.sin(a * 9 - s[:, None] * 21)
    roll = np.stack([swell * crease * np.cos(a) * 0.75, 1.10 + swell * crease * np.sin(a) * 0.9 + 0.05 * s[:, None], np.broadcast_to(-0.86 + 2.7 * s[:, None], (n, len(a)))], 2)
    m.grid("Canvas", roll, (0.62, 0.20, 0.10), closed=True)
    for end in (0, -1):
        m.disc("Canvas", roll[end, :-1], [0, 0, -1 if end == 0 else 1], (.47, .13, .07))
    if not m.far:
        for k in np.linspace(5, n - 6, 6).round().astype(int):
            z = roll[k, 0, 2]
            bottom = .98 + .05 * (z + .95) / 2.9
            # The gasket takes a turn under the spar. A circular loop hangs loose near the ends.
            upper = roll[k, :13] + np.stack([.008 * np.cos(a[:13]), .008 * np.sin(a[:13]), np.zeros(13)], 1)
            around = arc(0, bottom, z, .031, 180, 360, 10)
            m.rope(np.vstack([upper, around, upper[0]]), .005, WHITE, closed=True)
            m.rope([[.019, bottom, z], [.043, bottom - .053, z + .012], [.051, bottom - .064, z + .045]],
                   .0045, WHITE)
    hound = np.array([0, 5.0, -0.89])
    for sign in (-1, 1):
        chain = h.point(-0.33, 1.0) * [sign, 1, 1]
        m.tube(ZINC, [hound, chain], 0.0022, 5)
        m.box(ZINC, chain[0], chain[1] - 0.05, chain[2], 0.006, 0.16, 0.025)
    m.tube(ZINC, [hound, h.point(-0.99, 1.0)], 0.0022, 5)
    m.rope(sag((0, 5.8, -0.83), (0, 1.1, -0.90), 0.0), 0.004, WHITE)
    m.rope([[0, 1.0, 1.7], [.05, .54, 2.405]], .005, WHITE)
    if not m.far:
        m.tube(ZINC, arc(.08, .521, 2.38, .035, 0, 180, 12), .006, 8)
        for y in (.17, .47):
            m.box("SteelZinc", 0, y, 2.417, .19, .053, .035)
            for x in (-.071, .071):
                m.bolt(x, y, 2.435, .008, "z", "SteelZinc")
            m.tube("SteelZinc", [[0, y + dy, 2.445] for dy in (-.049, .049)], .022, 12)
    # Rudder lifted, tiller lashed amidships.
    m.box("Deck", 0, 0.38, 2.47, 0.028, 0.75, 0.26, wood, board=6)
    m.beam("Deck", (0, 0.68, 2.42), (0, 0.74, 1.45), 0.03, 0.035, light, board=0)
    coil(m, 0.3, 0.316, -0.2, 0.11, 4, 0.006, WHITE)
    if not m.far:
        for sign in (-1, 1):
            cleat(m, sign * .29, .595, -1.13, 0, HEMP_LINE)
            m.rope([[0, 5.79, -.83], [sign * .29, .65, -1.13], [sign * .26, .39, -.73]], .0045, HEMP_LINE)
        whipping(m, [0, 1.21, -.984], .04, .073)


def fishing(m):
    """A lake fisher's 7.4 m aluminium boat: net roller, crates, a heap of gill net with its floats and a small console."""
    h = Hull(7.4, curve((-1, 0.32), (-0.9, 0.55), (-0.5, 0.95), (0, 1.06), (1, 1.02)),
             curve((-1, 0.36), (-0.75, -0.06), (-0.4, -0.20), (1, -0.20)),
             curve((-1, 0.86), (-0.3, 0.66), (1, 0.60)), full=0.36)
    grey = (0.95, 0.97, 1.0)
    h.shell(m, "SteelZinc", grey, within=(0.75, 0.76, 0.78))
    h.transom(m, "SteelZinc", grey)
    h.rim(m, "SteelZinc", grey, 0.09, 0.05, 1.0, 0.0)
    h.rim(m, "Paint", (0.05, 0.12, 0.30), 0.03, 0.09, 0.90, 0.012)
    h.stem(m, "SteelZinc", grey)
    fishing_gear.sole(m, h)
    if not m.far:
        fishing_gear.console(m)
        wheel_reel(m)
    plaque(m, "Flosse", (-.53, .34, 3.707), .57)
    # Net roller over the bow.
    for side in (-0.42, 0.42):
        m.beam("SteelZinc", (side, 0.75, -3.2), (side, 1.16, -3.3), 0.04, 0.06)
    with m.at(shift(0, 1.16, -3.3), spin(90, "z")):
        m.lathe("Paint", [(0.02, -0.4), (0.13, -0.4), (0.13, -0.38), (0.07, -0.3), (0.06, 0), (0.07, 0.3), (0.13, 0.38), (0.13, 0.4), (0.02, 0.4)], 18, BLACK)
    # Nets and cork line lie below the drum.
    with m.at(shift(.16, .044, -1.45)):
        fishing_gear.gill_net(m)
    for i, (x, y, z, tint) in enumerate(((-0.55, 0.12, -0.1, (0.05, 0.16, 0.42)), (-0.55, 0.40, -0.1, (0.05, 0.16, 0.42)), (0.35, 0.12, 0.0, (0.5, 0.5, 0.48)))):
        with m.at(shift(x, y + .056, z), spin(i * 4 - 3)):
            for side in (-1, 1):
                m.box("Paint", side * 0.29, 0, 0, 0.02, 0.26, 0.4, tint)
                m.box("Paint", 0, 0, side * 0.19, 0.6, 0.26, 0.02, tint)
            m.box("Paint", 0, -0.11, 0, 0.58, 0.02, 0.38, tint)
            m.box("Concrete", 0, 0.0, 0, 0.55, 0.12, 0.35, (1.5, 1.6, 1.7), 0.03)
    m.box("Paint", 0.55, 0.42, 1.5, 0.6, 0.95, 0.42, (0.8, 0.82, 0.82), 0.03)
    m.box("Window", 0.55, 1.02, 1.36, 0.56, 0.34, 0.012)
    with m.at(shift(0.55, 0.78, 1.74), spin(65, "x")):
        m.tube("Paint", arc(0, 0, 0, 0.15, 0, 360, 25, "xz"), 0.012, 8, BLACK, closed=True)
        for k in range(3):
            m.tube(ZINC, [[0, 0, 0], [0.14 * np.cos(k * 2.09), 0, 0.14 * np.sin(k * 2.09)]], 0.008, 6)
    m.box("Deck", -0.2, 0.34, 2.55, 1.6, 0.035, 0.32, board=2)
    if not m.far:
        for x in (-.73, .42):
            m.box("SteelZinc", x, .184, 2.55, .042, .29, .24)
            for z in (2.45, 2.65):
                m.bolt(x, .359, z, .007, skin="SteelZinc")
    m.lathe_at("Paint", (-0.6, .04, 1.7), [(0.0, 0), (0.13, 0), (0.15, 0.3), (0.155, 0.3), (0.135, 0.02), (0, 0.02)], 16, (0.5, 0.05, 0.03))
    outboard(m, 3.72, 0.52, 1.25)
    coil(m, -0.32, .04, -2.24, 0.2, 6, 0.009, HEMP_LINE)
    with m.at(shift(0, 0.66, 3.1)):
        m.tube(ZINC, [[0.9, 0, 0], [0.9, 1.6, 0]], 0.018, 8)
        m.ball("Paint", 0.9, 1.65, 0, 0.06, WHITE)


def raft(m):
    """The bathing raft: 3.6 m square of larch on drums, with a ladder and mooring eyes."""
    deck, half = 0.46, 1.8
    planks(m, -half, half, -half, half, deck, (-1.6, 0, 1.6), width=0.145, thick=0.038)
    for x in (-1.6, 0, 1.6):
        m.box("Timber", x, deck - 0.10, 0, 0.10, 0.13, 3.5, (0.7, 0.7, 0.7))
    for z in (-1.72, 1.72):
        m.box("Timber", 0, deck - 0.115, z, 3.6, 0.16, 0.07, (0.8, 0.8, 0.8))
    for x in (-0.8, 0.8):
        for z in (-1.2, 0, 1.2):
            with m.at(shift(x, 0.04, z), spin(90, "z")):
                m.lathe("Paint", [(0, -0.45), (0.27, -0.45), (0.29, -0.43), (0.285, -0.16), (0.3, -0.15), (0.3, -0.13), (0.285, -0.12), (0.285, 0.12), (0.3, 0.13), (0.3, 0.15), (0.285, 0.16), (0.29, 0.43), (0.27, 0.45), (0, 0.45)], 22, (0.04, 0.13, 0.33))
    with m.at(shift(0, 0, 1.76)):
        ladder(m, 0, 0.0, deck, -1.0)
    for x in (-1.5, 1.5):
        for z in (-1.5, 1.5):
            m.tube(ZINC, arc(x, deck + 0.015, z, 0.045, 0, 180, 9, "xy"), 0.007, 6)
    ring(m, 0.9, deck - 0.1, 1.75)


def buoy_yellow(m):
    """A 60 cm buoy that fences off the bathing water."""
    m.ball("Paint", 0, 0.12, 0, 0.30, (0.98, 0.62, 0.02), 16 if m.far else 60)
    mooring_eye(m, .42, .079)
    m.tube("Paint", arc(0, 0.12, 0, 0.30, 0, 360, 41, "xz"), 0.006, 6, (0.9, 0.55, 0.02), closed=True)
    m.lathe_at("Paint", (0, 0.40, 0), [(0.06, 0), (0.05, 0.05), (0.05, 0.05), (0, 0.05)], 16, BLACK)
    m.tube(ZINC, arc(0, 0.45, 0, 0.04, 0, 180, 11, "xy"), 0.008, 8)
    m.lathe_at("Paint", (0, -0.24, 0), [(0, -0.05), (0.05, -0.04), (0.06, 0.05)], 12, BLACK)


def buoy_mooring(m):
    """A white mooring buoy with a blue band and a ring on top."""
    steps = 20 if m.far else 64
    m.lathe("Paint", [(0, -0.30), (0.08, -0.29), (0.2, -0.16), (0.246, 0.0), (0.249, 0.07)], steps, WHITE)
    m.lathe("Paint", [(0.249, 0.07), (0.25, 0.10), (0.246, 0.16)], steps, (0.03, 0.10, 0.36))
    m.lathe("Paint", [(0.246, 0.16), (0.22, 0.25), (0.14, 0.32), (0.06, 0.345), (0, 0.35)], steps, WHITE)
    mooring_eye(m, .35, .097)
    if not m.far:
        for y, radius in ((.07, .249), (.16, .246)):
            m.tube("Paint", arc(0, y, 0, radius, 0, 360, 65, "xz"), .0045, 7, WHITE, closed=True)
        # A round turn through the steel ring and a stopper in its loose end.
        m.rope([[0, .44, 0], [0, .47, .054], [0, .505, .008], [0, .498, -.022], [0, .44, -.034],
                [.008, .427, .024], [.021, .41, .053], [.037, .385, .067]], .007, HEMP_LINE)
        a = np.linspace(.42, 5.92, 70)
        knot = np.stack([np.sin(a) + 2 * np.sin(2 * a), np.cos(a) - 2 * np.cos(2 * a), -np.sin(3 * a)], 1)
        m.rope([.036, .382, .069] + knot * .010, .0065, HEMP_LINE)
    m.tube(ZINC, [[0, 0.33, 0], [0, 0.39, 0]], 0.012, 12)
    m.tube(ZINC, arc(0, 0.44, 0, 0.05, 0, 360, 21, "xy"), 0.009, 8, closed=True)


def mooring_line(drop):
    """One metre of line along -Z with its slack. The game stretches it between its ends."""
    def build(m):
        t = np.linspace(0, 1, 15)
        m.tube("Rope", np.stack([0 * t, -4 * drop * t * (1 - t), -t], 1), [0.008] * 15, 7, WHITE, scale=0.03, around=1, caps=False)
    return build


def mark(m):
    """No passage: a red and white board on a pile, off the bathing water."""
    m.pile(0, 0, 0.12, -6, 2.6)
    for turn in (0, 180):
        with m.at(spin(turn)):
            m.box("Paint", 0, 2.05, 0.15, 1.0, 1.0, 0.02, WHITE)
            for y in (1.72, 2.38):
                m.box("Paint", 0, y, 0.163, 1.0, 0.34, 0.006, (0.62, 0.02, 0.02), 0)
            m.box("Timber", 0, 2.05, 0.125, 0.12, 1.0, 0.04)


def tow_line(m):
    """A short tow line on the kayak's back deck: coiled, whipped, with a clip at the end. In the kayak's own axes."""
    floating = (0.95, 0.62, 0.03)
    a = np.linspace(0, 2 * np.pi * 5, 21 if m.far else 200)
    turn = np.floor(a / (2 * np.pi))
    r = 0.060 + 0.0035 * np.sin(a * 2.7 + turn)
    x, z = 0.055 * np.sign(np.cos(a)) * np.abs(np.cos(a)) ** 0.8 + 0.2 * (r - 0.06), 1.35 * r * np.sin(a)
    m.rope(np.stack([-0.04 + x * 1.1, 0.222 + turn * 0.0062 + 0.002 * np.sin(a * 5), 0.47 + z], 1), 0.0034, floating)
    for side in (-1, 1):
        with m.at(shift(-0.04 + side * 0.058, 0.234, 0.47), spin(90, "x")):
            m.lathe("Paint", [(0.017, -0.012), (0.0185, 0), (0.017, 0.012)], 14, BLACK)
    m.rope(sag((0.02, 0.232, 0.52), (0.105, 0.212, 0.42), 0.012), 0.0034, floating)
    clip = np.linspace(0, 2 * np.pi, 25)
    m.tube(ZINC, np.stack([0.125 + 0.016 * np.cos(clip), np.full(25, 0.210), 0.40 + 0.034 * np.sin(clip)], 1), 0.0038, 8, closed=True)
