"""Close the sculpted hand round the paddle shaft.

Works on the left hand in kayak axes. The right one is its mirror image.
"""

import numpy as np
from scipy.optimize import least_squares
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra

SHAFT = 0.0145
KNUCKLE_DEPTH = 0.0085
# Bone lengths from the tip back to the knuckle, thumb first, for a hand 0.19 m long.
BONES = {
    "thumb": (0.031, 0.036, 0.046),
    "index": (0.025, 0.026, 0.047),
    "middle": (0.026, 0.031, 0.052),
    "ring": (0.026, 0.029, 0.048),
    "little": (0.023, 0.021, 0.039),
}
REST = {"index": (0.9, 1.35, 0.6), "middle": (0.95, 1.4, 0.6), "ring": (1.0, 1.4, 0.6), "little": (1.0, 1.3, 0.6)}


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def turn(axis, angle):
    k = unit(np.asarray(axis, float))
    c = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
    return np.eye(3) + np.sin(angle) * c + (1 - np.cos(angle)) * c @ c


def edges(quads):
    e = np.concatenate([quads[:, [0, 1]], quads[:, [1, 2]], quads[:, [2, 3]], quads[:, [3, 0]]])
    e = np.sort(e[e[:, 0] != e[:, 1]], 1)
    return np.unique(e, axis=0)


