"""Grow the trees of the shore as game meshes, at three levels of detail each.

Vertex, 24 bytes: position, octahedral normal, UV as half floats, then openness, layer, sway and hue as bytes.
Trees stand on Y = 0 at their true size and are scaled to the measured height of each real tree.
"""

import json
import struct
import sys
from pathlib import Path

import numpy as np

OUT = Path(__file__).resolve().parents[2] / "Assets/Forest"
SPRUCE, BEECH, MAPLE, HAZEL, ASH, SPRUCE_BARK, BEECH_BARK, MAPLE_BARK = range(8)
UP = np.array([0.0, 1.0, 0.0])
# At each level: share of the sprays kept, how much larger they are, and segments along each.
BROAD_DETAIL = [(1.0, 1.0, 1), (0.50, 1.35, 1), (0.19, 2.1, 1)]
SPRUCE_DETAIL = [(1.0, 1.0, 2), (0.78, 1.10, 1), (0.62, 1.35, 1)]


def unit(v):
    return v / max(1e-9, np.linalg.norm(v))


class Mesh:
    def __init__(self):
        self.place, self.normal, self.uv, self.tag, self.faces = [], [], [], [], []
        self.count = 0

    def add(self, place, normal, uv, tag, faces):
        self.place.append(np.asarray(place, np.float32))
        self.normal.append(np.asarray(normal, np.float32))
        self.uv.append(np.asarray(uv, np.float32))
        self.tag.append(np.asarray(tag, np.float32))
        self.faces.append(np.asarray(faces, np.uint32) + self.count)
        self.count += len(place)

    def tube(self, spots, radii, sides, layer, sway=0.0, turns=1):
        spots = np.asarray(spots, float)
        n = len(spots)
        ways = np.gradient(spots, axis=0)
        ways /= np.linalg.norm(ways, axis=1, keepdims=True) + 1e-9
        side = np.cross(ways, [0.31, 0.1, 0.94])
        side /= np.linalg.norm(side, axis=1, keepdims=True) + 1e-9
        other = np.cross(ways, side)
        a = np.linspace(0, 2 * np.pi, sides + 1)
        ring = side[:, None] * np.cos(a)[None, :, None] + other[:, None] * np.sin(a)[None, :, None]
        place = spots[:, None] + ring * np.asarray(radii)[:, None, None]
        run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(spots, axis=0), axis=1))])
        uv = np.stack(np.broadcast_arrays(np.linspace(0, turns, sides + 1)[None], run[:, None] / 1.6), -1)
        tag = np.zeros((n, sides + 1, 4))
        tag[..., 0], tag[..., 1] = 0.55, layer
        tag[..., 2] = np.linspace(sway * 0.3, sway, n)[:, None]
        i, j = np.meshgrid(np.arange(n - 1), np.arange(sides), indexing="ij")
        q = (i * (sides + 1) + j).ravel()
        faces = np.stack([q, q + 1, q + sides + 1, q + 1, q + sides + 2, q + sides + 1], 1)
        self.add(place.reshape(-1, 3), ring.reshape(-1, 3), uv.reshape(-1, 2), tag.reshape(-1, 4), faces.reshape(-1, 3))

    def spray(self, root, way, flat, length, width, layer, droop, hue, rows=2):
        """A bent card: root at the bottom middle, `flat` the direction its upper side looks."""
        way = unit(way)
        across = unit(np.cross(way, flat))
        flat = unit(np.cross(across, way))
        place, uv, normal = [], [], []
        for i in range(rows + 1):
            t = i / rows
            bend = -UP * droop * length * t * t
            middle = root + way * length * t + bend
            face = unit(flat + way * droop * t * 1.4)
            for s in (-0.5, 0.5):
                # Edges hang a little lower than the middle.
                place.append(middle + across * s * width - flat * 0.10 * width)
                normal.append(face)
                uv.append([s + 0.5, 1 - t])
        faces = []
        for i in range(rows):
            q = i * 2
            faces += [[q, q + 1, q + 2], [q + 1, q + 3, q + 2]]
        tag = np.tile([1.0, layer, 1.0, hue], (len(place), 1))
        self.add(place, normal, uv, tag, faces)

    def finish(self, name, height, crown):
        place, normal = np.concatenate(self.place), np.concatenate(self.normal)
        uv, tag = np.concatenate(self.uv), np.concatenate(self.tag)
        leaves = tag[:, 1] < SPRUCE_BARK
        if leaves.any():
            # Light fades from the skin of the crown to its heart.
            low, top, wide = crown
            t = np.clip((place[:, 1] - low) / (top - low), 0, 1)
            reach = np.hypot(place[:, 0], place[:, 2])
            bins = np.clip((t * 14).astype(int), 0, 13)
            edge = np.array([np.percentile(reach[leaves & (bins == b)], 92) if (leaves & (bins == b)).any() else wide
                             for b in range(14)])
            deep = np.clip(reach / np.maximum(edge[bins], 0.25), 0, 1.1)
            open_ = np.clip(0.16 + 0.84 * deep**1.8, 0, 1) * (0.62 + 0.38 * t)
            tag[:, 0] = np.where(leaves, np.maximum(open_, 0.35 * (t > 0.93)), tag[:, 0] * np.clip(1.2 - deep * 0 - t, 0.3, 1))
            # Foliage is lit as a soft crown as well as leaf by leaf.
            core = np.stack([place[:, 0], (place[:, 1] - (low + (top - low) * 0.35)) * wide / (top - low) * 1.3, place[:, 2]], 1)
            core /= np.linalg.norm(core, axis=1, keepdims=True) + 1e-6
            normal = np.where(leaves[:, None], normal * 0.60 + core * 0.62, normal)
        normal /= np.linalg.norm(normal, axis=1, keepdims=True) + 1e-9
        n = normal / np.maximum(np.abs(normal).sum(1, keepdims=True), 1e-9)
        flat = np.where(n[:, 2:3] >= 0, n[:, :2], (1 - np.abs(n[:, 1::-1])) * np.where(n[:, :2] >= 0, 1, -1))
        table = np.zeros(len(place), [("p", "<f4", 3), ("n", "<i2", 2), ("t", "<f2", 2), ("g", "u1", 4)])
        table["p"], table["n"], table["t"] = place, np.round(flat * 32767), uv
        table["g"] = np.stack([np.clip(tag[:, 0], 0, 1) * 255, tag[:, 1], np.clip(tag[:, 2], 0, 1) * 255,
                               np.clip(tag[:, 3], 0, 1) * 255], 1).round()
        faces = np.concatenate(self.faces).astype("<u4")
        head = json.dumps(dict(vertices=len(table), indices=faces.size, height=height,
                               radius=float(np.hypot(place[:, 0], place[:, 2]).max()))).encode()
        head += b" " * (-(8 + len(head)) % 16)
        with (OUT / name).open("wb") as sink:
            sink.write(b"ATRE" + struct.pack("<I", len(head)) + head + table.tobytes() + faces.tobytes())
        print(name, len(faces), "triangles", flush=True)


