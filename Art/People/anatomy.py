"""One standing person: joints, skin weights, and how age and build change them.

X right, Y up, -Z ahead, metres, feet on Y 0. `Game/People/Figure.swift` lists the same bones in the same order.
"""

import numpy as np
from scipy.sparse import coo_matrix

PELVIS, SPINE, CHEST, NECK, HEAD = range(5)
CLAVICLE, UPPER, FOREARM, HAND, THIGH, SHIN, FOOT = range(7)
COUNT = 19
SPINES = {"man": [(0, 0.94, 0.0), (0, 1.05, 0.030), (0, 1.27, 0.038), (0, 1.515, 0.030), (0, 1.592, 0.0)],
          "woman": [(0, 0.89, 0.0), (0, 0.99, 0.022), (0, 1.19, 0.030), (0, 1.410, 0.022), (0, 1.485, 0.0)]}
SHOULDER = {"man": (0.186, 1.438, 0.015), "woman": (0.152, 1.335, 0.008)}
ELBOW = {"man": 1.164, "woman": 1.090}
HIP = {"man": (0.092, 0.925, 0.0), "woman": (0.088, 0.870, 0.0)}
KNEE = {"man": 0.505, "woman": 0.480}


def side_bone(side, bone):
    """Left is 0, right is 1."""
    return 5 + 7 * side + bone


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def step(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def links(quads, count):
    e = np.concatenate([quads[:, [k, (k + 1) % quads.shape[1]]] for k in range(quads.shape[1])])
    e = np.concatenate([e, e[:, ::-1]])
    m = coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), (count, count)).tocsr()
    m.data[:] = 1
    return m.multiply(1 / np.maximum(1, m.sum(1))).tocsr()


def normals_of(place, triangles):
    a, b, c = (place[triangles[:, k]] for k in range(3))
    face = np.cross(b - a, c - a)
    out = np.zeros_like(place)
    for k in range(3):
        np.add.at(out, triangles[:, k], face)
    return unit(out)


