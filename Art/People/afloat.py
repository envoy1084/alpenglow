"""What the other kayakers wear afloat: a buoyancy vest with its pockets and webbing, and a spray deck."""

import numpy as np
from anatomy import PELVIS, UPPER, side_bone, step
from drape import Girth
from wardrobe import TRIM, WEBBING, grid, sheet

import spraydeck  # from Art/Paddler, which wardrobe puts on the path

FOAM = 0.040
# Seated: the pelvis joint in the kayak, and the height at which the deck meets the waist. Mirrors `Crowd.paddle`.
SEAT, FOOT = np.array([0, 0.07, 0.13]), 0.262


def panel(v, low, high, edge=0.012):
    return step(low, low + edge, v) * step(high, high - edge, v)


def vest(self):
    """Foam over the shirt. Dark webbing marks the zip, the belt, the side straps and the pocket flaps."""
    p, unit = self.p, self.unit
    shirt = self.laid[0]
    self.waist = Girth(shirt[~self.limb & (p.place[:, 1] > self.height(0.02)) & (p.place[:, 1] < self.height(0.36))], self.girth.middle, 0)
    y, x = p.place[:, 1], np.abs(p.place[:, 0])
    shoulder = p.joints[side_bone(0, UPPER), 1]
    mask = ~self.limb & (y > self.height(0.185)) & (y < p.joints[3, 1] + 0.02)
    mask &= (x < 0.160 * unit) | (y < shoulder - 0.12 * unit)
    mask &= (np.hypot(x, p.place[:, 2] - p.joints[3, 2]) > 0.074 * unit) | (y < shoulder - 0.01)
    kept = self.hidden.copy()
    foam = self.garment(TRIM, mask, FOAM, 0.0012, 21, calm=6, taper=0.05)
    self.hidden = kept
    place, quads, rim = self.laid
    turn = self.girth.angle(place)
    round_, high = np.abs(turn) * 0.15, (y - p.joints[PELVIS, 1]) / unit
    pocket = panel(round_, 0.028, 0.118) * panel(high, 0.215, 0.315)
    seam = np.exp(-((round_ / 0.008) ** 2)) * (high < 0.45) + np.exp(-(((round_ - 0.165) / 0.007) ** 2)) * (high < 0.36)
    out = np.stack([np.sin(turn), 0 * turn, -np.cos(turn)], 1)
    trunk = step(shoulder + 0.01, shoulder - 0.05, y)
    place = place + out * ((0.013 * pocket - 0.010 * seam) * trunk)[:, None]
    # The rim turns in to the shirt, so the foam shows its thickness.
    place[rim] = shirt[rim] + self.calm[rim] * 0.006
    middle_round, middle_high = round_[quads].mean(1), high[quads].mean(1)
    dark = (middle_round < 0.009) & (middle_high < 0.46)
    dark |= abs(middle_high - 0.203) < 0.011
    dark |= (abs(middle_high - 0.330) < 0.010) & (middle_round > 0.125) & (middle_round < 0.34)
    dark |= (middle_round > 0.03) & (middle_round < 0.116) & (abs(middle_high - 0.300) < 0.010)
    dark |= (abs(x[quads].mean(1) - 0.088 * unit) < 0.012) & (middle_high > 0.40)
    tone = 0.5 - 0.25 * seam
    return [sheet(TRIM, place, quads[~dark], p.weights, foam_uv(self), tone), sheet(WEBBING, place, quads[dark], p.weights, foam_uv(self), tone)]


def foam_uv(self):
    return self.cloth_uv(self.p.place)


def spray_deck(folder, person, waist):
    """The sheet from the cockpit's rim to the waist. Bone 0 is the kayak, bone 1 the waist."""
    out, reach, top = spraydeck.rim(np.load(folder / "kayak.npz")["Coaming"])
    out, reach, top = out[::4], reach[::4], top[::4]
    turn = np.arctan2(out[:, 0], -out[:, 2])
    lift = person.joints[PELVIS, 1] - SEAT[1]

    def ring(height, more):
        r = waist.radius(turn, np.full(len(turn), height + lift)) + more
        return out * r[:, None] + [0, height, SEAT[2] + waist.middle - 0.10 * (height - 0.18)]

    rim = [out * (reach + a)[:, None] + np.c_[0 * top, top + b, 0 * top] for a, b in ((0.004, -0.020), (0.006, -0.006), (0.0, 0.004))]
    rows, share = list(rim), [0.0] * len(rim)
    end = ring(FOOT, 0.034)
    for v in np.linspace(0, 1, 15)[1:]:
        at = rim[-1] * (1 - v) + end * v
        knees = np.exp(-(((np.abs(at[:, 0]) - 0.105) / 0.055) ** 2) - ((at[:, 2] + 0.20) / 0.13) ** 2)
        at[:, 1] += 4 * v * (1 - v) * (0.020 * knees - 0.006) + 0.016 * step(0.8, 1, v)
        rows.append(at)
        share.append(v**1.5)
    for v in np.linspace(0, 1, 8)[1:]:
        rows.append(ring(FOOT + 0.016 + 0.10 * v, 0.010 + 0.024 * (1 - v) ** 4))
        share.append(1.0)
    weights = np.zeros((len(rows) * len(turn), 19))
    weights[:, 1] = np.repeat(share, len(turn))
    weights[:, 0] = 1 - weights[:, 1]
    faces = grid(len(rows), len(turn), True)[:, ::-1]
    return [sheet(WEBBING, np.concatenate(rows), faces, weights)]