def spruce(seed, level, height=30.0, skirt=0.10, spread=5.0):
    rng = np.random.default_rng(seed)
    mesh = Mesh()
    levels = np.linspace(0, height, 14)
    lean = rng.normal(0, 0.012, 2)
    trunk = np.stack([lean[0] * levels, levels, lean[1] * levels], 1)
    radius = 0.0098 * height * (1 - levels / height) ** 0.85 + 0.012
    radius[0] *= 1.35
    mesh.tube(trunk, radius, [14, 8, 5][level], SPRUCE_BARK, turns=2)
    y = height * skirt
    low = y
    keep, grow, rows = SPRUCE_DETAIL[level]
    while y < height - 0.35:
        t = y / height
        reach = 0.12 + spread * (1 - t) ** 0.88 * min(1, 0.6 + (t - skirt) * 4)
        # Shoots shorten towards the leader.
        young = min(1, 0.42 + (1 - t) * 3.2)
        count = int(rng.integers(5, 8))
        spin = rng.uniform(0, 2 * np.pi)
        for k in range(count):
            a = spin + (k + rng.uniform(-0.25, 0.25)) / count * 2 * np.pi
            length = reach * rng.choice([rng.uniform(0.5, 0.8), rng.uniform(0.85, 1.12)], p=[0.35, 0.65])
            tilt = np.interp(t, [0, 0.3, 0.7, 1], [-0.42, -0.24, 0.10, 0.75]) + rng.normal(0, 0.06)
            out = np.array([np.cos(a), 0, np.sin(a)])
            root = np.array([lean[0] * y, y + rng.uniform(-0.12, 0.12), lean[1] * y])
            steps = 6
            s = np.linspace(0, 1, steps + 1)
            # Limbs sag in the middle and turn up at the tip.
            spots = root + out * (s * length)[:, None] + UP * (np.tan(tilt) * s * length * (1 - 0.55 * s) + 0.10 * length * s**3)[:, None]
            if level < 2 and rng.random() < (1 if level == 0 else 0.5):
                mesh.tube(spots, 0.035 * (length / 4) * (1.1 - s) + 0.006, 5 if level == 0 else 3, SPRUCE_BARK, 0.4)
            hue = rng.random()
            sprays = max(2, int(length / 0.125 * keep))
            for i in range(sprays):
                f = 0.16 + 0.84 * (i + rng.random()) / sprays
                spot = np.array([np.interp(f, s, spots[:, c]) for c in range(3)])
                way = unit(spots[min(steps, int(f * steps) + 1)] - spots[min(steps - 1, int(f * steps))])
                side = np.cross(way, UP) * (1 if i % 2 else -1)
                size = (0.42 + 0.55 * (1 - f) * min(1, length / 2.2)) * rng.uniform(0.8, 1.2) * grow * young
                hang = rng.random() < 0.42 and t < 0.8
                if hang:
                    # Norway spruce lets its side shoots hang like curtains.
                    mesh.spray(spot, -UP * 0.9 + side * 0.25 + way * 0.35, way + side * 0.4, size * 1.05, size * 0.72,
                               SPRUCE, 0.05, hue, rows)
                else:
                    mesh.spray(spot, way * 0.85 + side * rng.uniform(0.5, 1.0) - UP * 0.12, UP + side * 0.25, size,
                               size * 0.86, SPRUCE, 0.22, hue, rows)
            mesh.spray(spots[-2], unit(spots[-1] - spots[-2]), UP, 0.62 * grow * young, 0.52 * grow * young, SPRUCE, 0.05, hue, rows)
        y += (0.36 + 0.34 * (1 - t)) * rng.uniform(0.8, 1.2) * [1, 1.1, 1.35][level]
    for k in range(4):
        mesh.spray(np.array([lean[0] * height, height - 0.7, lean[1] * height]), UP + 0.12 * np.array([np.cos(k * 1.6), 0, np.sin(k * 1.6)]),
                   np.array([np.cos(k * 1.6), 0.2, np.sin(k * 1.6)]), 0.95, 0.42, SPRUCE, 0, 0.5)
    return mesh, height, (low, height, spread + 0.5)


