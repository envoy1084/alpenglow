"""Trailing geraniums. Each cluster curves over the outer lip of the planter."""

import numpy as np

import gallery
from mesh import Mesh, swatch, unit
from surveyed import UP

PETALS = [swatch(k) for k in ("D51522", "E43353", "AB0820", "C51115", "E84275", "FFE7D7")]


def layers(mesh, detail, count):
    # Long galleries can stretch well beyond the close-up range. Keep a few flowers
    # on every stem and let the nearest wall panels carry the rest of the bunch.
    if detail is None:
        yield mesh, slice(None)
        return
    main = np.arange(count) % 3 == 0
    yield mesh, main
    yield detail, ~main


def rosettes(mesh, detail, centres, normals, radii, colour, lobes, bend):
    """Fold a scalloped rim around the heart of a leaf or bloom."""
    n = unit(normals)
    u = unit(np.cross(n, mesh.random.normal(size=n.shape)))
    v = np.cross(n, u)
    sides = lobes * 2
    angle = np.arange(sides) * (2 * np.pi / sides)
    roll = 0.90 + 0.1 * np.cos(angle * lobes)
    rim = (np.cos(angle)[:, None] * u[:, None] + np.sin(angle)[:, None] * v[:, None]) * roll[:, None]
    offset = rim + (bend * roll**2 + 0.12 * np.sin(2 * angle))[:, None] * n[:, None]
    points = np.concatenate([centres[:, None], centres[:, None] + offset * radii[:, None, None]], 1)
    normals = np.concatenate([n[:, None], unit(n[:, None] - rim * bend)], 1)
    k = np.arange(sides)
    fan = np.stack([0 * k, 1 + k, 1 + (k + 1) % sides], 1)
    tint = np.repeat(colour[:, None], sides + 1, 1)
    tint[:, 0] *= 0.56
    uv = np.vstack([[0.5, 0.5], np.stack([0.5 + 0.5 * np.cos(angle), 0.5 + 0.5 * np.sin(angle)], 1)])
    for layer, take in layers(mesh, detail, len(points)):
        n = len(points[take])
        faces = fan + (sides + 1) * np.arange(n)[:, None, None]
        layer.add("Built_Leaf", points[take].reshape(-1, 3), normals[take].reshape(-1, 3), np.tile(uv, (n, 1)),
                  faces.reshape(-1, 3), tint=tint[take].reshape(-1, 3), seed=0 if layer is detail else None)


def stalks(mesh, detail, bases, tips, radius):
    side = unit(np.cross(tips - bases, UP)) * radius
    corners = np.stack([bases - side, bases + side, tips + side, tips - side], 1)
    uv = np.tile([[0, 0], [0.01, 0], [0.01, 0.1], [0, 0.1]], (len(tips), 1, 1))
    for layer, take in layers(mesh, detail, len(tips)):
        layer.quads("Built_Leaf", corners[take], uv[take], tint=swatch("4C5B19"), seed=0 if layer is detail else None)


def geraniums(mesh, detail, origin, along, out, length):
    rng = mesh.random
    bunches = max(2, round(length * 6))
    x = (np.arange(bunches) + rng.uniform(0.15, 0.85, bunches)) * length / bunches
    roots = origin + x[:, None] * along
    tips = roots + rng.uniform(-0.07, 0.07, (bunches, 1)) * along + rng.uniform(0.12, 0.24, (bunches, 1)) * out
    tips += rng.uniform(-0.36, 0.10, (bunches, 1)) * UP
    leaves, heads = [], []
    for base, tip in zip(roots, tips):
        bend = base + out * 0.09 + UP * rng.uniform(0.09, 0.17)
        head = bend + UP * rng.uniform(0.065, 0.17) + out * rng.uniform(-0.08, 0.08)
        mesh.tube("Built_Leaf", [base, bend, tip], 0.005, 4, caps=False, tint=swatch("586524"))
        mesh.tube("Built_Leaf", [bend, head], 0.003, 4, caps=False, tint=swatch("607230"))
        leaves.extend(np.linspace(base, bend, 6))
        leaves.extend(np.linspace(bend, tip, 10))
        branch = (head + bend) / 2 + 0.08 * along
        mesh.tube("Built_Leaf", [bend, branch], 0.002, 4, caps=False, tint=swatch("657134"))
        heads.extend([head, tip, branch])
    stems = np.array(leaves)
    leaves = stems + rng.normal(0, 0.03, (len(leaves), 3))
    stalks(mesh, detail, stems, leaves, 0.002)
    normals = rng.normal(size=leaves.shape) + out * 0.95 + UP
    tones = rng.uniform(0.28, 1.06, (len(leaves), 1)) * np.array(swatch("53722D"))
    rosettes(mesh, detail, leaves, normals, rng.uniform(0.038, 0.082, len(leaves)), tones, 6, -0.32)
    # The small five-petalled florets turn outwards in a dome.
    heads = np.repeat(heads, 8, axis=0)
    normals = unit(rng.normal(size=heads.shape) + out * 0.85 + UP * 0.7)
    colour = np.array(PETALS[rng.integers(len(PETALS))])
    tones = colour * rng.uniform(0.55, 1.48, (len(heads), 1))
    stalks(mesh, detail, heads, heads + normals * 0.034, 0.0015)
    rosettes(mesh, detail, heads + normals * 0.034, normals, rng.uniform(0.021, 0.035, len(heads)), tones, 5, 0.37)


def flower_box(wall, u, v, d, style, *, detail=None):
    wall.box("Built_Beam", u, (v, v + 0.17), (d, d + 0.19), "", tint=style.trim, grime=0.45)
    a, b = u
    if not wall.fine:
        start = float(wall.mesh.random.random())
        wall.face(gallery.SKIN, u, (v - 0.19, v + 0.43), d + 0.204, gallery.rect(gallery.BLOOMS, (b - a) / 2.6, start))
        return
    wall.box("Built_Beam", (a - 0.01, b + 0.01), (v + 0.135, v + 0.17), (d + 0.19, d + 0.212), tint=style.trim)
    for x in (a + 0.1, b - 0.1):
        wall.box("Built_Metal", (x - 0.014, x + 0.014), (v - 0.02, v + 0.123), (d + 0.19, d + 0.203), tint=(0.1, 0.09, 0.08))
        wall.box("Built_Metal", (x - 0.014, x + 0.014), (v - 0.02, v), (d - 0.09, d + 0.19), "", tint=(0.1, 0.09, 0.08))
    # Planting density must not move the next opening or change its shutters.
    plants = Mesh(int(wall.mesh.random.integers(1 << 30)))
    geraniums(plants, detail, wall.at(a, v + 0.16, d + 0.07), wall.u, wall.n, b - a)
    wall.mesh.join(plants)
