"""Broadleaved trees and shrubs: a crown of layered sprays on limbs grown towards the light."""

import numpy as np

from scipy.spatial import cKDTree

from foliage import ALDER, APPLE, ASH, BEECH, MAPLE, TWIG, UP, WILLOW, YEW, Mesh, unit

# Number of side shoots kept. Leave the longest shoot on each fork at every level.
DETAIL = [(0.54, 1.12), (0.54, 1.12), (0.64, 1.22), (0.34, 1.58)]
# How far a spray leans from the outside of the crown. Coarse ones stand for many leaves and show their mean.
TURN = [0.64, 0.64, 0.48, 0.36]


def clumps(rng, low, height, spread, size, lean, skirt):
    """Crowns grow in uneven storeys. Several flat sprays share each limb, with air between limbs."""
    crown = height - low
    n = round(crown / size * 2.45)
    spin = rng.uniform(0, np.pi * 2)
    bend = rng.normal(0, spread * 0.19, 2)
    for i in range(n):
        t = (i + rng.random()) / n
        a = spin + i * 2.4 + rng.normal(0, 0.32)
        way = np.array([np.cos(a), 0, np.sin(a)])
        side = np.cross(way, UP)
        centre = np.array([lean * t**0.78 + bend[0] * t, low + t * crown, bend[1] * t])
        wide = min(1, skirt + (1 - skirt) * t * 4) * (1 - t**2.3)**0.70
        reach = spread * wide * rng.uniform(0.59, 1.17)
        if np.cos(a - spin) > 0.55:
            reach *= 0.69
        pitch = rng.uniform(-0.24, 0.16) + 0.33 * t
        hue = rng.random()
        # The forks spread sideways to catch the sun. A few reach up above their neighbours.
        for j in range(int(rng.integers(5, 9))):
            out = rng.uniform(0.37, 0.97) if j else 1.
            # Break up the upper edge. Only the leader reaches full height.
            r = size * rng.uniform(0.53, 1.04) * min(1., 0.46 + wide)
            point = centre + reach * (out * (way + UP * pitch) + side * rng.normal(0, 0.26))
            tip = height - r * (0.45 + abs(np.sin(a * 1.7)) * 1.34)
            point[1] = min(tip, max(low + r * 0.55, point[1] + rng.normal(0, r * 0.64)))
            yield point, r, way, hue


def gaps(tufts, lean, low, height, layer):
    """Thin neighbours together in the inner two thirds. Keep the outer fringe."""
    centres = np.array([spot for spot, *_ in tufts])
    y = (centres[:, 1] - low) / (height - low)
    x, z = centres[:, 0] - lean * np.maximum(0, y)**.78, centres[:, 2]
    # Follow the curve of the crown rather than stripping all the tufts off the leader.
    distance = np.hypot(x, z) / np.maximum(.35, 1 - y**2)
    inner = distance < np.quantile(distance, .67)
    angle = np.arctan2(z, x)
    opening = np.sin(2 * angle + 9 * y) + .6 * np.cos(3 * angle - 14 * y)
    # The beech and alder fans already have daylight between the outer forks.
    kept = .72 if layer in (BEECH, ALDER) else .64
    return inner & (opening > np.quantile(opening[inner], kept))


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
        near = cKDTree(tree).query(left)[1]
        for node in np.unique(near):
            pull = left[near == node] - tree[node]
            way = (pull / np.linalg.norm(pull, axis=1, keepdims=True)).mean(0)
            back = tree[node] - tree[parent[node]] if parent[node] >= 0 else UP
            way = unit(unit(way) + unit(back) * 0.55 + UP * 0.10 + rng.normal(0, 0.12, 3))
            nodes.append(tree[node] + way * step)
            parent.append(int(node))
        gap = cKDTree(nodes).query(left)[0]
        left = left[gap > step * 1.3]
    return np.array(nodes), np.array(parent)