def broadleaf(seed, level, height, layer, bark, bole, spread, stems=1, spray=0.62, dense=1.0,
              step=0.45, lean=0.0):
    """Limbs grow towards points scattered through the crown, then leaf out along their ends."""
    rng = np.random.default_rng(seed)
    mesh = Mesh()
    low = height * bole
    keep, grow, rows = BROAD_DETAIL[level]
    count = int((1350 if stems == 1 else 520) * dense)
    # Points of attraction, more towards the skin of the crown.
    points = []
    while len(points) < count:
        p = rng.uniform(-1, 1, 3)
        r = np.linalg.norm(p)
        if r > 1 or r < rng.uniform(0, 0.8):
            continue
        t = p[1] * 0.5 + 0.5
        wide = spread * np.sin(np.pi * (0.10 + 0.86 * t) ** 0.72) ** 0.50
        # Great limbs carry domes of their own, with gaps between them.
        turn = np.arctan2(p[2], p[0])
        lump = 1 + 0.20 * np.sin(turn * 3 + seed + p[1] * 2) + 0.15 * np.sin(p[1] * 6 + turn * 2 + seed * 2)
        if stems == 1 and np.sin(turn * 2 + p[1] * 5 + seed) + np.sin(p[1] * 8 - turn * 3 + seed) > 1.25:
            continue
        points.append([p[0] * wide * lump + lean * t ** 0.7, low + t * (height - low), p[2] * wide * lump])
    points = np.array(points)
    nodes, parent = [], []
    for k in range(stems):
        a = 2 * np.pi * k / stems + rng.uniform(-0.4, 0.4)
        foot = np.array([np.cos(a), 0, np.sin(a)]) * (0.16 if stems > 1 else 0)
        way = unit(UP + np.array([np.cos(a), 0, np.sin(a)]) * (0.35 if stems > 1 else 0) + [lean / height, 0, 0]
                   + rng.normal(0, 0.04, 3))
        nodes.append(foot)
        parent.append(-1)
        climb = low * 1.06 if stems == 1 else height * 0.32
        for _ in range(max(2, int(climb / step))):
            way = unit(way + rng.normal(0, 0.035, 3))
            nodes.append(nodes[-1] + way * step)
            parent.append(len(nodes) - 2)
    alive = np.ones(count, bool)
    for _ in range(110):
        if not alive.any():
            break
        tree = np.array(nodes)
        gap = np.linalg.norm(points[alive][:, None] - tree[None], axis=2)
        near = gap.argmin(1)
        close = gap[np.arange(len(near)), near]
        index = np.nonzero(alive)[0]
        grown = False
        for node in np.unique(near[close < step * 20]):
            pull = points[index[(near == node) & (close < step * 20)]] - tree[node]
            way = (pull / np.linalg.norm(pull, axis=1, keepdims=True)).mean(0)
            back = tree[node] - tree[parent[node]] if parent[node] >= 0 else UP
            way = unit(unit(way) + unit(back) * 0.55 + UP * 0.10 + rng.normal(0, 0.10, 3))
            nodes.append(tree[node] + way * step)
            parent.append(int(node))
            grown = True
        gap = np.linalg.norm(points[alive][:, None] - np.array(nodes)[None], axis=2).min(1)
        alive[index[gap < step * 1.38]] = False
        if not grown:
            break
    nodes, parent = np.array(nodes), np.array(parent)
    # Da Vinci's rule: a limb is as thick as all it carries.
    flow = np.zeros(len(nodes))
    children = np.zeros(len(nodes), int)
    for i in range(len(nodes) - 1, -1, -1):
        flow[i] = max(flow[i], 0.0075**2.3)
        if parent[i] >= 0:
            flow[parent[i]] += flow[i]
            children[parent[i]] += 1
    # Forest trees are about a fiftieth as thick as they are tall.
    girth = np.log(height * (0.0105 if stems == 1 else 0.0065) / 0.0075) / np.log(flow[0] / flow.min())
    radius = 0.0075 * (flow / flow.min()) ** girth
    # Each chain runs from a fork along its thickest child.
    heavy = {}
    for i, p in enumerate(parent):
        if p >= 0 and (p not in heavy or radius[i] > radius[heavy[p]]):
            heavy[p] = i
    for i, p in enumerate(parent):
        if p >= 0 and heavy[p] == i and parent[p] >= 0:
            continue
        chain = [p] if p >= 0 else []
        k = i
        while True:
            chain.append(k)
            if k not in heavy:
                break
            k = heavy[k]
        thick = radius[chain[1]] if len(chain) > 1 else radius[chain[0]]
        if len(chain) < 2 or thick < [0.010, 0.032, 0.09][level]:
            continue
        r = radius[chain].copy()
        r[0] = min(r[0], r[1] * 1.25)
        if p < 0:
            r[0] *= 1.45
        sides = int(np.clip(thick * 60, 4, 16) * [1, 0.7, 0.5][level])
        mesh.tube(nodes[chain], r, max(3, sides), bark, 0.15 if thick > 0.1 else 0.5, turns=max(1, round(thick * 5)))
    thin = np.nonzero((radius < 0.026) & (nodes[:, 1] > low * 0.6))[0]
    middle = np.array([0, low + (height - low) * 0.42, 0])
    for i in thin:
        per = 6.0 * keep * (1.4 if children[i] == 0 else 0.75)
        for _ in range(int(per) + (rng.random() < per % 1)):
            way = unit(nodes[i] - nodes[parent[i]])
            out = unit(nodes[i] - middle)
            aim = unit(way * 0.6 + out * 0.5 + rng.normal(0, 0.55, 3) + UP * 0.05)
            face = unit(UP * 0.65 + out * 0.75 + rng.normal(0, 0.30, 3))
            size = 0.78 * spray * rng.uniform(0.75, 1.25) * grow
            mesh.spray(nodes[i] + rng.normal(0, 0.10, 3), aim, face, size, size, layer, 0.20, rng.random(), rows)
    return mesh, height, (low, height, spread)


