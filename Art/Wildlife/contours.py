"""Close contour feathers. Each root is combed in the skin frame and shares its bone weights.

Four tiles in the existing map hold the vanes. Colour travels on the feather, so a border breaks
along overlapping tips.
"""

import numpy as np

from atlas import cell_uv, srgb
from birds import BILL, EYE, LEG, SKIN, WING
from patterns import mix, noise, ramp
from surface import unit
from waterfowl import along_of, girths


def vane(index):
    """Each barb leaves the shaft at an angle and frays towards the edge."""
    def draw(u, v):
        x = 2 * u - 1
        a = np.abs(x)
        down = index >= 2
        sweep = v - a * (.42 if down else .27) + .07 * x * x
        lines = noise(np.stack([sweep * (72 if down else 135), x * 2], -1), index)
        groups = noise(np.stack([sweep * 23, x * 1.3], -1), index + 10)
        strands = noise(np.stack([u * 44 + v * 1.3, v * 2.0], -1), index + 20)
        fringe = .62 * strands + .38 * groups if down else .63 * lines + .37 * groups
        tip = 1 - (1 - np.sqrt(np.maximum(0, 1 - np.abs(x) ** 1.4))) * (.76 if down else .64)
        tip -= (1 - fringe) * (.35 if down else .13)
        edge = np.minimum((tip - v) * 1.9, 1 - a - .12 * (1 - groups))
        alpha = ramp(-.01, .10, edge) * ramp(.01, .24, v)
        alpha *= ramp(.16, .54, fringe + edge * (1.1 if down else 3.1))
        shaft = np.exp(-(x / .033)**2) * (1 - v)
        value = .74 + .16 * v + .30 * (fringe - .5) + .09 * (groups - .5) - .14 * shaft
        value += (.51 if down else .23) * (strands - .5)
        if not down:
            value += .055 * ramp(.6, .9, v)
        relief = .0022 * lines + .002 * groups + .004 * shaft + .001 * strands
        return np.repeat(value[..., None], 3, -1), alpha, relief, .8 + .15 * fringe

    return draw


def rows(bird):
    """Stagger the tracts in arc length, contracting the pitch up the neck."""
    spec = bird.spec
    skin = bird.skin
    size = spec["contour"]
    juvenile = spec.get("chick", False)
    rng = bird.rng
    # The first mesh is the triangulated skin. Choose a root in each occupied patch.
    points = bird.mesh.data["place"][0]
    s, turn = bird.mesh.data["coord"][0].T
    neck, head, end = along_of(spec)
    around = girths(spec)(s)
    down = ramp(.95 * neck, neck + .6 * (head - neck), s)
    neck_share = down
    if juvenile:
        down = np.ones_like(s)
    length = size * (1 - .55 * down) if not juvenile else np.full_like(s, size)
    pitch = length * .36
    grid = np.linspace(0, end, 1200)
    step = np.interp(grid, [0, .95 * neck, neck + .6 * (head - neck), end],
                     [.36, .36, .36 if juvenile else .162, .36 if juvenile else .162]) * size
    r = np.interp(s, grid, np.cumsum(np.gradient(grid) / step))
    row = np.round(r + rng.uniform(-.18, .18, len(s)))
    count = np.maximum(6, np.round(around * 2 * np.pi / pitch))
    col = np.round(turn * count / (2 * np.pi) + row * .5 + rng.uniform(-.15, .15, len(s))) % count
    # Random ordering avoids favouring one edge of a row in the marching-cubes traversal.
    order = rng.permutation(len(points))
    _, take = np.unique((row * 4096 + col)[order], return_index=True)
    take = order[take]
    take = take[np.argsort(s[take])]
    p = points[take]
    n = skin.normal(p)
    axis = np.stack([np.zeros(len(take)), -neck_share[take], 1 - neck_share[take]], -1)
    # On the crown the vanes sweep back, on the throat they point down towards the breast.
    crown = ramp(head - size * 1.1, head + size * .25, s[take])
    axis = mix(axis, [0, -.26, 1], crown)
    axis[:, 1] -= .17 * (1 - down[take])
    axis += rng.normal(size=axis.shape) * (.095 + down[take, None] * .15)
    way = unit(axis - n * (axis * n).sum(1, keepdims=True))
    length = length[take] * rng.uniform(.74, 1.22, len(p))
    # Avoid the orbit and keep the gape unobstructed.
    ef, eu, eye = spec["eye"]
    f, y = spec["bill"]["root"]
    probe = p + way * length[:, None] * .65
    safe = np.minimum.reduce([np.hypot(-q[:, 2] - ef, q[:, 1] - eu) for q in (p, probe)])
    keep = (safe > eye * 1.24) & ~((-p[:, 2] > f - eye) & (np.abs(p[:, 1] - y) < eye * 2.0))
    if "bare" in spec:
        keep &= ~(spec["bare"](p) | spec["bare"](probe))
    return take[keep], way[keep], length[keep], down[take][keep]