def wood(mesh, nodes, parent, level, height, stems, bark, stout, flare):
    # Da Vinci's rule: a limb is as thick as all it carries.
    flow, thin = np.zeros(len(nodes)), 0.0075
    for i in range(len(nodes) - 1, -1, -1):
        flow[i] = max(flow[i], thin**2.3)
        if parent[i] >= 0:
            flow[parent[i]] += flow[i]
    # Forest trees are about a fiftieth as thick as they are tall. Those that stand alone are stouter.
    girth = np.log(height * (0.0105 if stems == 1 else 0.0065) * stout / thin) / np.log(flow.max() / flow.min())
    radius = thin * (flow / flow.min()) ** girth
    # Each chain runs from a fork along its thickest child.
    anchors = np.zeros(len(nodes), bool)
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
        if len(chain) < 2 or thick < [0.007, 0.011, 0.029, 0.064][level]:
            continue
        anchors[chain] = True
        r = radius[chain].copy()
        r[0] = min(r[0], r[1] * 1.25) * (1.45 if p < 0 else 1)
        sides = max(3, int(np.clip(thick * 60, 4, 16) * [1.5, 1, 0.7, 0.5][level]))
        if p < 0:
            mesh.roots(np.random.default_rng(bark * 1000 + i), nodes[chain[0]], r[0] * flare, bark, level)
        mesh.tube(nodes[chain], r, sides, bark, 0.15 if thick > 0.1 else 0.5, turns=max(1, round(thick * 5)))
    return nodes[anchors] if anchors.any() else nodes


