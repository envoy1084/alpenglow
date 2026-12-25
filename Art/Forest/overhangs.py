"""Low laterals rooted on the bank. The local X axis points out over deep water."""

import numpy as np
from scipy.interpolate import PchipInterpolator

from bank_trees import FORMS, bough, growth, tree
from foliage import ALDER, BEECH, HAZEL, SPRUCE, SPRUCE_BARK, UP, unit
from spruce import conifer

# In Forest.overhangs order. Foot XZ, outward heading, and the bends after the first fork, in metres.
SITES = {
    "BeechWall": (3786., -2298.25, 110, BEECH, [
        (.81, 1.62, .17), (1.78, 1.83, .28), (2.74, 1.64, .19), (3.65, 1.43, -.32), (4.93, .83, -.43)]),
    "AlderCove": (4014.25, -2297.25, 60, ALDER, [
        (.78, 1.49, -.06), (1.36, 1.92, -.13), (2.61, 1.8, .06), (3.72, 1.23, .48), (4.58, .92, .42)]),
    "HazelFalls": (3466.75, -2070.25, 115, HAZEL, [
        (.69, 1.27, .08), (1.49, 1.55, .24), (2.33, 1.42, .08), (3.15, 1.02, -.17), (4.07, .61, -.22)]),
    "SpruceStream": (348., -11.5, 116, SPRUCE, [
        (.82, 1.91, -.04), (1.72, 1.48, -.18), (2.92, 1.19, -.15), (3.9, .86, .16), (4.74, .95, .37)]),
    "AlderRavine": (238., 100., 138, ALDER, [
        (.82, 1.73, -.16), (1.82, 1.91, -.37), (2.8, 1.34, -.2), (3.61, 1.15, .08), (4.87, .88, -.23)]),
    "BeechRavine": (246.5, 81.5, 170, BEECH, [
        (1.08, 1.71, -.31), (2.13, 1.68, -.42), (2.85, 1.49, -.19), (3.58, 1.38, .19), (4.66, 1.03, .51)]),
    "SpruceIsland": (-183.75, 35.5, 147, SPRUCE, [
        (.95, 1.73, .15), (1.84, 1.55, .46), (2.72, 1.1, .55), (3.53, .84, .38), (4.32, .92, .06)]),
    "HazelCastle": (-775.25, 431.25, 116, HAZEL, [
        (.57, 1.52, .18), (1.46, 1.86, -.12), (2.44, 1.54, -.16), (3.32, 1.04, .12), (4.28, .75, .31)]),
}


def needles(mesh, rng, spot, way, side, level):
    """A pendant comb of short shoots, with a lifted tip."""
    t = np.linspace(0, 1, 8)[:, None]
    stem = spot + t * way - UP * (t * .38 - .13 * t**4)
    mesh.tube(stem, np.linspace(.012, .0018, len(t)), [7, 5, 4, 3][level], SPRUCE_BARK, .63)
    mesh.group += 1
    for i in range(1, 8):
        aim = unit(way + (-1)**i * .54 * side - UP * rng.uniform(.18, 1.28))
        face = UP + rng.normal(0, .48, 3)
        size = rng.uniform(.68, 1.05)
        if level < 3:
            mesh.twig(stem[i], aim, face, size, SPRUCE, .15, .34, .45, 1 + i % 2)
            if i < 6:
                # Hang a second comb under the long, light-facing shoots.
                down = unit(way * .37 - (-1)**i * .63 * side - UP * (.6 + .15 * i))
                mesh.twig(stem[i], down, face + side, size * 1.17, SPRUCE, .25, .48, .36, 2 - i % 2)
        elif i % 2:
            mesh.spray(stem[i], aim, face, .52 * size, .31 * size, SPRUCE, .19, .45)


def lift(points):
    # Low shoots turn up towards the light. Bend the whole shoot, including its junctions.
    y = points[:, 1]
    y[:] = .39 + np.logaddexp(0., (y - .39) * 5.) / 5.