class Finger:
    def __init__(self, name, tip, walk, place):
        """`walk` is the distance over the skin from the tip."""
        self.name, self.lengths = name, BONES[name]
        rings = np.arange(0.006, 0.062, 0.004)
        centre = np.array([place[abs(walk - r) < 0.003].mean(0) for r in rings])
        near = place[walk < 0.012]
        free = sum(self.lengths[:2]) + (0.012 if name != "thumb" else 0.0)
        good = rings < free
        rings, centre = rings[good], centre[good]
        direction = unit(centre[-1] - centre[-4])
        line = np.vstack([near[np.argmax(near @ -direction)], centre, centre[-1] + direction * 0.06])
        along = np.r_[0, np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))]
        at = np.cumsum(self.lengths)
        # Joints from the knuckle outwards, then the tip.
        self.joints = np.array([[np.interp(d, along, line[:, k]) for k in range(3)] for d in (*at[::-1], 0)])
        self.radius = np.array(
            [np.linalg.norm(place[abs(walk - r) < 0.003] - c, axis=1).mean() for r, c in zip(rings, centre)]
        )
        self.girth = np.array([self.radius[-1], self.radius[len(rings) // 2], self.radius[1]])


def find_fingers(place, quads, wrist):
    e = edges(quads)
    w = np.linalg.norm(place[e[:, 0]] - place[e[:, 1]], axis=1)
    graph = coo_matrix((w, (e[:, 0], e[:, 1])), (len(place),) * 2)
    start = np.argmin(np.linalg.norm(place - wrist, axis=1))
    far = dijkstra(graph, False, start)
    far[~np.isfinite(far)] = -1
    tips, walks = [], []
    score = far.copy()
    order = np.argsort(-score)
    for i in order:
        if all(np.linalg.norm(place[i] - place[t]) > 0.018 for t in tips):
            walk = dijkstra(graph, False, i)
            # A real tip is the farthest point for a good way round it.
            if far[i] >= far[walk < 0.02].max() - 1e-6:
                tips.append(i)
                walks.append(walk)
        if len(tips) == 5:
            break
    # The thumb leads towards the bow, then the fingers follow in order.
    names = ["thumb", "index", "middle", "ring", "little"]
    ranked = np.argsort([place[t][2] for t in tips])
    return [Finger(n, tips[k], walks[k], place) for n, k in zip(names, ranked)], [walks[k] for k in ranked]


class Hand:
    def __init__(self, place, quads, wrist):
        self.place, self.quads, self.wrist = place, quads, wrist
        self.fingers, self.walks = find_fingers(place, quads, wrist)
        knuckles = np.array([f.joints[0] for f in self.fingers[1:]])
        self.across = unit(knuckles[0] - knuckles[3])
        ahead = unit(knuckles.mean(0) - wrist)
        # The palm of the left hand faces the body, towards +X, when the arm hangs.
        normal = unit(np.cross(ahead, self.across))
        self.palm = normal if normal[0] > 0 else -normal
        self.ahead = unit(np.cross(self.palm, self.across))
        self.ahead *= np.sign(self.ahead @ ahead)
        middle = self.fingers[2].joints[0]
        self.axis = unit(turn(self.palm, 0.13 * np.sign(np.cross(self.palm, self.across) @ self.ahead)) @ self.across)
        self.centre = middle + self.palm * (0.0125 + SHAFT) - self.ahead * 0.008
        # Knuckles stand in an arch: the lowest one decides how deep the shaft can sit.
        while self.off(knuckles).min() < SHAFT + 0.0085:
            self.centre = self.centre + self.palm * 0.0005
        self.bury_knuckles()

    def bury_knuckles(self):
        """Set each knuckle under the skin. The line through a curled finger can leave the back of the hand before it
        gets there, and a finger that turns about such a point swings off its bone."""
        for finger in self.fingers[1:]:
            q = self.place - finger.joints[0]
            near = np.hypot(q @ self.ahead, q @ self.across) < 0.004
            deep = (q[near] @ -self.palm).max()
            finger.joints[0] += self.palm * max(0, KNUCKLE_DEPTH - deep)

    def chain(self, finger, angles):
        """Rotations and joint places of one finger bent by `angles`."""
        joints = finger.joints
        if finger.name == "thumb":
            first = turn(self.ahead, angles[0]) @ turn(self.palm, angles[1]) @ turn(self.across, angles[2])
            direction = unit(joints[2] - joints[1])
            hinge = unit(np.cross(direction, self.palm) + 0.6 * self.across)
            turns = [first, first @ turn(hinge, angles[3]), None]
            turns[2] = turns[1] @ turn(hinge, angles[4])
        else:
            hinge = unit(np.cross(self.palm, unit(joints[1] - joints[0])))
            hinge *= np.sign(np.cross(hinge, joints[1] - joints[0]) @ self.palm)
            first = turn(self.palm, angles[3]) @ turn(hinge, angles[0])
            turns = [first, first @ turn(hinge, angles[1]), None]
            turns[2] = turns[1] @ turn(hinge, angles[2])
        places = [joints[0]]
        for k in range(3):
            places.append(places[-1] + turns[k] @ (joints[k + 1] - joints[k]))
        return turns, np.array(places)

    def off(self, p):
        q = p - self.centre
        return np.linalg.norm(q - np.outer(q @ self.axis, self.axis), axis=1)

    def close(self):
        """Angles that lay every phalanx on the shaft."""
        middle = (self.fingers[1].joints[0] - self.centre) @ self.axis
        self.lanes = {"index": middle + 0.021, "middle": middle, "ring": middle - 0.020, "little": middle - 0.037}
        self.angles = []
        for finger in self.fingers:
            thumb = finger.name == "thumb"
            rest = np.array([0.5, 0.0, 0.0, 0.5, 0.5]) if thumb else np.array([*REST[finger.name], 0.0])

            def cost(angles, finger=finger, thumb=thumb, rest=rest):
                _, p = self.chain(finger, angles)
                samples = np.concatenate([p[:-1] * (1 - s) + p[1:] * s for s in (0.5, 0.8)])
                girth = np.tile(finger.girth, 2) * 0.90
                gap = (self.off(samples) - SHAFT - girth) / 0.002
                if not thumb:
                    # Closed fingers lie side by side, square to the shaft.
                    drift = (p[1:] - self.centre) @ self.axis - self.lanes[finger.name]
                    return np.r_[
                        gap[[1, 2, 4, 5]], np.minimum(gap[[0, 3]], 0) * 1.5, drift / 0.004, (angles - rest) * 0.6
                    ]
                # The thumb lies across the far side of the shaft, over the first joint of the index finger.
                index = self.index_places
                goal = (index[2] + index[3]) / 2
                q = goal - self.centre
                radial = unit(q - self.axis * (q @ self.axis))
                goal = self.centre + self.axis * (q @ self.axis) + radial * (SHAFT + 0.021)
                goal = goal + np.cross(self.axis, radial) * 0.004
                return np.r_[gap[[1, 4]], (p[3] - goal) / 0.004, np.maximum(0, -gap[[2, 5]]), (angles - rest) * 0.5]

            low = [-1.6, -1.2, -1.2, -0.2, -0.2] if thumb else [0, 0, 0, -0.5]
            high = [1.6, 1.2, 1.2, 1.2, 1.2] if thumb else [1.6, 1.9, 1.3, 0.5]
            best = min(
                (least_squares(cost, np.clip(rest + d, low, high), bounds=(low, high)) for d in (0, 0.25, -0.25, 0.5)),
                key=lambda r: r.cost,
            )
            self.angles.append(best.x)
            if finger.name == "index":
                self.index_places = self.chain(finger, best.x)[1]
        return self

    def slender(self):
        """Take the baby fat off the fingers: narrower between the joints, so the knuckles stand out."""
        share = self.weights()
        move = np.zeros_like(self.place)
        for f, finger in enumerate(self.fingers):
            for k in range(3):
                a, d = finger.joints[k], finger.joints[k + 1] - finger.joints[k]
                along = (self.place - a) @ d / (d @ d)
                radial = self.place - a - np.outer(along, d)
                between = np.exp(-(((along - 0.5) / 0.26) ** 2))
                thin = (0.075 + 0.075 * between) * (0.6 if finger.name == "thumb" else 1)
                move -= radial * (thin * share[:, 1 + 3 * f + k])[:, None]
            finger.girth = finger.girth * (0.95 if finger.name == "thumb" else 0.90)
        self.place = self.place + move
        return self

    def solve(self):
        # The index finger first: the thumb rests on it.
        self.fingers.append(self.fingers.pop(0))
        self.walks.append(self.walks.pop(0))
        return self.close()

    def weights(self):
        """Share of the palm and of three bones in each of five fingers, per vertex."""
        n = len(self.place)
        out = np.zeros((n, 16))
        reach = np.full((n, 5), np.inf)
        for f, finger in enumerate(self.fingers):
            for a, b in zip(finger.joints[:-1], finger.joints[1:]):
                d = b - a
                s = np.clip((self.place - a) @ d / (d @ d), 0, 1)
                reach[:, f] = np.minimum(reach[:, f], np.linalg.norm(self.place - a - s[:, None] * d, axis=1))
        # Skin that belongs to a finger is closer over the surface to that tip than the web is.
        free = np.array([sum(f.lengths[:2]) + (0.018 if f.name != "thumb" else 0.022) for f in self.fingers])
        walk = np.array(self.walks).T
        owner = np.argmin(walk / free, 1)
        owner = np.where((walk / free).min(1) < 1, owner, np.argmin(reach, 1))
        for f, finger in enumerate(self.fingers):
            mine = owner == f
            p, j = self.place[mine], finger.joints
            wide = 0.007 if finger.name != "thumb" else 0.010
            share = []
            for k in range(3):
                before = unit(j[k] - j[k - 1]) if k else unit(j[1] - j[0])
                plane = unit(before + unit(j[k + 1] - j[k]))
                soft = wide * (1.9 if k == 0 else 1)
                share.append(np.clip(((p - j[k]) @ plane) / (2 * soft) + 0.5, 0, 1))
            share = [s * s * (3 - 2 * s) for s in share]
            if finger.name == "thumb":
                share[0] = share[0] * np.clip(1.4 - reach[mine, f] / 0.026, 0, 1)
            a, b, c = share[0], share[0] * share[1], share[0] * share[1] * share[2]
            out[np.ix_(np.nonzero(mine)[0], [0, 1 + 3 * f, 2 + 3 * f, 3 + 3 * f])] = np.stack(
                [1 - a, a - b, b - c, c], 1
            )
        e = edges(self.quads)
        link = coo_matrix((np.ones(2 * len(e)), (np.r_[e[:, 0], e[:, 1]], np.r_[e[:, 1], e[:, 0]])), (n, n)).tocsr()
        link = link.multiply(1 / np.maximum(1, link.sum(1))).tocsr()
        for _ in range(10):
            out = 0.5 * out + 0.5 * (link @ out)
        return out / out.sum(1, keepdims=True)

    def grip(self, share):
        """The hand closed on the shaft, still at the end of the hanging arm."""
        result = self.place * share[:, :1]
        for f, (finger, angles) in enumerate(zip(self.fingers, self.angles)):
            turns, places = self.chain(finger, angles)
            for k in range(3):
                moved = (self.place - finger.joints[k]) @ turns[k].T + places[k]
                result += moved * share[:, 1 + 3 * f + k, None]
        # Flesh gives way where it meets the shaft.
        q = result - self.centre
        flat = q - np.outer(q @ self.axis, self.axis)
        away = np.linalg.norm(flat, axis=1)
        inside = away < SHAFT + 0.0002
        result[inside] += flat[inside] * ((SHAFT + 0.0002) / away[inside] - 1)[:, None]
        return result


def shaft_contact(place, faces, centre):
    """Project whole edges, including quad diagonals. A chord between two good vertices can cut the shaft."""
    yz = place[:, 1:] - centre[1:]
    edges = np.stack([faces, np.roll(faces, 1, axis=1)], -1).reshape(-1, 2)
    if faces.shape[1] == 4:
        edges = np.vstack([edges, faces[:, [0, 2]]])
    for _ in range(5):
        points = yz[edges]
        start, ray = points[:, 0], points[:, 1] - points[:, 0]
        share = np.clip(-(start * ray).sum(1) / np.maximum((ray * ray).sum(1), 1e-16), 0, 1)
        radius = np.linalg.norm(start + ray * share[:, None], axis=1)
        scale = np.ones(len(yz))
        # Allow 0.35 mm of motion while the fingers relax.
        np.maximum.at(scale, edges.ravel(), np.repeat((SHAFT + 0.00035) / radius, 2))
        yz *= scale[:, None]
        if scale.max() < 1.00001:
            break
    place[:, 1:] = yz + centre[1:]