def dress(bird, paint):
    spec, mesh, rng = bird.spec, bird.mesh, bird.rng
    cells = spec["cells"]
    # Body, folded wing and flight feathers already occupy up to twelve of the sixteen tiles.
    cells.extend([cells[0]] * (12 - len(cells)) + [vane(i) for i in range(4)])
    table, _ = mesh.merged()
    # 0 and 255 retain their original meaning for light meshes and other wildlife.
    tag = np.select([table["region"][:, 0] == k for k in (SKIN, BILL, LEG, WING, EYE)], [1, 2, 3, 1, 4])
    web = (table["cell"][:, 0] >= 0) & (table["region"][:, 0] == LEG)
    tag = np.where(web, 253, np.where(table["thin"][:, 0] > 0, 252, tag))
    detail = np.zeros((len(tag), 4), np.uint8)
    detail[:, 0] = tag
    detail[:, 1] = np.rint(table["open"][:, 0] * 255)
    # A small eye only occupies a few texels in the full atlas. Carry its local coordinates
    # explicitly to preserve the pupil and one catchlight at very short viewing distances.
    eye = tag == 4
    r, a = table["coord"][eye].T
    detail[eye, 2:] = np.rint(128 + 84 * r[:, None] * np.stack([np.cos(a), np.sin(a)], -1))
    take, way, length, down = rows(bird)
    p, n = table["place"][take], table["normal"][take]
    across = unit(np.cross(way, n))
    sample = bird.skin.settle(p + way * (.51 * length[:, None]))
    arc, angle = bird.skin.spine(sample).T
    look = paint(dict(place=sample, normal=n, along=arc, round=angle, region=np.full(len(p), SKIN)))
    tint = look["color"] * rng.uniform(.91, 1.14, (len(p), 1))
    tint *= table["open"][take] ** .5
    # The middle row arches clear of the base. The tip follows the local body curvature.
    t = np.array([0., .58, 1.])[None, :, None]
    spine = p[:, None] + way[:, None] * length[:, None, None] * t
    spine = bird.skin.settle(spine)
    tilt = rng.uniform(-.10, .10, len(p))
    lift = (.11 + .14 * down) * rng.uniform(.70, 1.30, len(p))
    height = -.032 + t[..., 0] * lift[:, None] + .045 * np.sin(t[..., 0] * np.pi)
    spine += bird.skin.normal(spine) * (height * length[:, None])[..., None]
    edge = np.array([-1., 1.])[None, None, :, None]
    width = length * (.235 - .076 * down)
    turn = across + tilt[:, None] * n
    points = spine[:, :, None] + turn[:, None, None] * edge * width[:, None, None, None]
    normals = bird.skin.normal(spine)[:, :, None] + edge * turn[:, None, None] * .14 - way[:, None, None] * .10
    uv = np.stack([cell_uv(12 + i, *np.broadcast_arrays([0, 1], t[0])) for i in range(4)])
    choice = rng.integers(0, 2, len(p)) + 2 * (down > .5)
    faces = np.array([[0, 1, 2], [1, 3, 2], [2, 3, 4], [3, 5, 4]]) + 6 * np.arange(len(p))[:, None, None]
    repeat = lambda field: np.repeat(table[field][take], 6, axis=0)
    mesh.add(points.reshape(-1, 3), normals.reshape(-1, 3), faces.reshape(-1, 3), thin=1,
             cell=uv[choice].reshape(-1, 2), bones=repeat("bones"), weights=repeat("weights"))
    # The otherwise unused bytes hold a constant sRGB tint, shared by the six vertices of a vane.
    kind = np.where(look["shine"] > .12, 251, 254)
    tags = np.column_stack([kind, np.rint(srgb(tint) * 255)]).astype(np.uint8)
    print("groomed", len(take), "contours,", np.sum(down > .5), "down")
    return np.concatenate([detail, tags.repeat(6, axis=0)])
