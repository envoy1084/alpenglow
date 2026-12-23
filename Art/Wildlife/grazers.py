"""Build the cow, the goat and the chamois: a skin grown over their bones, hooves, horns, ears, tail and bell.

The origin is on the ground under the middle of the body. Side view pairs are (forward, up) in metres.
"""

import sys

import numpy as np

import atlas
from patterns import cloud, mix, noise, ramp, rgb
from plumage import crest
from surface import Blob, Mesh, Skin, side, unit

BONES = ["body", "neck", "neckTop", "head", "jaw", "tail"] + [f"{part}{leg}" for leg in ("FL", "FR", "HL", "HR") for part in ("upper", "lower", "foot")]
B = {n: i for i, n in enumerate(BONES)}
SKIN, HOOF, HORN, EYE, BELL, EAR = range(6)
HAIR = 0


class Grazer:
    def __init__(self, spec, level):
        self.spec, self.level, self.mesh = spec, level, Mesh()
        s, blobs = spec, []
        for a, b in zip(s["trunk"], s["trunk"][1:]):
            blobs.append(Blob(side(*a[:2]), side(*b[:2]), a[2], b[2], B["body"], a[3], True))
        chain = [s["trunk"][-1]] + s["neck"]
        for i, (a, b) in enumerate(zip(chain, chain[1:])):
            blobs.append(Blob(side(*a[:2]), side(*b[:2]), a[2], b[2], B["neck"] if i < len(s["neck"]) / 2 else B["neckTop"], b[3], True))
        chain = [s["neck"][-1]] + s["head"]
        for a, b in zip(chain, chain[1:]):
            blobs.append(Blob(side(*a[:2]), side(*b[:2]), a[2], b[2], B["head"], b[3], True))
        for a, b in zip(s["jaw"], s["jaw"][1:]):
            blobs.append(Blob(side(*a[:2]), side(*b[:2]), a[2], b[2], B["jaw"], b[3]))
        for x in (-1, 1):
            for name, legs in (("fore", ("FL", "FR")), ("hind", ("HL", "HR"))):
                leg = legs[x > 0]
                for a, b, bone in zip(s[name], s[name][1:], s[name + "Bones"]):
                    blobs.append(Blob(side(*a[:2], a[2] * x), side(*b[:2], b[2] * x), a[3], b[3], B["body"] if bone == "body" else B[bone + leg], 1))
            for a, b, ra, rb, wide, bone in s.get("bulges", []):
                blobs.append(Blob(side(a[0], a[1], a[2] * x), side(b[0], b[1], b[2] * x), ra, rb, B[bone], wide))
        self.skin = Skin(blobs, s["cell"] * (2.6 if level else 1), s["soft"])
        self.skin.into(self.mesh, SKIN, 2.2)
        for x in (-1, 1):
            self.eye(x)
            self.ear(x)
            self.horn(x)
            for name, legs in (("fore", ("FL", "FR")), ("hind", ("HL", "HR"))):
                self.hoof(x, s[name][-1], legs[x > 0])
        self.tail()
        if "bell" in s:
            self.bell()

    def bones(self):
        s = self.spec
        neck = s["neck"]
        out = [("body", -1, side(0, 0)), ("neck", 0, side(*s["trunk"][-1][:2])), ("neckTop", 1, side(*neck[len(neck) // 2 - 1][:2])),
               ("head", 2, side(*neck[-1][:2])), ("jaw", 3, side(*s["jaw"][0][:2])), ("tail", 0, side(*s["tail"]["root"]))]
        for x, end in ((-1, "fore"), (1, "fore"), (-1, "hind"), (1, "hind")):
            joints, base = s[end + "Joints"], len(out)
            leg = ("F" if end == "fore" else "H") + ("L" if x < 0 else "R")
            for k, part in enumerate(("upper", "lower", "foot")):
                f, u, w = joints[k]
                out.append((part + leg, 0 if k == 0 else base + k - 1, side(f, u, w * x)))
        return out

    def onto(self, f, u, x, start):
        p = side(f, u, x * start)
        for _ in range(60):
            p = p - [x * max(0.0, float(self.skin.distance(p))) * .7, 0, 0]
        return p

    def eye(self, x):
        f, u, r = self.spec["eye"]
        p = self.onto(f, u, x, .5)
        n = self.skin.normal(p)
        self.mesh.ball(p - n * r * .45, r, B["head"], EYE, unit(n + [x, 0, -.35]), 4 if self.level else 9)

    def ear(self, x):
        s = self.spec["ear"]
        n, m = (4, 5) if self.level else (9, 13)
        t = np.linspace(0, 1, n)
        root = side(*s["root"]) * [1, 1, 1] + [x * s["out"], 0, 0]
        way = unit(side(*s["way"]) + [x * s["way_out"], 0, 0])
        face = unit(np.cross(way, np.cross([0.0, 0, -1], way)))
        across = np.cross(way, face)
        wide = s["width"] * np.sin(np.pi * np.clip(t * .86 + .14, 0, 1)) ** .7
        a = np.linspace(-1, 1, m)
        points = (root + way * (t * s["length"])[:, None])[:, None] + across * (a[None] * wide[:, None] * .5)[..., None] \
            - face * ((1 - a[None] ** 2) * wide[:, None] * .30)[..., None]
        coord = np.stack(np.broadcast_arrays(t[:, None], a[None]), -1)
        self.mesh.grid(points, B["head"], EAR, coord)
        self.mesh.grid(points - face * s["width"] * .06, B["head"], EAR, coord)

    def horn(self, x):
        s = self.spec.get("horn")
        if s is None:
            return
        spots = np.array([side(f, u, w * x) for f, u, w in s["path"]])
        t = np.linspace(0, 1, 5 if self.level else 20)
        path = np.stack([np.interp(t, np.linspace(0, 1, len(spots)), spots[:, k]) for k in range(3)], 1)
        for _ in range(3):
            path[1:-1] = (path[:-2] + 2 * path[1:-1] + path[2:]) / 4
        self.mesh.tube(path, s["thick"] * (1 - t * .93) ** .8, B["head"], HORN, 5 if self.level else 12, flat=s.get("flat", 1))

    def hoof(self, x, end, leg):
        """Two toes side by side, each a small slipper."""
        f, u, w, r = end
        for inner in (-1, 1):
            top = side(f, u, w * x + inner * r * .45)
            toe = side(f + r * 1.0, 0, w * x + inner * r * .52)
            t = np.linspace(0, 1, 3 if self.level else 7)[:, None]
            self.mesh.tube(top * (1 - t) + toe * t + np.array([0, r * .15, 0]) * (1 - t), r * np.interp(t[:, 0], [0, .7, .92, 1], [.62, .80, .74, .30]),
                           B["foot" + leg], HOOF, 5 if self.level else 9)

    def tail(self):
        s = self.spec["tail"]
        root = side(*s["root"])
        n = 4 if self.level else 12
        t = np.linspace(0, 1, n)[:, None]
        path = root + side(-1, 0) * s["out"] * np.sin(np.clip(t * 2.2, 0, 1) * np.pi / 2) - np.array([0, s["length"], 0]) * t**1.3
        self.mesh.tube(path, np.interp(t[:, 0], [0, .15, .8, 1], [s["thick"] * 1.5, s["thick"], s["thick"] * .7, s["thick"] * .6]), B["tail"], SKIN, 5 if self.level else 9)
        if s.get("tuft"):
            for k in range(3 if self.level else 7):  # loose hair at the end
                a = k * np.pi / 3.5
                out = np.array([np.cos(a), 0, np.sin(a)])
                v = np.linspace(0, 1, 3)
                points = path[-2] + np.stack([out * s["tuft"] * .16 * np.sin(np.pi * q * .8) - [0, s["tuft"] * q, 0] for q in v])[:, None] \
                    + np.cross(out, [0, 1, 0]) * np.array([-1, 0, 1])[None, :, None] * s["tuft"] * .22
                cell = atlas.cell_uv(HAIR, np.broadcast_to([0, .5, 1], (3, 3)), np.broadcast_to(v[:, None], (3, 3)))
                self.mesh.grid(points, B["tail"], SKIN, thin=1, cell=cell, normal=np.broadcast_to(out, points.shape))

    def bell(self):
        """A riveted brass bell on a leather strap round the neck."""
        s = self.spec["bell"]
        f, u, r = s["ring"]
        way = unit(np.array(s["way"], float))  # along the neck
        up = np.array([-way[1], way[0]])
        a = np.linspace(0, 2 * np.pi, 9 if self.level else 33)
        ring = np.stack([side(f + up[0] * r * np.cos(q) * s["tall"], u + up[1] * r * np.cos(q) * s["tall"], r * np.sin(q) * s["wide"]) for q in a])
        ring = np.stack([self.skin.settle(p[None], .006)[0] for p in ring])
        band = side(*way) * s["band"]
        self.mesh.grid(np.stack([ring - band, ring + band]), B["neck"], BELL, np.stack([np.zeros((2, len(a))), np.zeros((2, len(a)))], -1), closed=True)
        low = ring[np.argmin(ring[:, 1])]
        rows = np.array([(0, .15), (.02, .70), (.25, .86), (.75, 1.0), (1, 1.12), (.97, 1.0)])
        size = s["size"]
        spots = low - np.array([0, .01, 0]) - np.array([0, 1.0, 0]) * rows[:, :1] * size
        self.mesh.tube(spots, rows[:, 1] * size * .42, B["neck"], BELL, 7 if self.level else 22, flat=.8)
        self.mesh.data["coord"][-1][:, 0] = 1


def paint(spec):
    def draw(t):
        p, n, region = t["place"], t["normal"], t["region"]
        x = np.abs(p[:, 0])
        f, u = -p[:, 2], p[:, 1]
        hair = noise(np.stack([p[:, 0] * 260, p[:, 1] * 190, p[:, 2] * 90], -1), 5) * .6 + noise(p * 620, 6) * .4
        look = dict(color=spec["coat"](f, u, x, p, n), height=hair * .0012, rough=np.full(len(f), .72), shine=np.zeros(len(f)))
        look["color"] = look["color"] * (.78 + .44 * hair)[:, None]
        def put(which, color, rough, height=0.0):
            c = region == which
            look["color"][c], look["rough"][c] = np.broadcast_to(color, (len(f), 3))[c], rough
            look["height"][c] = np.broadcast_to(height, f.shape)[c]
        put(HOOF, mix(rgb("2B2622"), rgb("4A4038"), cloud(p * 90)), .45)
        rings = np.sin(t["along"] * spec.get("rings", 160)) * .5 + .5
        put(HORN, mix(*spec.get("horny", (rgb("B8A88A"), rgb("2A2420"))), ramp(*spec.get("tips", (.12, .22)), t["along"])) * (.7 + .3 * rings)[:, None], .42, rings * .0012)
        ear = region == EAR
        inside = ramp(.8, .2, np.abs(t["round"]))
        look["color"][ear] = mix(spec["ears"][0], spec["ears"][1], inside * .7)[ear] * (.8 + .4 * hair[ear])[:, None]
        a = t["along"]
        put(EYE, mix((.006, .005, .005), rgb("2A1A10"), ramp(.5, .9, a)), .06)
        lid = (region == EYE) & (a > 1.2)
        look["color"][lid], look["rough"][lid] = spec.get("lid", rgb("1E1814")), .5
        brass = mix(rgb("8A6A34"), rgb("5A4524"), cloud(p * 120))
        put(BELL, np.where(a[:, None] > .5, brass, rgb("2E1D14")), .38)
        return look
    return draw


def cow(patched):
    """A Simmental or a Brown Swiss cow of 1.42 m at the withers."""
    spec = dict(
        cell=.016, soft=.017,
        trunk=[(-.74, 1.20, .17, 1.35), (-.52, 1.13, .26, 1.12), (-.20, 1.03, .355, .92), (.22, 1.02, .365, .86), (.52, 1.05, .310, .84), (.66, 1.12, .24, .86)],
        neck=[(.80, 1.20, .205, .74), (.94, 1.30, .170, .72), (1.06, 1.38, .150, .74)],
        head=[(1.13, 1.40, .135, .90), (1.24, 1.32, .108, .84), (1.38, 1.18, .078, .90), (1.44, 1.12, .072, 1.05)],
        jaw=[(1.13, 1.27, .085, .8), (1.26, 1.18, .060, .85), (1.38, 1.09, .050, .95)],
        bulges=[((-.66, 1.30, .22), (-.52, 1.34, .20), .055, .06, 1, "body"), ((-.30, .72, .07), (-.36, .66, .08), .13, .12, 1, "body"),
                ((-.32, .56, .07), (-.32, .51, .07), .020, .016, 1, "body"), ((.36, 1.28, .10), (.44, 1.30, .08), .09, .09, 1, "body"),
                ((.60, .84, .0), (.86, 1.02, .0), .07, .06, .5, "neck")],
        fore=[(.46, 1.02, .19, .17), (.42, .78, .17, .098), (.45, .46, .16, .056), (.44, .43, .16, .058), (.44, .16, .16, .038), (.45, .11, .16, .048), (.48, .055, .16, .046)],
        foreBones=["body", "upper", "upper", "lower", "lower", "foot"], foreJoints=[(.45, .90, .17), (.45, .45, .16), (.45, .12, .16)],
        hind=[(-.56, 1.05, .16, .22), (-.50, .82, .18, .14), (-.68, .56, .16, .066), (-.70, .53, .16, .066), (-.62, .17, .16, .042), (-.60, .12, .16, .050), (-.56, .055, .16, .047)],
        hindBones=["body", "upper", "upper", "lower", "lower", "foot"], hindJoints=[(-.54, .98, .17), (-.69, .55, .16), (-.61, .13, .16)],
        eye=(1.215, 1.375, .021), ear=dict(root=(1.04, 1.43), out=.10, way=(-.15, .0), way_out=1, length=.20, width=.11),
        horn=dict(path=[(1.07, 1.50, .07), (1.08, 1.53, .15), (1.12, 1.57, .21), (1.17, 1.65, .235), (1.16, 1.71, .22)], thick=.027), rings=120, tips=(.16, .24),
        tail=dict(root=(-.89, 1.32), out=.05, length=.78, thick=.022, tuft=.24),
        bell=dict(ring=(.74, 1.14, .24), way=(.8, .6), tall=1.0, wide=.80, band=.028, size=.17), cells=[crest(rgb("C9B79A"), rgb("E0D4BC"))])
    if patched:
        red, white = rgb("693E22"), np.array([.66, .62, .55])

        def coat(f, u, x, p, n):
            blot = cloud(p * [1.5, 1.7, 1.7] + 3.3, 21, 3) + ramp(.4, 1.1, f) * .05 + .10 * ramp(1.0, 1.35, u)
            c = mix(white, red, ramp(.505, .525, blot + (noise(p * 60, 2) - .5) * .03))
            c = mix(c, white, ramp(.60, .50, u))
            head = ramp(1.02, 1.08, f)
            c = mix(c, white, head)  # the white face of the breed
            c = mix(c, rgb("C98F78"), ramp(1.42, 1.47, f))
            c = mix(c, rgb("C99A84"), ramp(.72, .62, u) * ramp(-.55, -.45, f) * ramp(-.15, -.22, f) * (x < .2))
            return c * mix(1.0, .75, ramp(.30, .06, u))[:, None]

        spec |= dict(coat=coat, ears=(red, rgb("C99A84")), lid=rgb("A08070"))
    else:
        brown = rgb("63503F")

        def coat(f, u, x, p, n):
            c = mix(brown, brown * .62, ramp(.6, 1.2, f) * .7 + ramp(.7, .2, u) * .5)
            c = mix(c, rgb("B8A48C"), ramp(.85, .70, u) * ramp(.5, .2, np.abs(f)) * .7)
            c = c * (.86 + .28 * cloud(p * 4, 9))[:, None]
            muzzle = ramp(1.30, 1.38, f)
            c = mix(c, rgb("D2C6B0"), muzzle)
            return mix(c, rgb("26221F"), ramp(1.42, 1.46, f + (u - 1.1) * .3))

        spec |= dict(coat=coat, ears=(brown, rgb("CDBFA8")), cells=[crest(rgb("2E241C"), rgb("4A3A2C"))])
    return spec


def small(k, **more):
    """A goat-like body with withers at `k` metres."""
    q = lambda rows, keep: [tuple(v * k for v in r[:keep]) + tuple(r[keep:]) for r in rows]
    spec = dict(
        cell=.0135 * k, soft=.0125 * k,
        trunk=q([(-.50, .86, .11, 1.1), (-.36, .80, .165, 1.0), (-.10, .74, .215, .84), (.18, .74, .215, .78), (.36, .80, .165, .78), (.43, .88, .130, .78)], 3),
        neck=q([(.50, .99, .100, .78), (.56, 1.10, .080, .80), (.60, 1.19, .072, .84)], 3),
        head=q([(.645, 1.225, .074, .86), (.72, 1.175, .056, .84), (.80, 1.11, .038, .90), (.835, 1.085, .033, 1.0)], 3),
        jaw=q([(.645, 1.14, .045, .8), (.72, 1.095, .032, .85), (.79, 1.06, .024, .95)], 3),
        fore=q([(.33, .74, .10, .095), (.31, .56, .095, .055), (.33, .36, .09, .032), (.33, .34, .09, .033), (.33, .12, .09, .021), (.335, .085, .09, .026), (.35, .045, .09, .025)], 4),
        foreBones=["body", "upper", "upper", "lower", "lower", "foot"], foreJoints=q([(.33, .66, .095), (.33, .35, .09), (.335, .09, .09)], 3),
        hind=q([(-.37, .78, .09, .135), (-.31, .60, .10, .085), (-.46, .42, .09, .036), (-.47, .40, .09, .036), (-.41, .13, .09, .023), (-.40, .09, .09, .027), (-.375, .045, .09, .025)], 4),
        hindBones=["body", "upper", "upper", "lower", "lower", "foot"], hindJoints=q([(-.35, .72, .095), (-.465, .41, .09), (-.405, .10, .09)], 3),
        eye=(.700 * k, 1.215 * k, .013 * k))
    return spec | more


def goat():
    """The chamois-coloured goat bred on this lake: chestnut with a black back line, face stripes and boots."""
    k = .75
    fox, black = rgb("4A3222"), rgb("17120F")
    spine = lambda f: np.interp(f / k, [-.5, -.1, .2, .43, .6], [.97, .955, .955, 1.01, 1.27])

    def coat(f, u, x, p, n):
        c = fox * (.85 + .3 * cloud(p * 9, 3))[:, None]
        c = mix(c, black, ramp(.030, .018, x) * ramp(.05, .0, np.abs(u / k - spine(f)) - .02) * (f < .55 * k))
        c = mix(c, black, ramp(.42, .34, u / k))
        c = mix(c, black, ramp(.60, .54, u / k) * ramp(.10, .04, x))
        head = ramp(.60, .64, f / k)
        line = np.exp(-(((u / k - 1.215 + (f / k - .70) * .95) / .017) ** 2))
        c = mix(c, black, head * np.maximum(line, ramp(.80, .84, f / k)))
        return mix(c, black, head * ramp(1.27, 1.30, u / k))

    return small(k, coat=coat, ears=(fox, black), cells=[crest(black, fox)], rings=300, horny=(rgb("4A4036"), rgb("2A2420")),
                 ear=dict(root=(.60 * k, 1.27 * k), out=.055 * k, way=(-.2, .15), way_out=1, length=.17 * k, width=.075 * k),
                 horn=dict(path=[(.625 * k, 1.29 * k, .030 * k), (.60 * k, 1.42 * k, .045 * k), (.52 * k, 1.53 * k, .075 * k), (.40 * k, 1.57 * k, .115 * k), (.30 * k, 1.54 * k, .15 * k)], thick=.021, flat=.7),
                 tail=dict(root=(-.60 * k, .93 * k), out=.04, length=.02, thick=.016, tuft=.10),
                 bell=dict(ring=(.485 * k, .97 * k, .10 * k), way=(.5, .85), tall=1.0, wide=.8, band=.010, size=.06))


def chamois():
    """Short red-brown summer coat, white face with a dark cheek stripe, black hooks for horns."""
    k = .78
    coat_, black, cream = rgb("6C513D"), rgb("1E1611"), rgb("C9B898")

    def coat(f, u, x, p, n):
        c = coat_ * (.85 + .3 * cloud(p * 8, 3))[:, None]
        c = mix(c, black * 1.4, ramp(.50, .36, u / k) * .9)
        c = mix(c, cream, ramp(.58, .54, u / k) * ramp(.09, .04, x) * ramp(.3, .2, np.abs(f / k)))
        c = mix(c, black, ramp(.025, .012, x) * ramp(.90, .94, u / k) * (f < .5 * k))
        head = ramp(.60, .65, f / k)
        c = mix(c, cream, head)
        line = np.exp(-(((u / k - 1.205 + (f / k - .70) * .80) / .022) ** 2)) * ramp(.83, .79, f / k)
        c = mix(c, black, head * line)
        c = mix(c, cream, ramp(1.0, 1.08, u / k) * ramp(.50, .60, f / k) * ramp(1.7, 1.0, u / k) * .5 * (1 - head))
        return mix(c, black, ramp(.845, .86, f / k))

    return small(k, coat=coat, ears=(coat_, cream), cells=[crest(black, black)], rings=420, horny=(black, black),
                 ear=dict(root=(.595 * k, 1.27 * k), out=.045 * k, way=(-.25, .8), way_out=.6, length=.16 * k, width=.065 * k),
                 horn=dict(path=[(.655 * k, 1.29 * k, .026 * k), (.675 * k, 1.42 * k, .038 * k), (.680 * k, 1.53 * k, .050 * k), (.645 * k, 1.58 * k, .056 * k), (.60 * k, 1.53 * k, .060 * k)], thick=.0125),
                 tail=dict(root=(-.60 * k, .92 * k), out=.03, length=.05, thick=.014, tuft=.05))


SPECIES = dict(CowRed=lambda: cow(True), CowBrown=lambda: cow(False), Goat=goat, Chamois=chamois)

if __name__ == "__main__":
    for name in [a for a in sys.argv[1:] if not a.startswith("-")] or SPECIES:
        spec = SPECIES[name]()
        for level, suffix in ((0, ""), (1, "Far")):
            animal = Grazer(spec, level)
            picture = atlas.build(name + suffix, animal.mesh, animal.bones(), paint(spec), spec["cells"], 2048 if not level else 512)
            if "--look" in sys.argv:
                picture.convert("RGB").save(atlas.ROOT / f"research/scratchpad/{name}{suffix}.png")