def shoot(mesh, rng, limb, place, aim, face, length, layer, bark, hue, near):
    """A thin branchlet that leaves the nearest limb and carries single twigs left and right. When it is not `near`
    the branchlet itself is too thin to see, and every other twig is left out for a larger neighbour."""
    root = place - aim * length * 0.5
    s = np.linspace(0, 1, 3)[:, None]
    stem = root + aim * length * s - UP * 0.16 * length * s * s + rng.normal(0, 0.012, (3, 3)) * (s > 0)
    # The shoots bend at their joints. A straight tube from every twig to the fork
    # made a fan of long, bare spokes when looking up through the lower crown.
    gap = np.linalg.norm(root - limb)
    # Turn into the new shoot gradually. Leave a wider collar where the shoot forks.
    t = np.arange(3 if gap > 0.45 else 2, dtype=float)[:, None]
    t /= len(t)
    joint = root - aim * min(gap * 0.45, 0.24) + face * min(gap * 0.17, 0.10)
    curve = limb * (1 - t)**2 + joint * 2 * (1 - t) * t + root * t**2
    stem = np.concatenate([curve, stem])
    radii = np.linspace(0.0047, 0.0017, len(stem))
    radii[0] *= 1.55
    if near:
        mesh.tube(stem, radii, 3, bark, 0.8)
    stem = stem[-3:]
    across = unit(np.cross(aim, face))
    gap = TWIG[layer][0] * 0.36
    count = max(2, round(length / gap))
    for i in range(count):
        t = (i + rng.uniform(0.2, 0.8)) / count
        spot = np.array([np.interp(t, s[:, 0], stem[:, c]) for c in range(3)])
        side = 1 if i % 2 else -1
        way = aim * rng.uniform(0.35, 0.9) + across * side + face * rng.normal(0.05, 0.30) - UP * 0.12
        flat, scale, droop = face + rng.normal(0, 0.32, 3), rng.uniform(0.85, 1.25), rng.uniform(0.10, 0.45)
        fold, tone = rng.uniform(0.1, 0.5), np.clip(hue + rng.normal(0, 0.16), 0, 1)
        if near:
            mesh.twig(spot, way, flat, scale, layer, droop, fold, tone)
        elif i % 2 == 0:
            mesh.flat_twig(spot, way, flat, scale * 1.38, layer, droop, tone, 1 + i // 2 % 2)
    if not near:
        mesh.flat_twig(stem[-2], stem[-1] - stem[-2], face + rng.normal(0, 0.2, 3), 1.3, layer, 0.3, hue, 1)
        return
    mesh.twig(stem[-2], stem[-1] - stem[-2], face + rng.normal(0, 0.2, 3), 1.0, layer, 0.3, 0.3, hue)


def broadleaf(seed, level, height, layer, bark, bole, spread, stems=1, spray=0.50, size=1.25, step=0.45, lean=0.0,
              skirt=0.45, dense=1.0, stout=1.0, garden=False):
    shape = np.random.default_rng(seed)
    mesh = Mesh(level == 0)
    # A tree on a lawn has no bed of dead leaves. With light from all sides its crown stays closed.
    mesh.soil = garden
    low = height * bole
    keep, grow = DETAIL[level]
    # Dense beech forks share a 1024-meshlet budget across 32 neighbouring tufts.
    if layer == BEECH and level < 2 and spray >= .45:
        keep, grow = keep * .92, grow * 1.04
    if layer in (MAPLE, ASH):
        spread *= 1.20
        skirt = max(skirt, 0.62)
    tufts = list(clumps(shape, low, height, spread, size, lean, skirt))
    points = np.concatenate([spot + shape.normal(0, 0.35 * r, (5, 3)) for spot, r, _, _ in tufts])
    nodes, parent = limbs(shape, points, low, height, stems, step, lean)
    # Turf grows over the roots of a garden tree.
    anchors = wood(mesh, nodes, parent, level, height, stems, bark, stout, 0.55 if garden else 1.0)
    tree = cKDTree(anchors)
    bare = np.zeros(len(tufts), bool) if garden else gaps(tufts, lean, low, height, layer)
    for group, (spot, r, out, hue) in enumerate(tufts, 1):
        if bare[group - 1]:
            continue
        mesh.group += 1
        # Give every level the same anchors and angles, including the end of each bough.
        dress = np.random.default_rng(seed * 10000 + group)
        fine = np.random.default_rng(seed * 10000 + group + 5000)
        share = keep * (0.65 if level < 2 and spray < 0.45 else 1.0)
        if layer == APPLE and level >= 2:
            share *= 1.35
        count = max(2, round(dense * (14.0 if layer in (WILLOW, ASH) else 10.0) * (r / spray)**2 * share))
        side = np.cross(out, UP)
        slope = dress.uniform(-0.35, 0.42)
        for i in range(count):
            skin = unit(dress.normal(size=3) + out * 0.85 + UP * 0.25)
            reach = 1.16 if i == 0 else dress.uniform(0.30, 1.1)
            # A fork carries a fan, not a sphere. Scatter the shoots along and across
            # the branch, with the terminal shoot reaching beyond the rest.
            along = 1.42 if i == 0 else dress.uniform(-0.78, 1.17)
            width = dress.normal(0, 0.44) * (1. - 0.43 * max(0, along))
            lift = slope * along + dress.normal(0, 0.26 if layer == ASH else 0.19)
            place = spot + r * ((out * along + side * width) * reach + UP * lift)
            aim = unit(skin * [1, 0.45, 1] + dress.normal(0, 0.36, 3) - UP * (1.6 if layer == WILLOW else 0.13))
            face = unit(UP * 0.43 + skin * 0.59 + dress.normal(0, 1, 3) * TURN[level])
            long = spray * dress.uniform(0.72, 1.26) * grow
            shade = np.clip(hue * 0.67 + reach * 0.3 + dress.normal(0, 0.12), 0, 1)
            root = place - aim * long * 0.5
            if level < 2:
                limb = anchors[tree.query(root)[1]]
                shoot(mesh, fine, limb, place, aim, face, long, layer, bark, shade, level == 0)
            else:
                # Attach to wood surviving this level. A twig must still project outwards when
                # the nearest retained fork lies beyond it. Limit the stretch of the leaves.
                anchor = anchors[tree.query(root)[1]]
                pull = anchor - root
                root += pull * min(1, 0.92 * long / max(np.linalg.norm(pull), 0.01))
                spoke = place + aim * long * 0.5 - root
                if layer == APPLE:
                    # It has no spray of many twigs. Single ones, drawn larger, keep the fruit and the leaf area.
                    mesh.flat_twig(root, spoke, face, 1.15 * long / TWIG[APPLE][0], APPLE, 0.14, shade, 1 + i % 2)
                    continue
                length = np.clip(np.linalg.norm(spoke), 0.70 * long, 1.42 * long)
                mesh.spray(root, spoke, face, length, long, layer,
                           0.31 if layer == WILLOW else 0.07 if layer == YEW else 0.14, shade)
    return mesh, height, size
