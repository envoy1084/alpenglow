"""Broadleaved trees and shrubs: a crown of separate clumps, limbs that grow to reach them, leaves on their skins."""

import numpy as np

from foliage import TWIG, UP, Mesh, unit

# At each level: share of the sprays kept and how much larger they are. The first is grown twig by twig.
DETAIL = [(0.36, 1.25), (1.0, 1.0), (0.50, 1.38), (0.19, 2.10)]


def clumps(rng, low, height, spread, size, lean, skirt):
    """Centres and radii of the clumps. `skirt` is how wide the crown still is at its foot."""
    turns = rng.uniform(0, 2 * np.pi, 3)
    found = []
    for _ in range(9000):
        t, a = rng.uniform(0.0, 1.0), rng.uniform(0, 2 * np.pi)
        wide = skirt + (1 - skirt) * np.clip(t / 0.38, 0, 1) ** 0.8 if t < 0.38 else (1 - ((t - 0.38) / 0.66) ** 2) ** 0.62
        # A few great limbs carry domes of their own.
        dome = 1 + 0.24 * np.sin(2 * a + turns[0]) * (0.4 + t) + 0.20 * np.sin(3 * a + turns[1] + 6 * t) \
            + 0.16 * np.sin(5 * a + turns[2] - 9 * t) + rng.normal(0, 0.09)
        out = rng.uniform(0.25, 1.0) ** 0.5
        r = size * rng.choice([0.55, 0.8, 1.05, 1.4], p=[0.3, 0.3, 0.25, 0.15]) * rng.uniform(0.9, 1.1) * (0.75 + 0.25 * out)
        reach = max(0, spread * wide * dome * out - r * 0.6)
        spot = np.array([np.cos(a) * reach + lean * t**0.7, low + t * (height - low - r * 0.7) + r * 0.2, np.sin(a) * reach])
        if all(np.linalg.norm((spot - q) * [1, 1.0, 1]) > (r + s) * 0.78 for q, s in found):
            found.append((spot, r))
    return found


def limbs(rng, points, low, height, stems, step, lean):
    """Grow from the foot towards points of attraction until each is reached."""
    nodes, parent = [], []
    for k in range(stems):
        a = 2 * np.pi * k / stems + rng.uniform(-0.4, 0.4)
        out = np.array([np.cos(a), 0, np.sin(a)])
        way = unit(UP + out * (0.45 if stems > 1 else 0) + [lean / height, 0, 0] + rng.normal(0, 0.05, 3))
        nodes.append(out * (0.16 if stems > 1 else 0))
        parent.append(-1)
        climb = max(low, height * 0.12) if stems == 1 else height * 0.22
        for _ in range(max(2, int(climb / step))):
            way = unit(way + rng.normal(0, 0.045, 3))
            nodes.append(nodes[-1] + way * step)
            parent.append(len(nodes) - 2)
    left = points
    for _ in range(110):
        if not len(left):
            break
        tree = np.array(nodes)
        gap = np.linalg.norm(left[:, None] - tree[None], axis=2)
        near = gap.argmin(1)
        for node in np.unique(near):
            pull = left[near == node] - tree[node]
            way = (pull / np.linalg.norm(pull, axis=1, keepdims=True)).mean(0)
            back = tree[node] - tree[parent[node]] if parent[node] >= 0 else UP
            way = unit(unit(way) + unit(back) * 0.55 + UP * 0.10 + rng.normal(0, 0.12, 3))
            nodes.append(tree[node] + way * step)
            parent.append(int(node))
        gap = np.linalg.norm(left[:, None] - np.array(nodes)[None], axis=2).min(1)
        left = left[gap > step * 1.3]
    return np.array(nodes), np.array(parent)


def wood(mesh, nodes, parent, level, height, stems, bark):
    # Da Vinci's rule: a limb is as thick as all it carries.
    flow, thin = np.zeros(len(nodes)), 0.0075
    for i in range(len(nodes) - 1, -1, -1):
        flow[i] = max(flow[i], thin**2.3)
        if parent[i] >= 0:
            flow[parent[i]] += flow[i]
    # Forest trees are about a fiftieth as thick as they are tall.
    girth = np.log(height * (0.0105 if stems == 1 else 0.0065) / thin) / np.log(flow[0] / flow.min())
    radius = thin * (flow / flow.min()) ** girth
    # Each chain runs from a fork along its thickest child.
    heavy = {}
    for i, p in enumerate(parent):
        if p >= 0 and (p not in heavy or radius[i] > radius[heavy[p]]):
            heavy[p] = i
    for i, p in enumerate(parent):
        if p >= 0 and heavy[p] == i and parent[p] >= 0:
            continue
        chain = [p, i] if p >= 0 else [i]
        while chain[-1] in heavy:
            chain.append(heavy[chain[-1]])
        thick = radius[chain[min(1, len(chain) - 1)]]
        if len(chain) < 2 or thick < [0.0078, 0.010, 0.036, 0.09][level]:
            continue
        r = radius[chain].copy()
        r[0] = min(r[0], r[1] * 1.25) * (1.45 if p < 0 else 1)
        sides = max(3, int(np.clip(thick * 60, 4, 16) * [1.5, 1, 0.7, 0.5][level]))
        mesh.tube(nodes[chain], r, sides, bark, 0.15 if thick > 0.1 else 0.5, turns=max(1, round(thick * 5)))


