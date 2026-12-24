"""Paint for birds: down, contour feathers, bills, legs, eyes and single feathers."""

import numpy as np

from birds import BILL, EYE, LEG, SKIN, WING
from patterns import Tiles, cloud, feather, mix, noise, ramp, rgb

WHITE = np.array([0.70, 0.695, 0.67])


def blank(texels, color, rough=0.75):
    n = len(texels["along"])
    return dict(color=np.tile(np.asarray(color, float), (n, 1)), height=np.zeros(n), rough=np.full(n, rough), shine=np.zeros(n))


def plume(base, edge=None, band=0.80, dark=None, bars=0, bar=None, tip=None, tip_at=0.86, half=None, mid=None, fine=0.10,
          glow=0.0, rough=0.62, **shape):
    """Draws one feather cell. `edge` rims it, `dark` fills the middle, `bars` cross it, `half` colours one vane."""

    def draw(u, v):
        cover, height, across, lines = feather(u, v, **shape)
        c = np.tile(np.asarray(base, float), (*u.shape, 1))
        rim = (np.abs(across) ** 2.6 + ramp(0.25, 1.04, v) ** 2.6) ** (1 / 2.6)
        if dark is not None:
            c = mix(c, dark, ramp(0.78, 0.45, rim + (lines - 0.5) * 0.25))
        if mid is not None:  # a paler mark inside the dark middle
            ring = np.exp(-(((rim - 0.46) / 0.07) ** 2)) * ramp(0.2, 0.5, v)
            c = mix(c, mid, ring * 0.85)
        if half is not None:
            c = mix(c, half, ramp(-0.05, 0.05, across))
        if bars:
            wave = np.sin((v * bars + np.abs(across) * 0.35 + (noise(np.stack([v * 9, across * 3], -1)) - 0.5) * 0.5) * 2 * np.pi)
            c = mix(c, bar, ramp(0.1, 0.5, wave) * 0.8)
        if tip is not None:
            c = mix(c, tip, ramp(tip_at - 0.02, tip_at + 0.02, v + (lines - 0.5) * 0.03))
        if edge is not None:
            c = mix(c, edge, ramp(band - 0.05, band + 0.06, rim + (lines - 0.5) * 0.10))
        c = c * (1 - fine + 2 * fine * lines[..., None])
        c = mix(c, c * 0.5 + 0.02, np.exp(-((across / 0.035) ** 2)) * 0.6)
        return c, cover, height * .30, rough + .10 * (lines - .5)

    return draw


def crest(base, edge):
    """A tuft of loose hair-like feathers."""

    def draw(u, v):
        strand = noise(np.stack([u * 26, v * 1.5], -1), 9)
        long = 0.55 + 0.45 * noise(np.stack([u * 16, np.zeros_like(u)], -1), 4)
        cover = ramp(0.30, 0.45, strand + 0.3 * (1 - v)) * (v < long * np.sqrt(np.clip(1 - (2 * u - 1) ** 2, 0, 1)))
        c = mix(np.asarray(base) * 1.0, edge, ramp(0.35, 0.9, v)) * (0.65 + 0.7 * strand[..., None])
        return c, cover, strand * 0.005, np.full(u.shape, 0.7)

    return draw


def web(color):
    def draw(u, v):
        fine = cloud(np.stack([u * 22, v * 40], -1), 5)
        edge = 1 - 0.10 * np.abs(np.sin(u * 2 * np.pi))
        return np.asarray(color) * (0.7 + 0.6 * fine[..., None]), np.clip((edge - v) * 30, 0, 1), fine * 0.01, np.full(u.shape, 0.35)

    return draw