def limb(site, level, seed):
    _, _, _, layer, path = site
    rng = np.random.default_rng(seed)
    if layer == SPRUCE:
        height, bark = 7.6, SPRUCE_BARK
        mesh, _, _ = conifer(seed, level, height, .32, 1.78)
        # Meet the leaning leader at the height of the surviving low whorl.
        centre = np.random.default_rng(seed).normal(0, .012, 2) * 2.15
        socket = [centre[0], 2.15, centre[1]]
    else:
        name = {BEECH: "BankBeech", HAZEL: "BankHazel", ALDER: "BankAlder"}[layer]
        _, bark, height, leaders = FORMS[name]
        # Start from the individual that shed its lower fork.
        mesh, _ = tree(name, level, 1)
        socket = growth(leaders, layer, height, 1)[0][1]
    spine = PchipInterpolator(np.arange(6), [socket, *path])
    knots = np.linspace(0, 5, 31)
    wood = spine(knots)
    width = .034 if layer == HAZEL else .058
    radii = width * np.interp(knots, np.arange(6), [1.17, .91, .69, .44, .26, .045])
    start, leaves = len(mesh.place), len(mesh.middles)
    mesh.tube(wood, radii, [14, 10, 7, 5][level], bark, .57)
    for j in (5, 8, 12, 14, 17, 18, 20, 23, 25, 27, 28, 30):
        side = 1 if j in (5, 12, 17, 20, 25, 28) else -1
        reach = rng.uniform(.72, 1.21) * min(1, (35 - j) / 12)
        way = unit(np.array([rng.uniform(.21, .87), rng.uniform(-.2, .32), side])) * reach
        if layer == SPRUCE:
            needles(mesh, rng, wood[j], way, np.array([1., 0., 0.]), level)
        else:
            bough(mesh, rng, wood[j], way, min(.018, radii[j] * .7), bark, layer, level, j == 8)
    for points in mesh.place[start:]:
        lift(points)
    centres = np.array(mesh.middles[leaves:])
    lift(centres)
    mesh.middles[leaves:] = centres
    lift(wood)
    return mesh, height, wood, start


def overhangs(ground, first, record):
    """Plant records and the wet tips, in tree coordinates, for ForestDrips."""
    rows = np.zeros(len(SITES), record)
    drops = []
    for i, (name, site) in enumerate(SITES.items()):
        x, z, angle, layer, path = site
        foot = ground.at(np.array([x]), np.array([z]))[0] - .1
        crown = None
        for level in range(4):
            mesh, height, wood, start = limb(site, level, 809 + i)
            crown = mesh.finish(f"{name}{level}.tree", height, .56, crown)
            if level == 0:
                scale = height / max(points[:, 1].max() for points in mesh.place)
                tips = np.array([points[3] for points, group in zip(mesh.place[start:], mesh.groups[start:])
                                 if group and points[3, 0] > 2.6 and points[3, 1] < 1.7])
                tips[:, 1] *= scale
                for tip in tips[np.linspace(0, len(tips) - 1, 12).astype(int)]:
                    drops.append([*tip, i])
                wood[:, 1] *= scale
                length = np.linalg.norm(np.diff(wood, axis=0), axis=1).sum()
                low = foot + min(p[:, 1].min() for p in mesh.place[start:]) * scale
                print(name, "foot", foot, "tip", foot + wood[-1, 1], "lowest", low, "arc", length)
        rows[i] = ([x, foot, z], height, first + i, round(angle / 360 * 255), 85 + i * 12,
                   155, 72, 89 if layer == SPRUCE else 111, [2, 1])
    return rows, np.array(drops, "<f4")


def plant():
    from bank import INDIVIDUALS
    from plant import KIND, OUT, RECORD, Bank
    from shelves import WALL

    first = len(KIND) + len(INDIVIDUALS) * len(FORMS)
    plants = np.fromfile(OUT / "Plants.bin", RECORD)
    plants = plants[plants["kind"] < first]
    bank = Bank()
    rows, drops = overhangs(bank, first, RECORD)
    x, y, z = rows["place"].T
    if np.any(y < 0) or np.any(np.linalg.norm(bank.slope(x, z), axis=1) > WALL):
        raise ValueError("A low branch needs a dry ledge")
    drops[:, 3] += len(plants)
    np.concatenate([plants, rows]).tofile(OUT / "Plants.bin")
    drops.tofile(OUT / "Drips.bin")


if __name__ == "__main__":
    plant()