# In the order of `Forest.kinds` in Game/World/Forest.swift.
KINDS = {
    "SpruceA": lambda l: spruce(11, l, 31, 0.14),
    "SpruceB": lambda l: spruce(12, l, 26, 0.05),
    "SpruceC": lambda l: spruce(13, l, 34, 0.32, 4.4),
    "SpruceYoung": lambda l: spruce(14, l, 8, 0.03, 1.9),
    "BeechA": lambda l: broadleaf(21, l, 24, BEECH, BEECH_BARK, 0.16, 5.4),
    "BeechB": lambda l: broadleaf(22, l, 27, BEECH, BEECH_BARK, 0.30, 4.6),
    "BeechC": lambda l: broadleaf(23, l, 19, BEECH, BEECH_BARK, 0.08, 4.9),
    "BeechYoung": lambda l: broadleaf(24, l, 7, BEECH, BEECH_BARK, 0.10, 1.9, spray=0.52, dense=0.40, step=0.30),
    "MapleA": lambda l: broadleaf(31, l, 22, MAPLE, MAPLE_BARK, 0.15, 5.2, spray=0.78),
    "MapleB": lambda l: broadleaf(32, l, 17, MAPLE, MAPLE_BARK, 0.10, 4.4, spray=0.74, dense=0.8),
    "AshA": lambda l: broadleaf(51, l, 25, ASH, MAPLE_BARK, 0.24, 4.8, spray=0.86, dense=0.9),
    "AshB": lambda l: broadleaf(52, l, 18, ASH, MAPLE_BARK, 0.14, 4.2, spray=0.82, dense=0.8),
    "HazelA": lambda l: broadleaf(41, l, 5.2, HAZEL, BEECH_BARK, 0.05, 2.3, stems=7, spray=0.50, step=0.30),
    "HazelB": lambda l: broadleaf(42, l, 3.6, HAZEL, BEECH_BARK, 0.03, 1.9, stems=6, spray=0.44, dense=0.7, step=0.26),
    "Overhang": lambda l: broadleaf(43, l, 4.6, BEECH, BEECH_BARK, 0.05, 2.1, stems=5, spray=0.50, step=0.28, lean=4.2),
    "Thicket": lambda l: broadleaf(44, l, 1.7, HAZEL, BEECH_BARK, 0.02, 1.4, stems=8, spray=0.34, dense=0.7, step=0.20),
}

if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for name in sys.argv[1:] or KINDS:
        for level in range(3):
            mesh, height, crown = KINDS[name](level)
            mesh.finish(f"{name}{level}.tree", height, crown)
