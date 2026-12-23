"""Summer clothes, hair, hats and shoes, cut from the body they are for."""

import sys
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from anatomy import FOREARM, HAND, HEAD, NECK, PELVIS, SHIN, THIGH, UPPER, links, normals_of, side_bone, step, unit

from drape import Girth, trunk_share  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Paddler"))
from shapes import noise  # noqa: E402

# The game colours each of these per person. Same order as `Figure.Kind` in Swift.
SKIN, BROW, EYE, HAIR, TOP, BOTTOM, SHOE, SOLE, HAT, TRIM, WEBBING = range(11)


@dataclass
class Piece:
    kind: int
    place: np.ndarray
    triangles: np.ndarray
    weights: np.ndarray
    uv: np.ndarray
    tone: np.ndarray


def sheet(kind, place, faces, weights, uv=None, tone=None):
    place = np.asarray(place, float)
    faces = np.asarray(faces)
    if faces.shape[1] == 4:
        faces = np.vstack([faces[:, [0, 1, 2]], faces[:, [0, 2, 3]]])
    used, index = np.unique(faces, return_inverse=True)
    if uv is None:
        uv = np.stack([np.arctan2(place[:, 0], -place[:, 2]) * 0.15, place[:, 1]], 1)
    tone = np.full(len(place), 0.5) if tone is None else tone
    return Piece(kind, place[used], index.reshape(-1, 3), weights[used], uv[used], tone[used])


def rigid(count, bone):
    w = np.zeros((count, 19))
    w[:, bone] = 1
    return w


def grid(rows, columns, closed=False):
    r, c = np.meshgrid(np.arange(rows - 1), np.arange(columns if closed else columns - 1), indexing="ij")
    a, b = r * columns + c, r * columns + (c + 1) % columns
    return np.stack([a, b, b + columns, a + columns], -1).reshape(-1, 4)


