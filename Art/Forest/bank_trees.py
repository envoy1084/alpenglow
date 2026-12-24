"""Young trees growing out over open water. X points down the bank and Y is height in metres."""

import numpy as np
from scipy.interpolate import PchipInterpolator

from foliage import ALDER, ALDER_BARK, ASH, ASH_BARK, BEECH, BEECH_BARK, HAZEL, HAZEL_BARK, TWIG, UP, Mesh, unit

# Each spine follows a different route to the light. The beech has a long lateral almost level with the surface.
FORMS = {
    "BankAlder": (ALDER, ALDER_BARK, 6.4, [
        [(0, 0, 0), (.27, 1, .1), (.39, 2.2, .35), (1.08, 3.1, .37), (1.46, 4.7, .1), (2.2, 6.2, -.2)],
        [(.27, 1, .1), (.96, 1.6, -.42), (1.87, 2.1, -.82), (2.9, 2.4, -1.5), (3.8, 2.2, -1.72)],
        [(.39, 2.2, .35), (.99, 2.7, 1.13), (1.54, 3.7, 1.4), (2.53, 4.4, 1.83)],
    ]),
    "BankBeech": (BEECH, BEECH_BARK, 5.4, [
        [(0, 0, 0), (.48, 1.2, -.05), (1.39, 2.14, .12), (2.4, 2.83, .27), (2.8, 3.64, .55), (4.1, 5.1, .36)],
        [(.48, 1.2, -.05), (.8, 1.49, -.24), (1.7, 1.67, -.45), (2.7, 1.32, -.8), (3.62, .9, -1.06), (4.6, .57, -.97)],
        [(1.39, 2.14, .12), (1.74, 3.16, -.84), (1.83, 4.1, -1.34), (2.6, 4.9, -1.77)],
    ]),
    "BankAsh": (ASH, ASH_BARK, 7.2, [
        [(0, 0, 0), (.03, 1.7, -.16), (.57, 3.2, -.18), (.55, 4.32, .3), (1.17, 5.48, .76), (1.23, 6.97, 1.1)],
        [(.03, 1.7, -.16), (.54, 2.36, -.48), (1.67, 2.68, -.74), (3.24, 2.63, -1.5), (4.18, 3.34, -1.7)],
        [(.57, 3.2, -.18), (1.45, 4, -.3), (2.47, 5, -.18), (3.75, 5.71, -.78)],
    ]),
    "BankHazel": (HAZEL, HAZEL_BARK, 3.1, [
        [(0, 0, 0), (.16, .83, .18), (.32, 1.7, .28), (.84, 2.8, .74)],
        [(.04, 0, -.09), (.51, .87, -.16), (1.56, 1.39, -.34), (2.1, 1.66, -.6)],
        [(-.06, 0, .09), (-.3, 1.16, .54), (-.15, 1.75, .72), (.14, 2.36, 1.14)],
        [(0, 0, -.12), (-.08, .78, -.54), (.23, 1.34, -1.06), (.55, 2.42, -1.23)],
        [(.07, 0, .04), (.7, .62, .37), (1.29, .92, 1.02), (1.98, .84, 1.7)],
    ]),
}


def growth(leaders, layer, height, variant):
    """The same species reaching light on a crowded bank, in a gap or after a stem broke."""
    if variant == 0:
        return leaders
    paths = [np.array(path, float) for path in leaders]
    if variant == 1:
        # A tall competitor has shed the lower fork. The branches face the other way.
        del paths[1]
        for path in paths:
            path[:, 0] *= .73
            path[:, 2] *= -1.22
    elif variant == 2:
        # The leader bends sideways into a gap. Apply the same displacement at each
        # socket on both paths, so the bases of the laterals still join the leader.
        for path in paths:
            x, y, z = path.T
            z += .31 * y - .13 * x
            x += .35 * y * (1. - y / height)
            y += .17 * x
    else:
        # The main stem broke above the second fork. The lateral now leads.
        if layer == HAZEL:
            paths = paths[1:4]
        else:
            paths[0] = paths[0][:4]
        paths[2][-1] += [.07 * height, .18 * height, -.09 * height]
        for path in paths:
            path[:, 2] = .18 * path[:, 0] - path[:, 2]
    return paths


