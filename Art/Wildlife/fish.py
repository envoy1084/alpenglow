"""Build the fish of Lake Brienz. A body lofted from its side outline, and fins as thin skins on rays.

Snout at -Z, half the length in front of the origin. Lengths in the tables are shares of the total length.
"""

import sys

import numpy as np
from scipy.interpolate import PchipInterpolator

import atlas
from atlas import cell_uv
from patterns import cloud, lattice, mix, noise, ramp, rgb
from surface import Mesh, unit

BODY, EYE, FIN = range(3)
# Strip cells.
DORSAL, SECOND, CAUDAL, ANAL, PELVIC, PECTORAL = range(6)


class Fish:
    def __init__(self, spec, level):
        self.spec, self.size, self.mesh = spec, spec["length"], Mesh()
        self.table = np.array(spec["shape"], float)  # place, top, bottom, half width
        self.level = level
        self.body()
        self.eyes()
        for fin in spec["fins"]:
            self.fin(**fin)
        for x in (-1, 1):
            self.paired(x, spec["pectoral"], PECTORAL, 1 if x < 0 else 2)
            self.paired(x, spec["pelvic"], PELVIC, 0)
        for x, f, u, length in spec.get("barbels", []):
            root = self.point(f, u, x)
            self.mesh.tube([root, root + np.array([x, -1.0, -.8]) * length * .5, root + np.array([x * 1.2, -2.2, -.6]) * length * .5],
                           np.array([.0045, .003, .001]) * self.size, 0, BODY, 5)

    def outline(self, s):
        """Smooth top, bottom and half width at a place."""
        return np.moveaxis(PchipInterpolator(self.table[:, 0], self.table[:, 1:])(np.clip(s, 0, 1)), -1, 0) * self.size

    def section(self, s, a):
        """Points of the skin: `a` runs from the back (0) down the right flank to the belly (pi) and up the left."""
        top, bottom, half = self.outline(s)
        c, d = np.cos(a), np.sin(a)
        middle = bottom + (top - bottom) * self.spec.get("wide_at", .52)
        y = middle + np.where(c > 0, top - middle, middle - bottom) * c
        x = half * np.sign(d) * np.abs(d) ** self.spec.get("flat", .92)
        return np.stack(np.broadcast_arrays(x, y, (s - .5) * self.size), -1)

    def body(self):
        rows, sides = (90, 48) if not self.level else (22, 12)
        end = self.table[-1, 0]
        s = end * (.5 - .5 * np.cos(np.linspace(0, np.pi, rows))) ** .92
        a = np.linspace(0, 2 * np.pi, sides + 1)
        points = self.section(s[:, None], a[None])
        # The gill cover stands a hair proud of the shoulder behind it.
        gill = self.spec["gill"]
        proud = np.exp(-(((s - gill + .012) / .014) ** 2)) * self.size * .004
        points[..., 0] += np.sign(np.sin(a))[None] * np.abs(np.sin(a))[None] * proud[:, None]
        coord = np.stack(np.broadcast_arrays(s[:, None], a[None]), -1)
        self.mesh.grid(points[:, ::-1], 0, BODY, coord[:, ::-1], closed=True)

    def point(self, s, u, x):
        """Skin at a share `u` of the height, 1 at the back."""
        return self.section(np.array(s), np.arccos(np.clip(2 * u - 1, -1, 1)) * np.array(float(x)))

    def eyes(self):
        s, u, r = self.spec["eye"]
        for x in (-1, 1):
            p = self.point(s, u, x)
            self.mesh.ball(p - [x * r * self.size * .52, 0, 0], r * self.size, 0, EYE, [x, .10, -.12], 5 if self.level else 12)

    def fin(self, cell, base, rays, lean, on="top", bow=0.0):
        """A fin in the middle plane. `rays` gives its height along the base, `lean` how far it sweeps back."""
        n, m = (5, 3) if self.level else (22, 8)
        t = np.linspace(0, 1, n)
        height = np.interp(t, *zip(*rays)) * self.size
        if on == "tail":
            s = self.table[-1, 0] - .012
            top, bottom, _ = self.outline(np.array(s))
            root = np.stack([np.zeros(n), bottom * .95 + (top - bottom) * .95 * t, np.full(n, (s - .5) * self.size)], 1)
            a = (t - .5) * 2 * lean
            way = np.stack([np.zeros(n), np.sin(a), np.cos(a)], 1)
        else:
            s = base[0] + (base[1] - base[0]) * t
            top, bottom, _ = self.outline(s)
            sign = 1 if on == "top" else -1
            y = top - .003 * self.size if on == "top" else bottom + .003 * self.size
            root = np.stack([np.zeros(n), y, (s - .5) * self.size], 1)
            a = lean + bow * t
            way = np.stack([np.zeros(n), sign * np.cos(a), np.sin(a)], 1)
        v = np.linspace(0, 1, m)
        points = root[:, None] + way[:, None] * (height[:, None] * v[None])[..., None]
        if on == "tail":
            points[..., 2] = np.minimum(points[..., 2], self.size * .5)
        uv = cell_uv(cell, *np.broadcast_arrays(t[:, None], v[None]))
        self.mesh.grid(points, 0, FIN, thin=1, cell=uv, normal=np.broadcast_to([1.0, 0, 0], points.shape))

    def paired(self, x, spec, cell, bone):
        """A pectoral or pelvic fin, lying back along the flank. The game swings the pectorals out."""
        n, m = (3, 3) if self.level else (12, 8)
        root = self.point(spec["at"][0], spec["at"][1], x) - [x * .002 * self.size, 0, 0]
        t, v = np.linspace(0, 1, n), np.linspace(0, 1, m)
        a = spec["droop"] + (t - .5) * spec["fan"]
        out = spec.get("out", .12)
        way = unit(np.stack([np.full(n, x * out), -np.sin(a), np.cos(a)], 1))
        length = np.interp(t, *zip(*spec["rays"])) * self.size
        start = root + np.stack([np.zeros(n), -(t - .5) * spec["base"] * self.size, np.zeros(n)], 1)
        points = start[:, None] + way[:, None] * (length[:, None] * v[None])[..., None]
        points[..., 0] += x * np.sin(np.pi * v)[None] * .006 * self.size
        uv = cell_uv(cell, *np.broadcast_arrays(t[:, None], v[None]))
        self.mesh.grid(points, bone, FIN, thin=1, cell=uv, normal=np.broadcast_to([x, .15, 0.0], points.shape))

    def facts(self):
        f, u = self.spec["pectoral"]["at"]
        x, y, z = self.point(f, u, 1)
        return dict(length=self.size, finX=x, finY=y, finZ=z)


