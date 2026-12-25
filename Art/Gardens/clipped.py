"""Plants under the shears: hedges in lengths that join end to end, topiary, and the round cherry laurels left to grow."""

import numpy as np

from foliage import LAUREL, TWIG, UP, Mesh, unit

# Metres of hedge in one plant. Neighbours overlap by a hand's width.
LENGTH = 2.0
# Leaf area over the area of the clipped face, and how much larger a twig stands for at each level.
COVER = 2.3
LARGER = (1.0, 1.75, 2.5, 3.1)
SHARE = (1.0, 0.92, 0.86, 0.86)


def swell(x, y, seed):
    """Shears leave no plane. Metres in and out, the same at both ends of a length."""
    turn = 2 * np.pi * x / LENGTH
    return (0.022 * np.sin(turn + seed) * np.cos(2.1 * y + seed) + 0.013 * np.sin(3 * turn + 1.7 * seed + 3 * y)
            + 0.010 * np.cos(5 * turn - 4.4 * y + seed))


def leafy(mesh, rng, spot, out, layer, scale, level, hue, ragged=1.0, along=None):
    """One twig on a clipped face that looks towards `out`."""
    if along is None:
        along = unit(np.cross(UP, out) + 1e-6)
    up = unit(np.cross(out, along)) * (1 if np.cross(out, along)[1] >= 0 else -1)
    # Shoots grow up and outwards. The shears stop most of them at the same plane.
    way = unit(up * rng.uniform(0.25, 1.0) + along * rng.normal(0, 0.62) + out * rng.uniform(0.05, 0.62))
    face = unit(out + UP * 0.28 + rng.normal(0, 0.42, 3))
    big = scale * LARGER[level] * rng.uniform(0.82, 1.22)
    span = TWIG[layer][0] * big
    # The foot sits inside so that the middle of the twig lies on the face.
    root = spot - way * span * 0.52 - out * abs(rng.normal(0, 0.034)) + out * (0.055 * ragged * max(0, rng.normal(0, 0.55)))
    tone = np.clip(hue + rng.normal(0, 0.17), 0, 1)
    if level == 0:
        mesh.twig(root, way, face, big, layer, rng.uniform(0.05, 0.35), rng.uniform(0.1, 0.45), tone)
    else:
        mesh.flat_twig(root, way, face, big, layer, rng.uniform(0.05, 0.30), tone, 1 + mesh.count // 4 % 2)


def twigs(area, layer, scale, level):
    """How many twigs close a face of this area."""
    span, _, _, cover = TWIG[layer]
    each = (span * scale * LARGER[level]) ** 2 * np.mean(cover)
    # Laurel leaves stand in tufts and leave holes between them.
    return max(3, round(area * COVER * (1.35 if layer == LAUREL else 1) * SHARE[level] / each))


def core(mesh, rings, bark):
    """The brown shade inside: a closed shape that no gap between the leaves shows light through."""
    rings = np.asarray(rings, float)
    n, sides = rings.shape[:2]
    middle = rings.mean(1, keepdims=True)
    normal = rings - middle
    normal /= np.linalg.norm(normal, axis=2, keepdims=True) + 1e-9
    around = np.linspace(0, 2, sides)
    uv = np.stack(np.broadcast_arrays(around[None], np.arange(n)[:, None] * 0.6), -1)
    tag = np.zeros((n * sides, 4))
    tag[:, 1], tag[:, 2] = bark, 0.5
    q = (np.arange(n - 1)[:, None] * sides + np.arange(sides - 1)).ravel()
    faces = np.stack([q, q + 1, q + sides, q + 1, q + sides + 1, q + sides], 1).reshape(-1, 3)
    caps = [[e, e + i, e + i + 1] for e in (0, (n - 1) * sides) for i in range(1, sides - 2)]
    mesh.add(rings.reshape(-1, 3), normal.reshape(-1, 3), uv.reshape(-1, 2), tag, np.concatenate([faces, caps]))


def hedge(seed, level, layer, bark, high, wide, scale, ragged=1.0):
    """X runs along the hedge. The sides lean in a little so that the foot gets light, and the shoulders are round."""
    mesh = Mesh(level == 0)
    rng = np.random.default_rng(seed * 10 + level)
    low, round_ = 0.10, 0.13
    half = lambda y: 0.5 * wide * (1 - 0.13 * y / high)  # noqa: E731
    cut = 0.17
    profile = [(half(low) - cut, low + 0.06), (half(high * 0.5) - cut, high * 0.5), (half(high) - cut - 0.03, high - cut - 0.07),
               (0.05, high - cut)]
    ring = np.array(profile + [(-x, y) for x, y in profile[::-1]] + profile[:1])
    core(mesh, [[(x, y, z) for z, y in ring] for x in np.linspace(-LENGTH / 2 + cut, LENGTH / 2 - cut, 3)], bark)
    if level < 3:
        # Bare stems show under the lowest leaves.
        for x in np.arange(-LENGTH / 2 + 0.17, LENGTH / 2, 0.34):
            x += rng.normal(0, 0.05)
            z = rng.normal(0, 0.05)
            mesh.tube([[x, -0.12, z], [x + rng.normal(0, 0.03), 0.12, z], [x + rng.normal(0, 0.05), 0.42, z * 0.5]], [0.028, 0.021, 0.014], [6, 4, 3][level], bark)
    side = LENGTH * (high - low - round_)
    cells = 4
    faces = [(s, part) for s in (-1, 1) for part in range(2)] + [(0, 0)]
    for block in range(cells):
        for s, part in faces:
            mesh.group += 1
            hue = 0.5 + 0.16 * np.sin(block * 2.4 + part * 1.7 + s + seed)
            count = twigs((side / 2 if s else LENGTH * (wide + 0.10)) / cells, layer, scale, level)
            for i in range(count):
                x = ((block + rng.random()) / cells - 0.5) * LENGTH
                if s:
                    t = (part + rng.random()) / 2
                    y = low + 0.05 + t * (high - low - 0.05)
                    out = unit(np.array([0, 0.13 * wide / high, s]))
                    # The last hand's width turns over the shoulder.
                    bend = np.clip((y - (high - round_)) / round_, 0, 1)
                    z = s * (half(y) - round_ * 0.75 * bend**2 + swell(x, y, seed + s))
                    out = unit(out + UP * bend * 1.1)
                    leafy(mesh, rng, np.array([x, y, z]), out, layer, scale, level, hue, ragged, np.array([1.0, 0, 0]))
                else:
                    z = rng.uniform(-1, 1) * (half(high) - 0.02)
                    y = high - 0.03 + 0.7 * swell(x, z, seed) - 0.05 * (abs(z) / half(high)) ** 4
                    leafy(mesh, rng, np.array([x, y, z]), UP, layer, scale, level, hue + 0.10, ragged * 1.3, unit(np.array([rng.normal(), 0, rng.normal()])))
    # Both ends are closed as well: any length may be the last before a gate.
    for end in (-1, 1):
        mesh.group += 1
        for _ in range(twigs(0.8 * wide * high, layer, scale, level)):
            y = rng.uniform(low + 0.05, high - 0.06)
            z = rng.uniform(-1, 1) * (half(y) - 0.05)
            x = end * (LENGTH / 2 - 0.03 - 0.05 * (abs(z) / half(y)) ** 3) + swell(z, y, seed)
            leafy(mesh, rng, np.array([x, y, z]), np.array([float(end), 0.05, 0]), layer, scale, level, 0.5, ragged, np.array([0, 0, 1.0]))
    beside(mesh)
    return mesh, tip(mesh), 0.5


def beside(mesh):
    """The leaves of both neighbours shade the ends of a length, or every joint would show as a pale stripe."""
    middles, areas = np.array(mesh.middles), list(mesh.areas)
    mesh.middles = list(np.concatenate([middles, middles - [LENGTH, 0, 0], middles + [LENGTH, 0, 0]]))
    mesh.areas = areas * 3


def tip(mesh):
    """Keep the modelled height: `finish` stretches a mesh so that its highest corner reaches the height it is given."""
    return float(max(p[:, 1].max() for p in mesh.place))


def shell(mesh, rng, level, layer, scale, high, wide, outline, ragged, tall=6, around=6):
    """Twigs over a body of revolution. `outline` gives its radius, 0 to 1, for a height of 0 to 1."""
    t = (np.arange(200) + 0.5) / 200
    r = np.array([outline(v) for v in t]) * wide
    slope = np.gradient(r, t * high)
    strip = 2 * np.pi * r * np.sqrt(1 + np.minimum(slope**2, 9)) * high / 200
    share = np.cumsum(strip) / strip.sum()
    lumps = rng.uniform(0, 2 * np.pi, 3)
    count = twigs(strip.sum(), layer, scale, level)
    # One group for every patch of the crown, so that patches behind it are not drawn.
    for k in range(tall * around):
        mesh.group += 1
        row, column = divmod(k, around)
        hue = rng.uniform(0.3, 0.7)
        for _ in range(max(2, round(count / (tall * around)))):
            v = np.interp((row + rng.random()) / tall, share, t)
            a = (column + rng.random()) / around * 2 * np.pi
            lump = 1 + (0.13 * np.sin(3 * a + 5 * v + lumps[0]) + 0.10 * np.sin(5 * a - 7 * v + lumps[1])) * min(1.6, ragged - 1)
            reach = np.interp(v, t, r) * lump
            lean = np.interp(v, t, slope)
            out = unit(np.array([np.cos(a), -np.clip(lean, -3, 1.2), np.sin(a)]))
            leafy(mesh, rng, np.array([np.cos(a) * reach, v * high, np.sin(a) * reach]), out, layer, scale, level, hue, ragged)


def heart(mesh, high, wide, outline, bark, inset):
    a = np.linspace(0, 2 * np.pi, 9)
    rings = []
    for t in (0.06, 0.3, 0.55, 0.8, 0.93):
        r = max(0.03, outline(t) * wide * 0.92 - inset)
        rings.append(np.stack([np.cos(a) * r, np.full(9, t * high * 0.97), np.sin(a) * r], 1))
    core(mesh, rings, bark)


def bush(seed, level, layer, bark, high, wide, scale):
    """A shrub nobody clips: lobed, wider than its foot, with leaves down to the ground."""
    mesh, rng = Mesh(level == 0), np.random.default_rng(seed * 10 + level)
    outline = lambda t: (np.sin(np.pi * np.clip(0.20 + 0.80 * t, 0, 1))) ** 0.55  # noqa: E731
    heart(mesh, high, wide, outline, bark, 0.30)
    shape = np.random.default_rng(seed)
    stems = [(shape.uniform(0, 6.3), shape.uniform(0.3, 0.7)) for _ in range(5)]
    for a, reach in stems:
        way = np.array([np.cos(a), 0, np.sin(a)]) * reach * wide
        mesh.tube([[way[0] * 0.15, -0.15, way[2] * 0.15], [way[0] * 0.5, high * 0.3, way[2] * 0.5], way + UP * high * 0.7], [0.034, 0.024, 0.010],
                  [7, 5, 4, 3][level], bark, 0.3)
    shell(mesh, rng, level, layer, scale, high, wide, outline, 2.6)
    # A second layer inside gives the gaps depth.
    shell(mesh, rng, level, layer, scale * 1.15, high * 0.86, wide * 0.80, outline, 2.2, 3, 5)
    return mesh, tip(mesh), 0.55


def topiary(seed, level, layer, bark, high, wide, cone=False):
    """A ball or a cone of yew or thuja."""
    mesh, rng = Mesh(level == 0), np.random.default_rng(seed * 10 + level)
    if cone:
        outline = lambda t: min(1, 6 * t + 0.55) * (1 - t) ** 0.72 * 1.05  # noqa: E731
    else:
        outline = lambda t: np.sqrt(np.clip(1 - (2.0 * (0.06 + 0.94 * t) - 1) ** 2, 0, 1)) ** 0.9  # noqa: E731
    heart(mesh, high, wide, outline, bark, 0.11)
    shell(mesh, rng, level, layer, 0.78, high, wide, outline, 1.1, 4, 6)
    return mesh, tip(mesh), 0.5