def roots(mesh, rng, radius, bark, level):
    for angle in np.arange(7) * .898:
        way = np.array([np.cos(angle), 0, np.sin(angle)])
        side = np.cross(way, UP)
        reach = radius * rng.uniform(5, 10)
        toe = reach * way
        foot = toe - UP * (.27 + .72 * max(0, toe[0]))
        knee = toe * .47 + side * radius + UP * (.065 - .3 * toe[0])
        spots = [UP * radius * 3.4, (way + UP * 1.64) * radius, knee, foot, foot - UP * .29]
        along = np.linspace(0, 4, [16, 12, 8, 6][level])
        root = PchipInterpolator(np.arange(5), spots)(along)
        widths = np.interp(along, np.arange(5), [.73, .60, .39, .17, .03])
        mesh.tube(root, radius * widths, [10, 8, 6, 4][level], bark)


def dress(mesh, rng, stem, layer, hue, level):
    # Keep the same stem, tips, order and orientation through each change of detail.
    mesh.group += 1
    side = unit(np.cross(stem[-1] - stem[0], UP))
    # Independent leaves on the exposed stretch before the spray starts. A separate
    # seed keeps the branch layout and tip poses identical across levels.
    blades = np.random.default_rng(707 * mesh.group + layer)
    direction = unit(stem[1] - stem[0])
    for i in range([6, 5, 3, 0][level]):
        t = [.32, .77, .55, .19, .89, .66][i]
        if layer == ASH:
            t = [.25, .55, .83][i // 2]
        aim = direction * .42 + side * (-1 if i % 2 else 1) + blades.normal(0, .32, 3)
        face = UP + blades.normal(0, .54, 3)
        # Keep the exposed blades in scale on both the tallest and shortest stems.
        span = blades.uniform(.073, .096) * (1.04 if layer == HAZEL else 1.)
        mesh.blade(stem[0] * (1 - t) + stem[1] * t, aim, face, span, layer, hue, (mesh.group + i) % 4)
    for i in range(7):
        j = i // 2 + 1
        way = unit(stem[j] - stem[j - 1])
        aim = way + side * (1 if i % 2 else -1) * rng.uniform(.6, 1.55) + rng.normal(0, .25, 3)
        face = UP + rng.normal(0, .76, 3)
        scale = rng.uniform(.81, 1.15)
        droop, fold = rng.uniform(.08, .38), rng.uniform(.09, .48)
        tint = np.clip(hue + rng.normal(0, .18), 0, 1)
        if level == 3:
            # In reflections and coarse shadows the whole-spray masks can carry several
            # twigs. Match their projected area using the covered fractions of the maps.
            if i in (2, 5) or (layer == ASH and i == 6):
                reach = TWIG[layer][0] * scale * 1.19
                width = reach * {ALDER: .71, BEECH: .62, HAZEL: .80, ASH: 1.05}[layer]
                mesh.spray(stem[j], way if i == 6 else aim, face, reach, width, layer, droop, tint)
            continue
        if i == 1 and level == 2:
            continue
        mesh.twig(stem[j], way if i == 6 else aim, face, scale * [1, 1, 1.07][level], layer,
                  droop, fold, tint, 1 + (mesh.group + i) % 2)


def bough(mesh, rng, base, way, radius, bark, layer, level, dead):
    side = unit(np.cross(way, UP))
    u = np.linspace(0, 1, 7)[:, None]
    bow = rng.uniform(.12, .42) * UP + side * rng.uniform(-.24, .24)
    spots = base + u * way + u * (1 - u) * 4 * bow + u * rng.normal(0, .035, (7, 3))
    r = np.linspace(radius, .0032, len(spots))
    # Start inside the parent. Flare the first exposed ring into a small collar.
    spots = np.insert(spots, 1, .81 * spots[0] + .19 * spots[1], axis=0)
    r = np.insert(r, 1, 1.18 * r[0])
    r[0] *= .56
    if level == 0:
        rings = np.linspace(0, 7, 15)
        mesh.tube(PchipInterpolator(np.arange(8), spots)(rings), np.interp(rings, np.arange(8), r), 7, bark, .57)
    else:
        mesh.tube(spots, r, 6 - level, bark, .57)
    hue = rng.uniform(.12, .94)
    for shoot in range(5 if layer in (ASH, HAZEL) or dead else 10):
        j = 3 + shoot % 5
        direction = unit(spots[j] - spots[j - 1]) + side * (-1 if shoot % 2 else 1) * rng.uniform(.6, 1.56)
        direction += UP * rng.uniform(-.54, .32)
        length = rng.uniform(.32, .68) * (.68 if layer == HAZEL else 1.)
        t = np.linspace(0, 1, 5)[:, None]
        stem = spots[j] + t * (unit(direction) * length - UP * .16 * t + rng.normal(0, .014, (5, 3)))
        # Below the main lateral the shoots turn up before their leaves meet the lake.
        stem[:, 1] = np.maximum(.22, stem[:, 1])
        if level == 0:
            rings = np.linspace(0, 4, 9)
            widths = np.interp(rings, np.arange(5), [.005, .0036, .0026, .0016, .0006])
            mesh.tube(PchipInterpolator(np.arange(5), stem)(rings), widths, 5, bark, .78)
        elif level == 3:
            mesh.tube(stem[::2], [.005, .0026, .0006], 3, bark, .78)
        else:
            mesh.tube(stem, [.005, .0036, .0026, .0016, .0006], 3, bark, .78)
        if not dead:
            dress(mesh, rng, stem, layer, hue, level)


def tree(name, level, variant):
    layer, bark, height, leaders = FORMS[name]
    leaders = growth(leaders, layer, height, variant)
    rng = np.random.default_rng(602 + layer + 103 * variant)
    mesh = Mesh(level == 0)
    radius = height * (.010 if layer == HAZEL else .017)
    roots(mesh, rng, radius, bark, level)
    for index, spine in enumerate(leaders):
        path = np.asarray(spine)
        thick = radius * (1. if not index or layer == HAZEL else .55)
        # Sample through the branch sockets so a fork never misses the parent curve.
        ticks = np.arange(len(path))
        t = np.linspace(0, ticks[-1], 4 * ticks[-1] + 1)
        spots = PchipInterpolator(ticks, path)(t)
        r = thick * (1 - t / ticks[-1]) ** .72 + .006
        if index and layer != HAZEL:
            # The grain of a fork turns up out of the trunk before following the limb.
            spots[0] -= UP * thick * .48
            spots[1] = .72 * spots[1] + .28 * (spots[0] + UP * thick * 3.)
            r[:3] *= [.6, 1.29, 1.08]
        else:
            r[:2] *= [1.66, 1.15]
        mesh.tube(spots, r, [16, 11, 9, 6][level], bark, .38)
        spin = rng.uniform(0, np.pi * 2)
        for j in range(4 if index == 0 else 3, len(spots), 2 if layer in (ASH, HAZEL) else 1):
            spin += rng.uniform(2., 2.86)
            side = np.array([np.cos(spin), 0, np.sin(spin)])
            way = unit(spots[j] - spots[j - 1])
            length = rng.uniform(.75, 1.75) * (.52 if layer == HAZEL else 1.)
            direction = side + .36 * way + [.45, rng.uniform(-.45, .29), 0]
            if spots[j, 1] < 1.25:
                direction[1] = max(.02, direction[1])
            dead = j < 6 and rng.random() < .39
            bough(mesh, rng, spots[j], unit(direction) * length, min(.027, r[j] * .62), bark, layer, level, dead)
    # The largest group count sets the dispatch height for every visible tree.
    # Neighbouring shoots together fit one 96-vertex batch at the coarsest level.
    if layer in (ALDER, BEECH):
        mesh.groups = [(group + 1) // 2 for group in mesh.groups]
        mesh.group //= 2
    return mesh, height