def painter(spec, skin):
    """Bill, legs, eyes and wings from the colours in the spec. `skin` paints the plumage of head and body."""

    def paint(t):
        if np.all(t["region"] == SKIN):
            return skin(t)
        out = blank(t, (0.2, 0.2, 0.2))
        part = lambda region: {k: v[t["region"] == region] for k, v in t.items()}

        def put(region, look):
            chosen = t["region"] == region
            for k in out:
                out[k][chosen] = look[k]

        put(SKIN, skin(part(SKIN)))
        b = part(BILL)
        look = blank(b, spec["bill"]["color"], spec["bill"].get("rough", 0.32))
        if "paint" in spec["bill"]:
            look["color"] = spec["bill"]["paint"](b["along"], b["round"], b["place"])
        look["color"] *= (0.85 + 0.3 * cloud(b["place"] * 900))[:, None]
        # Nostril: a dark slit near the root.
        slit = np.hypot((b["along"] - 0.24) / 0.055, (np.abs(b["round"] - np.pi / 2) - 0.62) / 0.16)
        look["color"] *= ramp(0.7, 1.2, slit)[:, None] * 0.85 + 0.15
        look["height"] = ramp(0.8, 1.2, slit) * 0.0006
        put(BILL, look)
        g = part(LEG)
        look = blank(g, spec["leg"]["color"], 0.45)
        rings = np.abs(np.sin(g["along"] / spec["leg"]["thick"] * 1.6)) ** 0.3
        look["color"] *= (0.72 + 0.35 * rings * (0.7 + 0.6 * cloud(g["place"] * 500)))[:, None]
        look["height"] = rings * spec["leg"]["thick"] * 0.10
        put(LEG, look)
        e = part(EYE)
        a = e["along"]
        pupil, iris = spec.get("pupil", 0.62), np.asarray(spec.get("iris", (0.03, 0.015, 0.008)))
        look = blank(e, iris, 0.05)
        look["color"] = mix(iris * (0.7 + 0.6 * noise(np.stack([e["round"] * 9, a * 2], -1))[:, None]), (0.004, 0.004, 0.004),
                            ramp(pupil + 0.04, pupil - 0.04, a))
        look["color"] = mix(look["color"], spec.get("lid", (0.02, 0.017, 0.015)), ramp(1.10, 1.22, a))
        look["rough"] = 0.05 + 0.4 * ramp(1.2, 1.35, a)
        put(EYE, look)
        put(WING, arm(spec, part(WING)))
        if "contour" in spec:
            feathered = (t["region"] == SKIN) | (t["region"] == WING)
            out["rough"][feathered] = .86 + .09 * cloud(t["place"][feathered] * 385, 17, 2)
        return out

    return paint


def arm(spec, t):
    """Small coverts over the arm: `along` is the share of the span, `round` runs from the trailing edge over the top."""
    w = spec["wing"]
    turn = np.mod(t["round"], 2 * np.pi)
    top = turn < np.pi
    ahead = (1 - np.cos(turn)) / 2  # 0 at the trailing edge, 1 at the front
    pitch = 0.11
    tiles = Tiles(ahead, t["along"] * 2 * np.pi, lambda s: np.full_like(np.asarray(s, float), pitch), lambda s: np.full_like(np.asarray(s, float), 40 * pitch / (2 * np.pi)), 1.0, 2.2, 3)
    look = blank(t, w["above"], 0.7)
    look["color"] = np.where(top[:, None], np.asarray(w["above"], float), np.asarray(w["below"], float)) * (0.82 + 0.36 * tiles.id)[:, None]
    if "rim" in w:
        look["color"] = mix(look["color"], w["rim"], ramp(0.72, 0.95, tiles.rim) * w.get("rimmed", 0.6) * np.where(top, 1, 0.4))
    if "paint" in w:
        look["color"] = w["paint"](look["color"], t["along"], ahead, top)
    look["color"] *= (0.86 + 0.28 * tiles.barbs())[:, None]
    look["height"] = tiles.height * 0.0006
    return look


def contour(t, pitch, girth, aspect=1.0, reach=2.4, salt=0):
    return Tiles(t["along"], t["round"], pitch, girth, aspect, reach, salt)


def down(t, scale):
    """Hair-fine plumage on heads and necks, combed backwards."""
    q = np.stack([t["round"] * 9 / scale * 0.02, t["along"] / scale * 0.9, np.zeros_like(t["along"])], -1)
    return cloud(q, 11, 3)