class Dresser:
    def __init__(self, person):
        self.p = person
        q = person.quads
        self.normal = normals_of(person.place, np.vstack([q[:, [0, 1, 2]], q[:, [0, 2, 3]]]))
        calm = self.normal
        for _ in range(14):
            calm = unit(0.4 * calm + 0.6 * (person.link @ calm))
        self.calm = calm
        self.hidden = np.zeros(len(person.place), bool)
        # Girth of the shirt under a vest, for the spray deck's tunnel.
        self.waist = None
        j, s = person.joints, person.grown
        self.unit = person.joints[NECK, 1] / 1.515
        # Places on the head as the paddler's own head has them, so its hairline and lips can be drawn the same way.
        self.on_head = (person.place - person.eyes.mean(0)) / s + [0, 0.7856, -0.025]
        self.arm = np.zeros(len(person.place))
        self.limb = np.zeros(len(person.place), bool)
        for side, sign in ((0, -1), (1, 1)):
            a, b, c = (j[side_bone(side, k)] for k in (UPPER, FOREARM, HAND))
            mine = person.weights[:, [side_bone(side, k) for k in (UPPER, FOREARM, HAND)]].sum(1) > 0.5
            up, low = np.linalg.norm(b - a), np.linalg.norm(c - b)
            h = np.where((person.place - b) @ unit(c - b) > 0, up + (person.place - b) @ unit(c - b), (person.place - a) @ unit(b - a))
            self.arm = np.where(mine, h / (up + low), self.arm)
            self.limb |= mine
        self.bust = person.place[:, 1]

    def garment(self, kind, mask, ease, folds=0.004, seed=1, calm=5, straight=0.0, taper=None):
        """The skin inside `mask`, blown up by `ease`, with folds. With a `taper` it hangs loose round the trunk."""
        p = self.p
        quads = p.quads[mask[p.quads].all(1)]
        inside = mask.copy()
        inside[np.unique(p.quads[~mask[p.quads].all(1)])] = False
        deep = inside.copy()
        for _ in range(1):
            deep &= ~(p.link @ (~deep).astype(float) > 0)
        self.hidden |= deep
        place = p.place.copy()
        if straight:
            for side, sign in ((0, -1), (1, 1)):
                hip, knee, foot = (p.joints[side_bone(side, k)] for k in (THIGH, SHIN, SHIN + 1))
                y = place[:, 1]
                line = np.stack([np.interp(y, [foot[1], knee[1], hip[1]], [a[k] for a in (foot, knee, hip)]) for k in range(3)], 1)
                away = (place - line) * [1, 0, 1]
                r = np.linalg.norm(away, axis=1)
                mine = (place[:, 0] * sign > 0) & (y < hip[1] - 0.10 * self.unit)
                fit = straight * self.unit * np.interp(y / hip[1], [0, 0.55, 0.9], [0.92, 1.0, 1.1])
                r2 = np.where(mine, np.maximum(r, fit), r)
                place = line * [1, 0, 1] + place * [0, 1, 0] + away * (r2 / np.maximum(r, 1e-6))[:, None]
        own = links(quads, len(place))
        lonely = np.asarray(own.sum(1)).ravel() == 0
        place = place + self.calm * ease * self.unit
        held = np.unique(quads[~deep[quads].all(1)]) if len(quads) else []
        rim = np.zeros(len(place), bool)
        rim[np.unique(quads)] = True
        rim &= (p.link @ (~mask).astype(float)) > 0
        for _ in range(calm + 12):
            soft = own @ place
            soft[lonely] = place[lonely]
            place = 0.5 * place + 0.5 * soft
            # Cloth never dives into the body, and it spans the hollows.
            low = ((place - p.place) * self.calm).sum(1)
            place += self.calm * np.maximum(0, ease * self.unit * 0.8 - low)[:, None]
        loose = np.zeros(len(place))
        if taper is not None:
            arms = p.weights[:, [side_bone(side, UPPER) for side in (0, 1)]].sum(1)
            share = trunk_share(arms, p.place[:, 1], p.joints[side_bone(0, UPPER), 1])
            trunk = rim | inside
            self.girth = Girth(place[trunk & ~self.limb & (share > 0.05)], p.joints[2, 2] - 0.02, taper)
            hung = self.girth.fill(place, share)
            loose = np.linalg.norm(hung - place, axis=1) / self.unit
            place = hung
        n = noise(np.c_[place[:, 0] * 2.2, place[:, 1] * 0.8, place[:, 2] * 2.2], 0.075, seed)
        m = noise(place, 0.045, seed + 1)
        ridge = 1 - 2 * np.abs(n)
        amount = folds * self.unit * (0.55 + 0.45 * m) * (1 + np.minimum(loose * 40, 1.0))
        place += self.calm * (ridge * amount)[:, None]
        self.laid = place, quads, rim
        return sheet(kind, place, quads, p.weights, self.cloth_uv(p.place), 0.5 + 0.10 * ridge)

    def cloth_uv(self, place):
        return np.stack([np.arctan2(place[:, 0], -place[:, 2]) * 0.15, place[:, 1]], 1)

    def height(self, y):
        return self.p.joints[PELVIS, 1] + y * self.unit

    def top(self, kind=TOP, sleeve=0.42, hem=-0.10, neck=0.075, ease=0.014, seed=1, low=0.0):
        """`sleeve` is a share of the arm's length, 0 for none."""
        p = self.p
        y, x, z = p.place[:, 1], p.place[:, 0], p.place[:, 2]
        collar = p.joints[NECK]
        away = np.hypot(x, (z - collar[2]) * 1.1)
        body = ~self.limb & (y > self.height(hem)) & (y < collar[1] + 0.03 * self.unit)
        opening = (away < neck * self.unit) & (y > collar[1] - (0.05 + low) * self.unit + 0.35 * (z - collar[2])) | (y > collar[1] + 0.02 * self.unit)
        mask = body & ~opening & (p.weights[:, HEAD] < 0.3)
        mask |= self.limb & (self.arm < sleeve)
        return self.garment(kind, mask, ease, 0.0042, seed, taper=0.10)

    def legs(self, kind=BOTTOM, end=0.45, ease=0.008, straight=0.075, seed=5, waist=0.0, folds=0.004):
        """`end` is the hem's height as a share of the hip's."""
        p = self.p
        hip = p.joints[side_bone(0, THIGH), 1]
        y = p.place[:, 1]
        mask = ~self.limb & (y < self.height(waist)) & (y > end * hip)
        return self.garment(kind, mask, ease, folds, seed, straight=straight)

    def skirt(self, kind=TOP, end=0.52, flare=0.10, seed=9, waist=0.06):
        p = self.p
        hip = p.joints[side_bone(0, THIGH), 1]
        turn = np.linspace(0, 2 * np.pi, 97)[:-1]
        out = np.stack([np.sin(turn), 0 * turn, -np.cos(turn)], 1)
        top, bottom = self.height(waist), end * hip
        body = p.place[~self.limb & (p.place[:, 1] < top + 0.02)]
        rows, reach = 34, None
        places = []
        for k in range(rows):
            t = k / (rows - 1)
            y = top + (bottom - top) * t
            near = body[abs(body[:, 1] - y) < 0.02]
            r = ((near * [1, 0, 1]) @ out.T).max(0) + 0.010 * self.unit
            reach = r if reach is None else np.maximum(r, reach + flare * (bottom - top) / rows * -1 * step(0.0, 0.5, t) * 0.6)
            r = reach + 0.0
            wave = 0.018 * self.unit * t**1.3 * np.sin(turn * 9 + 1.5 * np.sin(turn * 2 + seed)) * (1 + 0.4 * np.sin(turn * 3))
            places.append(out * (r + wave)[:, None] + [0, y, 0])
        place = np.array(places)
        weights = np.zeros((rows * 96, 19))
        t = np.repeat(np.linspace(0, 1, rows), 96)
        across = np.tile(np.sin(turn), rows)
        leg = step(0.12, 0.45, t)
        right = step(-0.75, 0.75, across)
        weights[:, PELVIS] = 1 - leg
        weights[:, side_bone(1, THIGH)] = leg * right
        weights[:, side_bone(0, THIGH)] = leg * (1 - right)
        mask = ~self.limb & (p.place[:, 1] < top) & (p.place[:, 1] > bottom + 0.05)
        self.hidden |= mask
        uv = np.stack([np.tile(turn * 0.15, rows), place[..., 1].ravel()], 1)
        return sheet(kind, place.reshape(-1, 3), grid(rows, 96, True), weights, uv, 0.5 + 0.12 * np.tile(np.sin(turn * 9 + 1.5 * np.sin(turn * 2 + seed)), rows) * t)

    def swimwear(self, one_piece):
        p = self.p
        y, x, z = p.place[:, 1], np.abs(p.place[:, 0]), p.place[:, 2]
        hip = self.height(0)
        mask = ~self.limb & (y < self.height(0.02)) & (y > hip - 0.10 * self.unit + 0.55 * np.maximum(0, x - 0.04 * self.unit))
        chest = p.joints[2, 1]
        if one_piece:
            mask |= ~self.limb & (y > self.height(-0.01)) & (y < chest + 0.09 * self.unit)
        else:
            mask |= ~self.limb & (y > chest - 0.05 * self.unit) & (y < chest + 0.075 * self.unit)
        strap = ~self.limb & (abs(x - 0.075 * self.unit) < 0.011 * self.unit) & (y > chest) & (p.weights[:, NECK] + p.weights[:, HEAD] < 0.3)
        return self.garment(BOTTOM, mask | strap, 0.003, 0.0, calm=0)

    def shoes(self):
        """Feet without toes, a flat sole under them."""
        p = self.p
        foot = p.part[:, 4]
        quads = p.quads[foot[p.quads].all(1)]
        place = p.place.copy()
        for _ in range(26):
            place = np.where(foot[:, None], 0.5 * place + 0.5 * (p.link @ place), place)
        place += self.calm * 0.010 * self.unit * foot[:, None]
        place[:, 1] = np.maximum(place[:, 1], 0)
        ankle = p.joints[side_bone(0, SHIN + 1), 1]
        low = place[quads].mean(1)[:, 1] < 0.022 * self.unit
        self.hidden |= foot
        w = p.weights
        cut = place[quads].mean(1)[:, 1] < ankle + 0.02
        return [sheet(SHOE, place, quads[~low & cut], w), sheet(SOLE, place, quads[low], w)]

    def head_points(self, turn, rise, r, centre=(0, 0.812, 0.045)):
        d = np.stack([np.cos(rise) * np.sin(turn), np.sin(rise), -np.cos(rise) * np.cos(turn)], -1)
        return self.from_head(np.asarray(centre) + d * r[..., None])

    def from_head(self, q):
        return (q - [0, 0.7856, -0.025]) * self.p.grown + self.p.eyes.mean(0)

    def hair(self, style, seed=3):
        p, q = self.p, self.on_head
        x, y, z = np.abs(q[:, 0]), q[:, 1], q[:, 2]
        down = {"bald": 0.0, "short": 0.0, "medium": 0.0}.get(style, 0.012)
        line = np.interp(z, [-0.06, -0.03, 0.005, 0.032, 0.060, 0.085, 0.13], [0.846, 0.843, 0.815, 0.785, 0.772, 0.735, 0.725 - down])
        line = line + 0.004 * noise(q, 0.014, seed) + 0.007 * noise(q * [1, 0.4, 1], 0.022, seed + 5) * step(0.07, 0.03, z)
        ear = (x > 0.070) & (abs(z - 0.062) < 0.028) & (y < 0.802)
        mask = (y > line) & ~ear & (p.weights[:, HEAD] > 0.5) & p.part[:, 0]
        if style == "bald":
            mask &= (y < 0.835) | (z > 0.12) & (y < 0.85)
        quads = p.quads[mask[p.quads].all(1)]
        thick = {"bald": 0.004, "short": 0.010, "medium": 0.017, "bun": 0.009, "tail": 0.010, "bob": 0.017, "long": 0.017}[style]
        lift = thick * step(0, 0.022, y - line) * (0.85 + 0.30 * noise(q * [1, 0.35, 0.6], 0.012, seed) + 0.40 * noise(q * [1, 0.3, 0.45], 0.026, seed + 7)) + 0.0015
        lift += thick * 0.5 * step(0.86, 0.90, y) * (style in ("medium", "short"))
        place = p.place + self.calm * (lift * p.grown)[:, None]
        uv = np.stack([np.arctan2(q[:, 0], -q[:, 2]) * 0.1, y], 1)
        tone = np.clip(0.5 + 0.22 * noise(np.c_[q[:, 0] * 3, q[:, 1] * 0.5, q[:, 2]], 0.010, seed + 1), 0, 1)
        pieces = [sheet(HAIR, place, quads, p.weights, uv, tone)]
        if style in ("bob", "long"):
            end = 0.700 if style == "bob" else 0.600
            turn = np.radians(np.linspace(68, 292, 57))
            rows = np.linspace(0, 1, 18)
            wide = np.interp(rows, [0, 0.35, 0.8, 1], [0.088, 0.098, 0.100, 0.088])[:, None]
            ruffle = 0.004 * np.sin(turn * 23 + 2 * np.sin(turn * 5)) * rows[:, None]
            sheet_ = np.stack([np.sin(turn) * (wide + ruffle), 0.830 + (end - 0.830) * rows[:, None] + 0 * turn, 0.045 - np.cos(turn) * (wide * 1.12 + ruffle)], -1)
            inner = sheet_ * [0.93, 1, 1] + [0, 0, 0.0]
            for layer in (sheet_, inner):
                tone2 = np.broadcast_to(0.5 + 0.25 * np.sin(turn * 23 + 2 * np.sin(turn * 5)), layer.shape[:2]).ravel()
                w = rigid(layer[..., 0].size, HEAD)
                if style == "long":
                    t = np.repeat(step(0.55, 1.0, rows), 57) * 0.6
                    w[:, HEAD], w[:, 2] = 1 - t, t
                pieces.append(sheet(HAIR, self.from_head(layer.reshape(-1, 3)), grid(18, 57), w, None, tone2))
        if style == "bun":
            pieces.append(self.ball(HAIR, (0, 0.862, 0.128), (0.036, 0.032, 0.032)))
        if style == "tail":
            t = np.linspace(0, 1, 16)
            path = np.stack([0.010 * np.sin(t * 4), 0.850 - 0.19 * t**1.4, 0.135 + 0.055 * np.sin(np.pi * np.minimum(1, t * 1.3)) * 0.9], 1)
            r = np.interp(t, [0, 0.12, 0.5, 1], [0.012, 0.022, 0.024, 0.004])
            a = np.linspace(0, 2 * np.pi, 19)[:-1]
            ring = path[:, None] + np.stack([np.cos(a), 0 * a, np.sin(a)], 1)[None] * r[:, None, None]
            pieces.append(sheet(HAIR, self.from_head(ring.reshape(-1, 3)), grid(16, 18, True), rigid(16 * 18, HEAD), None,
                                np.tile(0.5 + 0.2 * np.sin(a * 6), 16)))
        return pieces

    def ball(self, kind, centre, size):
        a, b = np.meshgrid(np.linspace(-np.pi / 2, np.pi / 2, 12), np.linspace(0, 2 * np.pi, 21)[:-1], indexing="ij")
        d = np.stack([np.cos(a) * np.cos(b), np.sin(a), np.cos(a) * np.sin(b)], -1) * size
        return sheet(kind, self.from_head(np.asarray(centre) + d.reshape(-1, 3)), grid(12, 20, True), rigid(240, HEAD), None,
                     0.5 + 0.2 * np.sin(b * 8).ravel())

    def hat(self, style):
        """A crown and a brim turned round the head."""
        a = np.linspace(0, 2 * np.pi, 65)[:-1]
        # Radius and height of the outline, from the brim's edge to the top.
        outline = {"sun": [(0.190, -0.024), (0.150, -0.006), (0.104, 0.004), (0.100, 0.030), (0.096, 0.066), (0.078, 0.086), (0.040, 0.092), (0.0, 0.092)],
                   "cap": [(0.099, 0.000), (0.101, 0.018), (0.098, 0.045), (0.086, 0.070), (0.062, 0.088), (0.030, 0.096), (0.0, 0.097)],
                   "officer": [(0.099, 0.000), (0.100, 0.034), (0.128, 0.060), (0.130, 0.070), (0.112, 0.078), (0.060, 0.080), (0.0, 0.080)]}[style]
        r, h = np.array(outline).T
        fine = np.linspace(0, len(r) - 1, 26)
        r, h = np.interp(fine, np.arange(len(r)), r), np.interp(fine, np.arange(len(h)), h)
        wave = (0.010 * np.sin(a * 2 + 0.6) + 0.005 * np.sin(a * 5)) * np.clip((r[:, None] - 0.105) / 0.08, 0, 1) if style == "sun" else 0
        place = np.stack([np.sin(a) * r[:, None] * 0.90, 0.836 + h[:, None] + 0 * a + wave, 0.045 - np.cos(a) * r[:, None] * 1.10], -1)
        place[..., 1] -= 0.17 * (place[..., 2] - 0.045)
        w = rigid(26 * 64, HEAD)
        band = {"sun": (0.100, 0.022), "cap": (0, -1), "officer": (0.10, 0.018)}[style]
        quads = grid(26, 64, True)
        rows = np.repeat(np.arange(25), 64)
        ribbon = np.abs(h[rows] - band[1]) < (0.014 if style != "cap" else 0)
        pieces = [sheet(HAT, self.from_head(place.reshape(-1, 3)), quads[~ribbon], w)]
        if ribbon.any():
            pieces.append(sheet(TRIM, self.from_head(place.reshape(-1, 3)), quads[ribbon], w))
        if style != "sun":
            b = np.linspace(-1.0, 1.0, 25)
            t = np.linspace(0, 1, 7)[:, None]
            long = 0.066 * np.cos(b * np.pi / 2 / 1.02) ** 0.6
            root = np.stack([np.sin(b) * 0.099 * 0.90, 0.838 + 0 * b, 0.045 - np.cos(b) * 0.099 * 1.10], 1)
            root[:, 1] -= 0.17 * (root[:, 2] - 0.045)
            peak = root + (t * long)[..., None] * np.array([0, -0.28, -1.0]) - (t * 0)[..., None]
            peak[..., 1] -= 1.6 * peak[..., 0] ** 2 * t
            for lower in (0, 0.003):
                pieces.append(sheet(TRIM, self.from_head(peak.reshape(-1, 3) - [0, lower, 0]), grid(7, 25), rigid(175, HEAD)))
        # Hair under the crown stays out of it.
        crown = (self.on_head[:, 1] > 0.848 - 0.17 * (self.on_head[:, 2] - 0.045)) & (self.p.weights[:, HEAD] > 0.5)
        self.hidden |= crown
        return pieces

    def eyes(self):
        pieces = []
        for eye in self.p.eyes:
            polar, a = np.meshgrid(np.linspace(0, 1, 9) ** 1.2 * 1.7, np.linspace(0, 2 * np.pi, 17)[:-1], indexing="ij")
            d = np.stack([np.sin(polar) * np.cos(a), np.sin(polar) * np.sin(a), -np.cos(polar)], -1).reshape(-1, 3)
            uv = np.stack([polar * np.cos(a), polar * np.sin(a)], -1).reshape(-1, 2)
            pieces.append(sheet(EYE, eye + d * 0.0127 * self.p.grown, grid(9, 16, True), rigid(len(d), HEAD), uv))
        return pieces

    def skin(self):
        """Whatever the clothes leave bare. Blood is in the tone: lips, cheeks, nose, knees and elbows."""
        p, q = self.p, self.on_head
        x, y, z = np.abs(q[:, 0]), q[:, 1], q[:, 2]
        head = p.weights[:, HEAD] > 0.5
        tone = 0.42 + 0.08 * noise(p.place, 0.05, 2)
        upper = np.interp(x, [0, 0.005, 0.012, 0.022, 0.0275], [0.7125, 0.7140, 0.7130, 0.7085, 0.7055])
        lower = np.interp(x, [0, 0.010, 0.020, 0.0275], [0.6935, 0.6940, 0.6980, 0.7050])
        lips = head & (z < -0.036) & (x < 0.026) & (y < upper) & (y > lower)
        cheek = head * np.exp(-((x - 0.045) / 0.02) ** 2 - ((y - 0.752) / 0.018) ** 2) * (z < 0.01)
        nose = head * np.exp(-((x / 0.016) ** 2) - ((y - 0.747) / 0.014) ** 2) * (z < -0.04)
        tone = np.clip(tone + 0.45 * lips + 0.12 * cheek + 0.16 * nose, 0, 1)
        brow = head & (z < 0) & (np.abs(y - np.interp(x, [0.012, 0.03, 0.045, 0.058], [0.8085, 0.8120, 0.8110, 0.8045])) < 0.0026) & (x > 0.012) & (x < 0.057)
        quads = p.quads[~self.hidden[p.quads].all(1)]
        inner = p.part[:, 1] & ~self.torso_edge() & head
        quads = quads[~inner[quads].all(1)]
        dark = brow[quads].sum(1) >= 3
        return [sheet(SKIN, p.place, quads[~dark], p.weights, None, tone), sheet(BROW, p.place + self.normal * 0.0006, quads[dark], p.weights)]

    def torso_edge(self):
        return self.p.torso