def shoot(mesh, rng, nodes, place, aim, face, length, layer, bark, hue):
    """A thin branchlet that leaves the nearest limb and carries single twigs left and right."""
    root = place - aim * length * 0.5
    limb = nodes[np.linalg.norm(nodes - root, axis=1).argmin()]
    s = np.linspace(0, 1, 3)[:, None]
    stem = root + aim * length * s - UP * 0.16 * length * s * s + rng.normal(0, 0.012, (3, 3)) * (s > 0)
    if np.linalg.norm(root - limb) < 1.2:
        stem = np.concatenate([[limb], stem])
    mesh.tube(stem, np.linspace(0.0050, 0.0022, len(stem)), 3, bark, 0.8)
    stem = stem[-3:]
    across = unit(np.cross(aim, face))
    gap = TWIG[layer][0] * 0.36
    count = max(2, round(length / gap))
    for i in range(count):
        t = (i + rng.uniform(0.2, 0.8)) / count
        spot = np.array([np.interp(t, s[:, 0], stem[:, c]) for c in range(3)])
        side = 1 if i % 2 else -1
        way = aim * rng.uniform(0.35, 0.9) + across * side + face * rng.normal(0.05, 0.30) - UP * 0.12
        mesh.twig(spot, way, face + rng.normal(0, 0.32, 3), rng.uniform(0.85, 1.25), layer, rng.uniform(0.10, 0.45),
                  rng.uniform(0.1, 0.5), np.clip(hue + rng.normal(0, 0.16), 0, 1))
    mesh.twig(stem[-2], stem[-1] - stem[-2], face + rng.normal(0, 0.2, 3), 1.0, layer, 0.3, 0.3, hue)


def broadleaf(seed, level, height, layer, bark, bole, spread, stems=1, spray=0.50, size=1.25, step=0.45, lean=0.0,
              skirt=0.45, dense=1.0):
    shape, dress = np.random.default_rng(seed), np.random.default_rng(seed + 1000)
    mesh = Mesh()
    low = height * bole
    keep, grow = DETAIL[level]
    tufts = clumps(shape, low, height, spread, size, lean, skirt)
    points = np.concatenate([spot + shape.normal(0, 0.42 * r, (9, 3)) for spot, r in tufts])
    nodes, parent = limbs(shape, points, low, height, stems, step, lean)
    wood(mesh, nodes, parent, level, height, stems, bark)
    middle = np.array([lean * 0.4, low + (height - low) * 0.35, 0])
    for spot, r in tufts:
        hue = shape.random()
        out = unit((spot - middle) * [1, 0.7, 1])
        # A single twig is nearly as large as a whole spray of a shrub.
        share = keep * (0.6 if level == 0 and spray < 0.45 else 1.0)
        count = dense * 30 * (r / spray) ** 2 * 0.62 * share
        for _ in range(int(count) + (dress.random() < count % 1)):
            # Leaves spread over the outer and upper skin of a clump, in loose layers.
            skin = unit(dress.normal(size=3) + out * 0.65 + UP * 0.30)
            place = spot + skin * r * [1, 0.95, 1] * dress.uniform(0.45, 1.15)
            aim = unit(skin * [1, 0.4, 1] + dress.normal(0, 0.45, 3) - UP * 0.10)
            face = unit(UP * 0.50 + skin * 0.75 + dress.normal(0, 0.42, 3))
            long = spray * dress.uniform(0.75, 1.25) * grow
            if level == 0:
                shoot(mesh, dress, nodes, place, aim, face, long, layer, bark, hue)
                continue
            mesh.spray(place - aim * long * 0.5, aim, face, long, long, layer, 0.18, np.clip(hue + dress.normal(0, 0.10), 0, 1))
    return mesh, height, size