def membrane(rays, tint, ray, clear=.45, spines=False, spots=None, edge=None, split=3.0):
    """A fin cell: rays that branch towards the rim with thin skin between them."""

    def draw(u, v):
        wander = u * rays + (noise(np.stack([u * rays, v * 2], -1)) - .5) * .12
        near = np.abs(wander - np.floor(wander) - .5) * 2  # 1 on the ray, 0 between
        branched = np.abs((wander * 2) - np.floor(wander * 2) - .5) * 2
        strong = ramp(.55, .92, near)
        fork = ramp(.62, .95, branched) * ramp(.35, .75, v) * (0 if spines else 1)
        line = np.clip(strong * (1 - ramp(.5, 1, v) * (0 if spines else .5)) + fork, 0, 1)
        joints = .75 + .25 * (np.sin(v * 90 + np.floor(wander) * 2) > -.3)
        c = mix(np.asarray(tint, float), np.asarray(ray, float), line * joints)
        if edge is not None:
            c = mix(c, edge, ramp(.6, .95, v))
        cover = clear + (1 - clear) * line * .85
        if spots is not None:
            c, cover = spots(u, v, c, cover)
        # The skin hangs back between the rays, most between spines.
        rim = 1 - (1 - near) ** split * (.22 if spines else .07)
        cover = cover * (v < rim) * ramp(1.02, .97, np.abs(u * 2 - 1))
        cover = np.maximum(cover, ramp(.12, .02, v))
        return c, cover, line * .02, np.full(u.shape, .3)

    return draw


