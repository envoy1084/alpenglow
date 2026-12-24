"""Build a bird from its measurements: skin, bill, eyes, legs, layered feathers at rest and wings for flight."""

import numpy as np

from atlas import cell_uv
from surface import Blob, Mesh, Skin, side, unit

BONES = ["body", "neck1", "neck2", "neck3", "neck4", "head", "jaw", "tail", "fold", "armL", "foreL", "handL", "shinL",
         "footL", "toesL", "armR", "foreR", "handR", "shinR", "footR", "toesR"]
B = {n: i for i, n in enumerate(BONES)}
SKIN, BILL, LEG, WING, EYE = range(5)
# Strip cells every bird fills.
BODY, FLANK, COVERT, TERTIAL, PRIMARY, SECONDARY, TAIL, CREST, WEB, MIRROR, OUTER, SOFT = range(12)


class Bird:
    def __init__(self, spec, level):
        self.spec, self.level, self.mesh = spec, level, Mesh()
        self.rng = np.random.default_rng(spec.get("seed", 7))
        # Both levels share the same hinges, even when the close skull and bill have more shape.
        self.bind = self.bones()
        if not level and "close" in spec:
            spec["close"](spec)
        self.shape()
        self.skin.into(self.mesh, SKIN)
        self.bill()
        self.eyes()
        for x in (-1, 1):
            self.leg(x)
            self.folded(x)
            self.wing(x)
        self.tail()
        if "extras" in spec:
            spec["extras"](self)

    def shape(self):
        s, blobs = self.spec, []
        body, neck, head = s["body"], s["neck"], s["head"]
        for a, b in zip(body, body[1:]):
            blobs.append(Blob(side(*a[:2]), side(*b[:2]), a[2], b[2], B["tail"] if a is body[0] else B["body"], a[3], True))
        chain = self.smooth([body[-1][:3] + (1.0,)] + neck)
        # Four neck bones share however many neck pieces there are.
        for i, (a, b) in enumerate(zip(chain, chain[1:])):
            bone = B["neck1"] + min(3, i * 4 // (len(chain) - 1))
            blobs.append(Blob(side(*a[:2]), side(*b[:2]), a[2], b[2], bone, b[3], True))
        chain = [neck[-1]] + head
        for a, b in zip(chain, chain[1:]):
            blobs.append(Blob(side(*a[:2]), side(*b[:2]), a[2], b[2], B["head"], b[3], True))
        for a, b, ra, rb, wide, bone in s.get("bulges", []):
            for x in (-1, 1):
                blobs.append(Blob(side(*a) * [x, 1, 1], side(*b) * [x, 1, 1], ra, rb, B[bone], wide))
        self.skin = Skin(blobs, s["cell"] * (2.6 if self.level else 1), s["soft"])

    @staticmethod
    def smooth(points, steps=3):
        """A curve through the given places, so a bent neck has no knuckles."""
        p = np.array(points)
        p = np.concatenate([[2 * p[0] - p[1]], p, [2 * p[-1] - p[-2]]])
        t = (np.arange(steps) / steps)[:, None]
        out = [0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t**2 + (3 * b - a - 3 * c + d) * t**3)
               for a, b, c, d in zip(p, p[1:], p[2:], p[3:])]
        return [tuple(q) for q in np.concatenate([*out, p[-2:-1]])]

    def bones(self):
        s, neck = self.spec, self.spec["neck"]
        root = s["body"][-1]
        joints = [root[:2]] + [n[:2] for n in neck]
        pick = lambda k: joints[min(len(joints) - 1, round(k * (len(joints) - 1) / 4))]
        out = [("body", -1, side(0, 0))]
        out += [(f"neck{k + 1}", k, side(*pick(k))) for k in range(4)]
        out += [("head", 4, side(*neck[-1][:2])), ("jaw", 5, side(*s["bill"]["root"])),
                ("tail", 0, side(*s["body"][1][:2])), ("fold", 0, side(*s["fold"]["shoulder"][:2]))]
        for tag, x in (("L", -1), ("R", 1)):
            arm, fore, hand = self.joints(x)
            hip, ankle, foot = [side(*p) * [x, 1, 1] for p in s["leg"]["joints"]]
            base = len(out)
            out += [("arm" + tag, 0, arm), ("fore" + tag, base, fore), ("hand" + tag, base + 1, hand),
                    ("shin" + tag, 0, hip), ("foot" + tag, base + 3, ankle), ("toes" + tag, base + 4, foot)]
        return out

    def joints(self, x):
        w = self.spec["wing"]
        f, u, out = w["shoulder"]
        span = w["span"]
        return [np.array([x * (out + span * r), u, -(f + d)]) for r, d in ((0, 0), (0.20, -0.10 * w["chord"]), (0.46, w["bend"]))]

    # Head

    def bill(self):
        s = self.spec["bill"]
        rows, sides = (21, 22) if not self.level else (7, 8)
        t = np.linspace(0, 1, rows)
        shape = np.array(s["shape"])  # t, half width, top, gape, bottom: metres from the root line
        half, top, gape, bottom = [np.interp(t, shape[:, 0], shape[:, k]) for k in range(1, 5)]
        root = np.array(s["root"])
        way = unit(np.array(s["way"], float))
        up = np.array([-way[1], way[0]])
        a = np.linspace(0, 2 * np.pi, sides + 1)
        blunt = s.get("round", 0.9)
        for low, high, bone, lower in ((gape, top, "head", 0), (bottom, gape - 0.0002, "jaw", 1)):
            middle, tall = (low + high) / 2, np.maximum((high - low) / 2, 1e-5)
            c, d = np.cos(a), np.sin(a)
            x = half[:, None] * (np.sign(c) * np.abs(c) ** blunt)[None] * (0.94 if lower else 1)
            # The upper half bulges on top and lies flat on the gape. The lower one the other way up.
            inside = np.sign(d) * np.abs(d) ** .42
            y = np.where(d > 0, d, inside) if not lower else np.where(d < 0, d, inside)
            y = middle[:, None] + tall[:, None] * y[None]
            fu = root + way * (t * s["length"])[:, None]
            points = np.stack([x, fu[:, 1:] + up[1] * y, -(fu[:, :1] + up[0] * y)], -1)
            coord = np.stack(np.broadcast_arrays(t[:, None], a[None] + lower * 0), -1).copy()
            # The upper and lower mandibles meet along a broad, flat edge and close at the nail.
            points[-1] = points[-1].mean(0)
            self.mesh.grid(points[:, ::-1], B[bone], BILL, coord[:, ::-1], closed=True)

    def eyes(self):
        f, u, radius = self.spec["eye"]
        for x in (-1, 1):
            p = side(f, u, x * 0.2)
            for _ in range(40):
                p = p - [x * max(0.0, self.skin.distance(p)) * 0.8, 0, 0]
            n = self.skin.normal(p)
            if "contour" in self.spec:
                self.orbit(p, n, radius)
                continue
            look = unit(n + [x * 1.2, 0, -0.35])
            self.mesh.ball(p - n * radius * 0.38, radius, B["head"], EYE, look, 4 if self.level else 9)

    def orbit(self, p, n, radius):
        # The exposed cornea is a shallow cap. A raised oval lid meets the skin at the rim.
        right = unit(np.cross(n, [0, 1, 0]))
        up = np.cross(right, n)
        a = np.linspace(0, 2 * np.pi, 29)[None, :, None]
        t = np.array([.0, .14, .30, .48, .64, .80, .92, 1, 1.07, 1.13, 1.25])[:, None, None]
        rim = right * np.cos(a) + up * .90 * np.sin(a)
        surface = self.skin.settle(p + rim * radius * t)
        height = .29 * np.maximum(0, 1 - t * t) + .075 + .12 * np.exp(-((t - 1.07) / .08)**2)
        height[-1] = -.09
        points = surface + n * radius * height
        normal = unit(n + rim * (.75 * t - .88 * np.exp(-((t - 1) / .09)**2)))
        coord = np.stack(np.broadcast_arrays(t[..., 0] * 1.15, a[..., 0]), -1)
        self.mesh.grid(points, B["head"], EYE, coord, closed=True, normal=normal)

    # Legs

    def leg(self, x):
        s = self.spec["leg"]
        hip, ankle, foot = [side(*p) * [x, 1, 1] for p in s["joints"]]
        thick = s["thick"]
        sides, n = (4, 2) if self.level else (9, 6)
        tag = "L" if x < 0 else "R"
        run = np.linspace(0, 1, n)[:, None]
        up = hip * (1 - run) + ankle * run
        self.mesh.tube(up, np.interp(run[:, 0], [0, 0.55, 1], [s["thigh"], thick * 1.2, thick * 1.35]), B["shin" + tag], LEG, sides)
        down = ankle * (1 - run) + foot * run
        self.mesh.tube(down, np.interp(run[:, 0], [0, 0.15, 0.85, 1], [thick * 1.3, thick, thick * 0.95, thick * 1.2]),
                       B["foot" + tag], LEG, sides, flat=0.75)
        toe, flat = s["toe"], np.array([0, -1.0, 0])
        ahead = side(1, 0)
        tips = [foot + toe * r * unit(ahead * np.cos(a) + np.array([np.sin(a), 0, 0]) * x) + flat * thick * 0.6
                for a, r in ((-0.42, 0.88), (0.0, 1.0), (0.42, 0.86))]
        if s.get("hind", 0.3) > 0:
            self.toe(foot, foot - ahead * toe * s.get("hind", 0.3) + flat * thick * 0.6, thick * 0.6, tag)
        for tip in tips:
            self.toe(foot, tip, thick * 0.75, tag)
        web = s.get("web", 0)
        if web == 1:  # ducks, gulls: one skin between three toes
            rows = np.linspace(0.05, 0.97, 4)[:, None, None]
            fan = np.stack([tips[0], (tips[0] + tips[1]) / 2 * 0.98 + foot * 0.02, tips[1],
                            (tips[1] + tips[2]) / 2 * 0.98 + foot * 0.02, tips[2]])[None]
            points = foot + (fan - foot) * rows
            cell = cell_uv(WEB, np.broadcast_to(np.linspace(0, 1, 5), (4, 5)), np.broadcast_to(rows[..., 0], (4, 5)))
            self.mesh.grid(points, B["toes" + tag], LEG, thin=1, cell=cell)
        elif web == 2:  # coots, grebes: lobes along each toe
            for tip in tips:
                way = tip - foot
                across = unit(np.cross(way, flat)) * toe * 0.13
                run = np.linspace(0.05, 1.03, 4)[:, None, None]
                points = foot + way * run + across * np.array([-1, 0, 1])[None, :, None]
                cell = cell_uv(WEB, np.broadcast_to([0.2, 0.5, 0.8], (4, 3)), np.broadcast_to(run[..., 0], (4, 3)))
                self.mesh.grid(points, B["toes" + tag], LEG, thin=1, cell=cell)

    def toe(self, a, b, r, tag):
        run = np.linspace(0, 1, 2 if self.level else 5)[:, None]
        arch = np.sin(run * np.pi) * [0, r * 0.8, 0]
        self.mesh.tube(a * (1 - run) + b * run + arch, r * np.linspace(1.1, 0.45, len(run)), B["toes" + tag], LEG,
                       3 if self.level else 7)

    # Feathers

    def card(self, root, way, face, length, width, cell, bone, arch=0.0, rows=4, tilt=0.0, hug=None, lift=0.0, weights=None):
        """One feather. `arch` bends it down towards the tip. `hug` keeps that share of it on the skin."""
        way = unit(way)
        across = unit(np.cross(way, face))
        face = np.cross(across, way)
        rows = 2 if self.level else rows
        t = np.linspace(0, 1, rows + 1)[:, None]
        spine = root + way * length * t - face * arch * length * t * t
        if hug is not None:
            for i in range(rows + 1):
                if t[i, 0] <= hug:
                    spine[i] = self.skin.settle(spine[i][None], lift + 0.0006 + 0.004 * t[i, 0] * length)[0]
        turn = across * np.cos(tilt) + face * np.sin(tilt)
        edge = np.array([-0.5, 0, 0.5])[None, :, None]
        points = spine[:, None] + turn * width * edge - face * (np.abs(edge) * 2) ** 2 * width * 0.07
        normal = np.broadcast_to(face, points.shape) + turn * edge * 0.36
        if hug is not None:
            normal = unit(normal * .18 + self.skin.normal(points) * .82)
        cell = cell_uv(cell, np.broadcast_to([0, 0.5, 1], (rows + 1, 3)), np.broadcast_to(t, (rows + 1, 3)))
        self.mesh.grid(points, bone, SKIN, thin=1, cell=cell, normal=normal)

    def layer(self, x, start, stop, rows, columns, length, width, cell, bone="body", down=0.0, hug=0.75, lift=0.0, spread=1.0):
        """Rows of feathers on the skin between two side view points, front rows on top."""
        if self.level:
            return
        a, b = np.array(start, float), np.array(stop, float)
        for r in range(rows):
            for c in range(columns):
                # Neighbours sit half a row apart, so tips never line up in bands.
                s = (r + 0.5 * (c % 2) + self.rng.uniform(-0.28, 0.28)) / max(1, rows - 1)
                t = (c + 0.25 * (r % 2) + self.rng.uniform(-0.2, 0.2)) / max(1, columns)
                f = a[0] + (b[0] - a[0]) * s
                u = a[1] + (b[1] - a[1]) * t
                p = self.onto(f, u, x)
                if p is None:
                    continue
                n = self.skin.normal(p)
                way = side(-1, -down + self.rng.uniform(-0.10, 0.10))
                way = way - n * (way @ n)
                size = self.rng.uniform(0.84, 1.16) * (1 + (spread - 1) * s)
                self.card(p, way, n, length * size, width * size, cell, B[bone], 0.03, 3, hug=hug,
                          lift=lift + 0.0016 * (1 - s), tilt=self.rng.uniform(-0.06, 0.06))

    def onto(self, f, u, x):
        """The skin at a place in the side view, coming in from that side."""
        p = side(f, u, x * 0.35)
        for _ in range(60):
            d = float(self.skin.distance(p))
            if d < 2e-4:
                return p
            p = p - [x * d * 0.7, 0, 0]
            if p[0] * x < 0:
                return None
        return None

    def folded(self, x):
        s = self.spec["fold"]
        if self.level:
            p = side(*s["shoulder"][:2]) + [x * s["out"], 0, 0]
            self.card(p, side(-1, s["drop"]), np.array([x, 0.9, 0]), s["length"], s["width"], TERTIAL, B["fold"], 0.05)
            return
        for group in s["layers"]:
            self.layer(x, **{"bone": "fold", **group})
        # Primary tips reach out over the rump, longest at the bottom.
        f, u = s["tips"]
        for i in range(s.get("count", 6)):
            p = self.onto(f, u - i * s["step"], x)
            if p is None:
                p = side(f, u - i * s["step"], x * s["out"] * 0.5)
            n = self.skin.normal(p)
            way = side(-1, s["rise"]) + [-x * s.get("cross", 0.22), 0, 0]
            self.card(p + n * 0.002 * (7 - i) / 7, way, unit(n * [1, 0.4, 0.2] + [0, 0.35, 0]), s["reach"] * (1 - 0.09 * (5 - i)),
                      s["reach"] * 0.17, PRIMARY, B["fold"], 0.04, 5)

    def tail(self):
        s = self.spec["tail"]
        root = side(*s["root"])
        n = 3 if self.level else s.get("count", 12)
        for i in range(n):
            t = i / (n - 1) * 2 - 1
            a = t * s["spread"]
            # Raised tail fans curl upwards, with the outer rectrices stepping down each side.
            rise = s.get("rise", 0) - abs(t) * s.get("cup", 0)
            way = side(-np.cos(a), rise) + [np.sin(a), 0, 0]
            size = s["length"] * (1 + s.get("fork", 0) * (abs(t) - 0.5))
            wide = s["width"] * (2.6 if self.level else 1)
            self.card(root + [t * s["base"], -abs(t) * s["base"] * 0.25 + 0.0006 * (n - abs(i - n / 2)), 0], way,
                      [t * s.get("roll", .25), 1, 0], size, wide, OUTER if s.get("outer") and abs(t) > 0.9 else TAIL, B["tail"], 0.02, 5)

    def wing(self, x):
        """An open wing in its glide shape: a lofted arm under small feathers, then the flight feathers."""
        w = self.spec["wing"]
        tag = "L" if x < 0 else "R"
        arm, fore, hand = self.joints(x)
        span, chord, thick = w["span"], w["chord"], w["thick"]
        dressed = "contour" in self.spec
        if dressed:
            thick *= 1.34
        bones = [B[k + tag] for k in ("arm", "fore", "hand")]
        # Leading edge through the joints, out to just short of the wing tip.
        # The carpal coverts overlap the bases of the outer primaries, even as the hand flexes.
        r = np.linspace(-0.02, 0.83, 7 if self.level else 22)
        lead = np.interp(r, [0, 0.20, 0.46, 0.60, 0.74, 0.83], [0, w["bend"] * 0.55 + chord * 0.02, w["bend"] + chord * 0.05,
                                                         w["bend"] * .9, w["bend"] * .50, w["bend"] * .04])
        if "leading" in w:
            lead += chord * np.interp(r, *zip(*w["leading"]))
        deep = chord * np.interp(r, [0, 0.2, 0.46, 0.62, 0.74, 0.83], [.63, .64, .58, .45, .32, .1])
        a = np.linspace(0, 2 * np.pi, 7 if self.level else 17)
        # Once round the section: over the top from the trailing edge, back underneath.
        c = (1 + np.cos(a)) / 2
        depth = np.where(a <= np.pi, 0.10 * np.sin(a) + 0.05 * np.sin(2 * a), 0.05 * np.sin(a) + 0.02 * np.sin(2 * a))
        f, u, out = w["shoulder"]
        points = np.stack(np.broadcast_arrays(
            x * (out + span * r)[:, None],
            u + (np.sin(np.pi * c)[None] * 0.05 * deep[:, None] + depth[None] * deep[:, None] * thick
                 * np.interp(r, [0, 0.5, 0.74], [1.5, 0.9, 0.5])[:, None]),
            -(f + lead[:, None] - c[None] * deep[:, None])), -1)
        share = np.clip(np.stack([1 - (r - 0.14) / 0.12, np.minimum((r - 0.14) / 0.12, 1 - (r - 0.42) / 0.08), (r - 0.42) / 0.08], 1), 0, 1)
        given = np.broadcast_to([*bones, 0], (len(r), len(a), 4))
        weights = np.broadcast_to(np.pad(share, ((0, 0), (0, 1)))[:, None], given.shape)
        coord = np.stack(np.broadcast_arrays(r[:, None], a[None]), -1)
        # The rings start at the trailing edge. Mesh.grid crosses the ring tangent with the span.
        order = slice(None) if x < 0 else slice(None, None, -1)
        self.mesh.grid(points[:, order], 0, WING, coord[:, order], closed=True, bones=given, weights=weights)

        up = np.array([0.0, 1, 0])
        n = 4 if self.level else w.get("primaries", 10)
        for i in range(n):
            t = i / (n - 1)  # 0 at the wrist, 1 at the tip
            place = 0.48 + 0.24 * t
            root = np.array([x * (out + span * place), u + 0.0008 * i, -(f + np.interp(place, r, lead) - chord * 0.12 * (1 - t))])
            a = w.get("sweep", 1.35) * t ** 0.85 + 0.08 + .023 * np.sin(8 * t)
            way = np.array([x * np.sin(a), 0, np.cos(a)])
            tip = np.interp(t, *zip(*w["tip"])) * span
            width = chord * w["narrow"] * (2.6 if self.level else 1) * (1.75 - 0.75 * t)
            if dressed:
                # Narrow the last fingers and twist them apart under load.
                width *= np.interp(t, [0, .55, 1], [1, .96, w.get("finger", .70)])
                way[1] = .028 * np.sin(2.4 * i)
            cell = PRIMARY if t < w.get("outer", 2) else OUTER
            self.card(root, way, up, tip, width, cell, bones[2], w.get("curl", -0.05) * t, 6,
                      x * (.10 + .12 * t if dressed else .10))
        n = 3 if self.level else w.get("secondaries", 13)
        for i in range(n):
            t = i / (n - 1)
            place = 0.03 + 0.45 * t
            bone = bones[0] if place < 0.20 else bones[1]
            root = np.array([x * (out + span * place), u - 0.0008, -(f + np.interp(place, r, lead) - chord * 0.34)])
            way = np.array([x * (0.02 + 0.14 * t), 0, 1])
            self.card(root, way, up, chord * w.get("inner", 0.70) * (1 + .021 * np.sin(37 * t)), chord * w.get("secondary", .24) * (3 if self.level else 1), SECONDARY, bone, 0.05, 4, 0.10 * x)
        if self.level:
            return
        if dressed:
            if not self.spec.get("chick"):
                self.coverts(x, bones, r, lead, deep, thick)
            return
        # Greater coverts lie over the roots of the flight feathers, above and below.
        for above in (1, -1):
            for i in range(20):
                place = 0.04 + 0.52 * i / 19
                bone = bones[0] if place < 0.20 else bones[1] if place < 0.46 else bones[2]
                root = np.array([x * (out + span * place), u + above * chord * 0.018, -(f + np.interp(place, r, lead) - chord * 0.24)])
                self.card(root, np.array([x * (0.05 + 0.5 * max(0, place - 0.35)), -0.03 * above, 1]), up * above, chord * 0.36,
                          chord * 0.13, COVERT, bone, 0.02, 3)

    def coverts(self, x, bones, stations, lead, depth, thick):
        """Shingle three tracts over the curved leading edge, stopping short of the outer fingers."""
        w = self.spec["wing"]
        f, u, out = w["shoulder"]
        for above in (1, -1):
            # Fractions of the local arm chord, from the leading edge.
            for row, (count, start, end) in enumerate(((23, .46, 1.21), (28, .28, .91), (35, .10, .64))):
                for i in range(count):
                    t = (i + .5 * (row % 2) + self.rng.uniform(-.16, .16)) / count
                    s = .018 + .71 * t
                    d = np.interp(s, stations, depth)
                    front = f + np.interp(s, stations, lead)
                    bone = bones[0] if s < .20 else bones[1] if s < .46 else bones[2]
                    camber = np.interp(s, [0, .5, .74], [1.5, .9, .5])
                    lift = ((.086 if above > 0 else -.046) * thick * camber + .039) * d
                    root = [x * (out + w["span"] * s), u + lift, -front + d * start]
                    way = [x * (.10 + 1.2 * max(0, s - .36)), -.02 * above, 1]
                    length = d * (end - start) * self.rng.uniform(.89, 1.11)
                    width = w["span"] * 1.21 / count
                    cell = w["coverts"][above][row] if "coverts" in w else COVERT
                    self.card(root, way, [0, above, 0], length, width, cell, bone,
                              arch=.10 if row == 0 else .045, rows=3, tilt=x * self.rng.uniform(.03, .13))