class Person:
    def __init__(self, folder, sex):
        data = np.load(folder / f"{sex}.npz")
        self.sex, self.place, self.quads, self.eyes = sex, data["place"], data["quads"], data["eyes"]
        tile = np.floor(data["uv"].mean(1)).astype(int)
        self.part = np.zeros((len(self.place), 9), bool)
        for column in range(9):
            rows = (0, 2) if column in (0, 1, 2) else (0, 2)
            mine = (tile[:, 0] == column) & np.isin(tile[:, 1], rows)
            self.part[np.unique(self.quads[mine]), column] = True
        self.torso = np.zeros(len(self.place), bool)
        self.torso[np.unique(self.quads[(tile[:, 0] < 3) & np.isin(tile[:, 1], (1, 3))])] = True
        self.link = links(self.quads, len(self.place))
        self.joints = self.find_joints()
        self.weights = self.bind()

    def find_joints(self):
        p, part = self.place, self.part
        out = np.zeros((COUNT, 3))
        out[:5] = SPINES[self.sex]
        for side, s in ((0, -1), (1, 1)):
            mine = p[:, 0] * s > 0
            shoulder = np.array(SHOULDER[self.sex]) * [s, 1, 1]
            elbow = p[mine & part[:, 3] & (abs(p[:, 1] - ELBOW[self.sex]) < 0.012)].mean(0)
            wrist = p[mine & part[:, 3] & part[:, 2]].mean(0)
            shin = part[:, 7] | part[:, 8]
            knee = p[mine & shin & (abs(p[:, 1] - KNEE[self.sex]) < 0.012)].mean(0)
            ankle = p[mine & shin & part[:, 4]].mean(0)
            for bone, at in ((CLAVICLE, [s * 0.03, shoulder[1] + 0.015, -0.015]), (UPPER, shoulder), (FOREARM, elbow),
                             (HAND, wrist), (THIGH, np.array(HIP[self.sex]) * [s, 1, 1]), (SHIN, knee), (FOOT, ankle)):
                out[side_bone(side, bone)] = at
        return out

    def bind(self):
        p, j = self.place, self.joints
        w = np.zeros((len(p), COUNT))
        y = p[:, 1]
        spine, chest = step(j[SPINE, 1] - 0.05, j[SPINE, 1] + 0.07, y), step(j[CHEST, 1] - 0.08, j[CHEST, 1] + 0.05, y)
        back = np.clip(p[:, 2] / 0.1, -1, 1) * 0.02
        neck, head = step(j[NECK, 1] - 0.03, j[NECK, 1] + 0.03, y - back), step(j[HEAD, 1] - 0.03, j[HEAD, 1] + 0.02, y + back * 1.5)
        head = np.where(p[:, 2] < -0.05, step(j[HEAD, 1] - 0.09, j[HEAD, 1] - 0.05, y), head)
        w[:, PELVIS] = 1 - spine
        w[:, SPINE] = spine * (1 - chest)
        w[:, CHEST] = chest * (1 - np.maximum(neck, head))
        w[:, NECK] = chest * neck * (1 - head)
        w[:, HEAD] = head
        for side, s in ((0, -1), (1, 1)):
            mine = p[:, 0] * s > 0
            bone = [side_bone(side, b) for b in range(7)]
            shoulder, elbow, wrist, hip, knee, ankle = (j[bone[k]] for k in (UPPER, FOREARM, HAND, THIGH, SHIN, FOOT))
            down = unit(elbow - shoulder)
            limb = (self.part[:, 3] | (self.part[:, 2] & ~self.torso)) & mine
            near = mine & self.torso & (p[:, 0] * s > abs(shoulder[0]) - 0.055) & (y > shoulder[1] - 0.10)
            arm = np.where(limb, 1.0, 0.0) + np.where(near & ~limb, step(-0.045, 0.045, (p - shoulder) @ unit(down + [s * 0.6, 0, 0])), 0)
            fore = step(-0.028, 0.028, (p - elbow) @ unit(unit(wrist - elbow) + down))
            hand = step(-0.018, 0.018, (p - wrist) @ unit(wrist - elbow))
            leg = mine * step(0.055, -0.075, y - hip[1] + 0.35 * (abs(p[:, 0]) - abs(hip[0]))) * (~limb)
            shin = step(0.035, -0.035, y - knee[1])
            foot = step(0.018, -0.018, y - ankle[1] - 0.5 * np.minimum(0, p[:, 2] - ankle[2]))
            blade = mine * step(shoulder[1] - 0.09, shoulder[1] + 0.0, y) * step(0.04, 0.13, p[:, 0] * s) * (1 - np.maximum(neck, head)) * 0.8
            w *= (1 - np.clip(blade, 0, 1) * (~limb))[:, None]
            w[:, bone[CLAVICLE]] += blade * (~limb)
            w *= (1 - arm)[:, None]
            w[:, bone[UPPER]] += arm * (1 - fore)
            w[:, bone[FOREARM]] += arm * fore * (1 - hand)
            w[:, bone[HAND]] += arm * fore * hand
            w *= (1 - leg)[:, None]
            w[:, bone[THIGH]] += leg * (1 - shin)
            w[:, bone[SHIN]] += leg * shin * (1 - foot)
            w[:, bone[FOOT]] += leg * shin * foot
        for _ in range(9):
            w = 0.5 * w + 0.5 * (self.link @ w)
        return w / w.sum(1, keepdims=True)

    def shape(self, height=1.0, girth=1.0, belly=0.0, legs=1.0, head=1.0, face=1.0, chest=1.0, curl=0.35):
        """Grow, fatten or shrink the body bone by bone, and close the hands by `curl`."""
        old = self.joints
        self.close_hands(curl)
        parent = [0, 0, 1, 2, 3]
        for side in range(2):
            root = side_bone(side, 0)
            parent += [CHEST, root, root + 1, root + 2, PELVIS, root + 4, root + 5]
        length = np.ones(COUNT)
        for side in range(2):
            for bone in (THIGH, SHIN):
                length[side_bone(side, bone)] = legs
            for bone in (UPPER, FOREARM):
                length[side_bone(side, bone)] = 0.5 + 0.5 * legs
        new = old.copy()
        wide = np.array([chest, 1, 1])
        for b in range(1, COUNT):
            new[b] = new[parent[b]] + (old[b] - old[parent[b]]) * length[parent[b]] * (wide if parent[b] >= CHEST and b < 5 or b % 7 in (5, 6) else 1)
        out = np.zeros_like(self.place)
        for b in range(COUNT):
            q = self.place - old[b]
            limb = b >= 5 and (b - 5) % 7 in (UPPER, FOREARM, THIGH, SHIN)
            if limb:
                along = unit(old[b + 1] - old[b])
                a = (q @ along)[:, None] * along
                q = a * length[b] + (q - a) * girth
            elif b in (HEAD, NECK):
                q = q * (head if b == HEAD else (head + girth) / 2) * ([face, 1, 1] if b == HEAD else 1)
            elif b in (PELVIS, SPINE, CHEST):
                q = q * [girth * (chest if b == CHEST else 1), 1, girth]
            else:
                q = q * (0.5 + 0.5 * girth) if (b - 5) % 7 == CLAVICLE else q * (0.6 + 0.4 * head * 0.9)
            out += self.weights[:, [b]] * (new[b] + q)
        y = self.place[:, 1]
        middle = old[SPINE, 1] + 0.02
        front = np.clip(-self.place[:, 2] / 0.10 + 0.25, 0, 1) * self.torso
        out[:, 2] -= belly * 0.11 * front * np.exp(-(((y - middle) / 0.13) ** 2)) * np.exp(-((self.place[:, 0] / 0.13) ** 2))
        out[:, 0] *= 1 + belly * 0.16 * self.torso * np.exp(-(((y - middle) / 0.12) ** 2))
        eyes = (self.eyes - old[HEAD]) * head * [face, 1, 1] + new[HEAD]
        ground = out[:, 1].min()
        for a in (out, new, eyes):
            a[:, 1] -= ground
            a *= height
        self.place, self.joints, self.eyes, self.grown = out, new, eyes, height * head
        return self

    def close_hands(self, curl):
        p = self.place.copy()
        self.hands = []
        for side, s in ((0, -1), (1, 1)):
            wrist, elbow = self.joints[side_bone(side, HAND)], self.joints[side_bone(side, FOREARM)]
            mine = self.part[:, 2] & ~self.torso & (p[:, 0] * s > 0)
            q = p[mine] - wrist
            ahead = unit((q[np.argsort(q @ unit(wrist - elbow))[-60:]]).mean(0))
            flat = q - (q @ ahead)[:, None] * ahead
            across = np.linalg.svd(flat - flat.mean(0), full_matrices=False)[2][0]
            palm = unit(np.cross(ahead, across))
            palm *= np.sign(palm @ np.array([-s, 0, 0.0]))
            a, d = q @ ahead, q @ palm
            start, bend = 0.082, 24.0 * curl
            along = np.maximum(0, a - start)
            turn = np.minimum(along * bend, 3.6 * curl + 0.2)
            r = 1 / bend
            rest = along - turn * r
            new_a = np.minimum(a, start) + np.sin(turn) * (r - d) + np.cos(turn) * rest
            new_d = r - np.cos(turn) * (r - d) + np.sin(turn) * rest
            bent = np.where(along > 0, 1.0, 0.0)[:, None]
            q = q + bent * ((new_a - a)[:, None] * ahead + (new_d - d)[:, None] * palm)
            p[mine] = wrist + q
            # Where the fingers point, the way across the knuckles, and the way the palm faces.
            self.hands.append([ahead, np.cross(palm, ahead), palm])
        self.place = p