def scales(t, spec):
    """Overlapping scales in rows along the body: a height, a hairline rim and a number for each."""
    n = spec["scales"]
    girth = spec["rows"]
    a, b = t["along"] * n, t["round"] / (2 * np.pi) * girth
    a = a + .5 * (np.floor(b + .5) % 2)
    column, row = np.floor(a), np.round(b)
    down, across = a - column, (b - row) * 2
    # A scale's free edge is a curve that bows towards the tail.
    bow = down + .35 * across**2
    rim = np.abs(bow - np.round(bow))
    seed = lattice(column + np.round(bow), row, np.int64(4))
    height = np.mod(bow, 1.0)
    return height, ramp(.16, .02, rim), seed


def paint_fish(spec):
    def paint(t):
        s, y = t["along"], t["place"][:, 1]
        fish = spec["maker"]
        top, bottom, _ = fish.outline(s)
        u = np.clip((y - bottom) / np.maximum(top - bottom, 1e-6), 0, 1)
        q = np.stack([s * 60, u * 12, np.sign(t["place"][:, 0]) * 9], -1)
        height, rim, seed = scales(t, spec)
        covered = ramp(spec["gill"] - .01, spec["gill"] + .015, s + (u - .5) ** 2 * .12)
        look = spec["skin"](s, u, q, seed)
        c = look["color"]
        c = c * (1 + covered[:, None] * ((seed[:, None] - .5) * .22 - rim[:, None] * spec.get("net", .25)))
        relief = covered * (height - rim) * spec["length"] / spec["scales"] * .10
        # The lateral line: a pit in every scale.
        line = np.exp(-(((u - spec["line"](s)) / .010) ** 2)) * covered
        dots = .5 + .5 * np.cos(s * spec["scales"] * 2 * np.pi)
        c = c * (1 - .45 * line * dots)[:, None]
        # Head: gill cover, cheek and jaw drawn as soft creases.
        mouth = spec["mouth"]
        gape = np.exp(-(((u - np.interp(s, *zip(*mouth))) / .014) ** 2)) * (s < mouth[-1][0]) * (s > .001)
        g = spec["gill"]
        arc = s - (g - (u - .42) ** 2 * .22)
        cover = np.exp(-((arc / .0035) ** 2)) * ramp(.02, .15, u) * ramp(.95, .8, u)
        cheek = np.exp(-(((s - (g * .74 - (u - .40) ** 2 * .20)) / .004) ** 2)) * ramp(.05, .2, u) * ramp(.72, .6, u) * .5
        crease = np.clip(gape * 1.1 + cover + cheek, 0, 1)
        c = c * (1 - .72 * crease)[:, None]
        relief = relief - crease * spec["length"] * .0035 + (1 - covered) * cloud(q * 3, 4) * spec["length"] * .0006
        rough = np.full(len(s), .34)
        shine = look["shine"] * (1 - crease) * (1 - .5 * rim * covered)
        # Eyes: a dark round pupil in a metal ring.
        eye = t["region"] == EYE
        a = s[eye]
        iris = mix(np.asarray(spec["iris"], float), np.asarray(spec["iris"], float) * .35, ramp(.35, .75, cloud(np.stack([t["round"][eye] * 2, a * 6], -1), 8)))
        c[eye] = mix(iris, (.003, .003, .004), ramp(.60, .54, a))
        c[eye] = mix(c[eye], np.asarray(spec["iris"], float) * 1.3, np.exp(-(((a - .62) / .04) ** 2)) * .6)
        c[eye] = mix(c[eye], rgb("2A2C24"), ramp(1.15, 1.35, a))
        relief[eye], rough[eye], shine[eye] = 0, .06, ramp(.6, .7, a) * ramp(1.3, 1.1, a) * .7
        return dict(color=np.clip(c, 0, 1), height=relief, rough=rough, shine=np.clip(shine, 0, 1))

    return paint


def build(name, spec):
    for level, suffix in ((0, ""), (1, "Far")):
        fish = spec["maker"] = Fish(spec, level)
        picture = atlas.build(name + suffix, fish.mesh, [("body", -1, [0, 0, 0])], paint_fish(spec), spec["cells"],
                              spec.get("texels", 2048) if not level else 256, fish.facts())
        if "--look" in sys.argv:
            picture.convert("RGB").save(atlas.ROOT / f"research/scratchpad/{name}{suffix}.png")


if __name__ == "__main__":
    from lakefish import SPECIES
    for name in [a for a in sys.argv[1:] if not a.startswith("-")] or SPECIES:
        build(name, SPECIES[name]())
