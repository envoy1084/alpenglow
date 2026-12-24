"""Roofs: tiles laid one by one near the viewer, boards and rafters below, gutters, ridge and verge."""

import numpy as np
import shapely

import cladding
from mesh import REACH, WHITE, unit
from surveyed import UP

# Clay tiles across and courses up one repeat of the scan, and where its first tile starts.
CLAY = (11, 6, 0.0586)
THICK = 0.17
# Across one tile: share of its width, and height above the batten.
WAVE = np.array([0.0, 0.14, 0.3, 0.72, 1.0]), np.array([0.024, 0.034, 0.013, 0.008, 0.024])


class Look:
    """What a roof is made of."""

    def __init__(self, skin="Built_Clay", tint=WHITE, moss=0.35, trim=("Built_Beam", (0.5, 0.42, 0.36)),
                 boards=("Built_Board", (1.05, 0.95, 0.9)), gutter=("Built_Metal", (0.32, 0.2, 0.14)), fine=True):
        self.skin, self.tint, self.moss, self.trim, self.boards = skin, tint, moss, trim, boards
        self.gutter, self.fine = gutter, fine


def clay_uv(flat, corner):
    across, up = REACH["Built_Clay"]
    return np.stack([CLAY[2] / CLAY[0] + (flat[:, 0] - corner[0]) / across, (flat[:, 1] - corner[1]) / up - CLAY[2]], 1)


def clay_tiles(mesh, roof, look):
    """Every tile is its own piece, tilted, a little out of line, with its own shade of clay."""
    across, up = REACH["Built_Clay"]
    wide, tall = across / CLAY[0], up / CLAY[1]
    west, south, east, north = roof.shape.bounds
    i, k = np.meshgrid(np.arange(int(np.ceil((east - west) / wide))), np.arange(int(np.ceil((north - south) / tall))))
    i, k = i.ravel(), k.ravel()
    x, y = west + i * wide, south + k * tall
    cells = shapely.box(x, y, x + wide, y + tall)
    whole = shapely.contains(roof.shape, shapely.buffer(cells, -0.004))
    edge = ~whole & shapely.intersects(roof.shape, cells)
    rest = shapely.union_all(shapely.intersection(cells[edge], roof.shape))
    if not rest.is_empty:
        mesh.sheet("Built_Clay", rest, roof.origin + roof.n * 0.018, roof.u, roof.v, 0,
                   uv=lambda p: clay_uv(p, (west, south)), tint=look.tint, moss=look.moss)
    i, k, x, y = (v[whole] for v in (i, k, x, y))
    n = len(i)
    if not n:
        return
    random = mesh.random
    share, wave = WAVE
    m = len(share)
    tip = 0.03 + random.normal(0, 0.004, n)
    slip = random.normal(0, 0.006, n)
    px = x[:, None] + share * wide
    foot, head = y + slip, y + tall + 0.02
    low = wave + tip[:, None]
    high = wave + 0.004
    points, normals, uv = [], [], []
    slope = np.gradient(wave, share * wide)
    lean = (low - high) / tall
    lit = unit(-slope[None, :, None] * roof.u + lean[..., None] * roof.v + roof.n)
    s = CLAY[2] / CLAY[0] + (px - west) / across
    t = k / CLAY[1] - CLAY[2] + 0.004
    for row, height, v in ((foot, low, t), (head, np.broadcast_to(high, low.shape), t + 1 / CLAY[1] - 0.008)):
        points.append(roof.origin + px[..., None] * roof.u + row[:, None, None] * roof.v + height[..., None] * roof.n)
        normals.append(lit)
        uv.append(np.stack([s, np.broadcast_to(v[:, None], s.shape)], -1))
    drop = points[0] - 0.03 * roof.n
    for row, v in ((points[0], t), (drop, t - 0.006)):
        points.append(row)
        normals.append(np.broadcast_to(-roof.v, row.shape))
        uv.append(np.stack([s, np.broadcast_to(v[:, None], s.shape)], -1))
    points, normals, uv = (np.stack(v, 1) for v in (points, normals, uv))
    a = np.arange(m - 1)
    strip = np.concatenate([[[j, j + 1, m + j + 1], [j, m + j + 1, m + j], [3 * m + j, 3 * m + j + 1, 2 * m + j + 1],
                             [3 * m + j, 2 * m + j + 1, 2 * m + j]] for j in a])
    faces = (np.arange(n)[:, None, None] * 4 * m + strip).reshape(-1, 3)
    shade = np.exp(random.normal(0, 0.13, (n, 1))) * (1 + random.normal(0, 0.035, (n, 3)))
    tint = np.repeat(np.array(look.tint) * shade, 4 * m, 0)
    moss = np.repeat(np.clip(look.moss + random.normal(0, 0.12, n), 0, 1), 4 * m)
    mesh.add("Built_Clay", points.reshape(-1, 3), normals.reshape(-1, 3), uv.reshape(-1, 2), faces, tint=tint, moss=moss)


def clay_patches(mesh, roof, look, size):
    """A sheet of tiles in patches of a few, each from another part of the scan, so that the scan never repeats."""
    across, up = REACH["Built_Clay"]
    wide, tall = across / CLAY[0] * size[0], up / CLAY[1] * size[1]
    west, south, east, north = roof.shape.bounds
    for k in range(int(np.ceil((north - south) / tall))):
        for i in range(int(np.ceil((east - west) / wide))):
            x, y = west + i * wide, south + k * tall
            patch = shapely.intersection(shapely.box(x, y, x + wide, y + tall), roof.shape)
            if patch.area < 1e-3:
                continue
            turn = mesh.random.integers(CLAY[0]) / CLAY[0], mesh.random.integers(CLAY[1]) / CLAY[1]
            shade = np.exp(mesh.random.normal(0, 0.03)) * (1 + mesh.random.normal(0, 0.01, 3))
            mesh.sheet("Built_Clay", patch, roof.origin + roof.n * 0.02, roof.u, roof.v, 0, uv=lambda p, t=turn: clay_uv(p, (west, south)) + t,
                       tint=tuple(np.array(look.tint) * shade), moss=float(np.clip(look.moss + mesh.random.normal(0, 0.1), 0, 1)))


def courses(mesh, roof, look):
    """Stagger lapped shingles over a dark bed. The bed closes slivers at hips and valleys."""
    west, south, east, north = roof.shape.bounds
    across, up = REACH[look.skin]
    width, step = (0.108, up / 26) if look.skin == "Built_Shingle" else (0.224, up / 27)
    # One course in each repeat follows the scan's corresponding row.
    bed = roof.origin + roof.n * 0.006
    mesh.sheet(look.skin, roof.shape, bed, roof.u, roof.v, 2, tint=look.tint,
               uv=lambda p: (p - [west, south]) / [across, up], moss=look.moss)
    ix, iy = np.meshgrid(np.arange(np.ceil((east - west) / width)), np.arange(np.ceil((north - south) / step)))
    a = west + (ix.ravel() + 0.5 * (iy.ravel() % 2)) * width
    b = south + iy.ravel() * step
    whole = shapely.contains(roof.shape, shapely.box(a + 0.002, b + 0.002, a + width - 0.002, b + step - 0.002))
    x, y = a[whole], b[whole]
    n = len(x)
    if not n:
        return
    shift = mesh.random.uniform(-0.004, 0.004, n)
    x0, x1 = x + 0.001, x + width - 0.001
    foot, top = y + shift, y + step + 0.009
    lip = mesh.random.uniform(0.020, 0.028, n)

    def row(u, v, depth):
        return roof.at(np.stack([u, v], 1)) + np.broadcast_to(depth, n)[:, None] * roof.n

    left, right = row(x0, foot, lip), row(x1, foot, lip)
    back_l, back_r = row(x0, top, 0.008), row(x1, top, 0.008)
    low_l, low_r = row(x0, foot, 0.006), row(x1, foot, 0.006)
    top_face = np.stack([left, right, back_r, back_l], 1)
    edge = np.stack([low_l, low_r, right, left], 1)
    shade = np.exp(mesh.random.normal(0, 0.12, (n, 1))) * look.tint
    uv = np.stack([(top_face - roof.origin) @ roof.u - west, (top_face - roof.origin) @ roof.v - south], 2) / [across, up]
    mesh.quads(look.skin, top_face, uv, tint=shade, moss=look.moss)
    uv[:, 2:, 1] = uv[:, 0:1, 1] + 0.016 / up
    mesh.quads(look.skin, edge, uv, tint=shade * 0.68, moss=look.moss)


def barge(mesh, p, axes, size, trim, stain):
    """Fretwork under the gable cap. Each short pendant follows the slope of the verge."""
    pitch = 0.23
    for x in np.arange(0.06, size - pitch, pitch):
        profile = shapely.Polygon([(0, 0), (0.215, 0), (0.19, -0.068), (0.15, -0.076), (0.135, -0.13),
                                   (0.107, -0.16), (0.079, -0.13), (0.065, -0.076), (0.025, -0.068)])
        mesh.prism(trim, profile, p + axes[0] * x - axes[1] * 0.24 - axes[2] * 0.018,
                   axes[0], axes[1], 0.028, tint=stain, grime=0.36)


def edges(roof, others):
    """Outline of a roof piece: (start, end, kind). Kinds: eave, ridge, verge, hip, valley, top."""
    for part in shapely.get_parts(roof.shape):
        ring = shapely.geometry.polygon.orient(part).exterior
        line = np.array(ring.coords)[:, :2]
        for a, b in zip(line[:-1], line[1:]):
            size = np.linalg.norm(b - a)
            if size < 0.25:
                continue
            middle = roof.at((a + b) / 2)
            level = abs(b[1] - a[1]) < 0.12 * size
            kind = "eave" if level and b[0] > a[0] else "top" if level else "verge"
            for other in others:
                if other is roof or abs(other.n @ (middle - other.origin)) > 0.2:
                    continue
                if other.shape.distance(shapely.Point(other.flat(middle))) < 0.2:
                    centre = other.at(np.array(other.shape.representative_point().coords)[0])
                    convex = roof.n @ (centre - middle) < 0
                    kind = ("ridge" if level else "hip") if convex else "valley"
                    break
            yield a, b, kind


def inside_out(shape, mask, line):
    """Parts of a line that lie in the shape and outside the mask, as pairs of points."""
    left = shapely.difference(shapely.intersection(shapely.LineString(line), shape), mask)
    for part in shapely.get_parts(left):
        if part.geom_type == "LineString" and part.length > 0.12:
            yield np.array(part.coords)[[0, -1]]


def roof(mesh, building, piece, look, near, foot, ground):
    """Dress one flat piece of roof."""
    flat = piece.n[1] > 0.985
    if flat:
        mesh.prism("Built_Limestone", piece.shape, piece.origin - piece.n * 0.2, piece.u, piece.v, 0.22, 1.6, moss=0.3)
        return
    near = near and look.fine
    if near and look.skin == "Built_Clay":
        clay_tiles(mesh, piece, look)
    elif near:
        courses(mesh, piece, look)
    else:
        if look.skin == "Built_Clay":
            clay_patches(mesh, piece, look, (4, 3) if near else (9, 6))
        else:
            mesh.sheet(look.skin, piece.shape, piece.origin + piece.n * 0.02, piece.u, piece.v, 1.8 if near else 4, tint=look.tint, moss=look.moss)
    boards, stain = look.boards
    under = piece.origin - piece.n * THICK
    mesh.sheet(boards, shapely.transform(piece.shape, lambda p: p * [1, -1]), under, piece.u, -piece.v, 1.4 if near else 4, tint=stain)
    for a, b, kind in edges(piece, building.roofs):
        p, q = piece.at(a), piece.at(b)
        size = np.linalg.norm(q - p)
        along = (q - p) / size
        out = unit(np.cross(along, piece.n))
        axes = np.stack([along, piece.n, out])
        if kind in ("eave", "verge", "top"):
            trim, stain_ = look.trim
            deep = 0.06 if kind == "eave" else 0.1
            mesh.box(trim, p, axes, (0, -THICK - deep, -0.03), (size, 0.0 if kind == "eave" else 0.05, 0.012), tint=stain_, grime=0.3)
            if near and kind == "verge":
                if size > 2 and trim == "Built_Beam" and building.number % 3 == 2:
                    barge(mesh, p, axes, size, trim, stain_)
                mesh.box(trim, p, axes, (0, -0.02, 0.012), (size, 0.055, 0.034), tint=stain_)
        if kind == "eave" and look.gutter:
            metal, colour = look.gutter
            level = p + unit(np.array([out[0], 0, out[2]])) * 0.085 - UP * 0.05
            if near:
                cladding.drain(mesh, along, level, size, out, foot, ground, colour)
            else:
                mesh.box(metal, level, axes, (0, -0.05, -0.05), (size, 0.05, 0.05), tint=colour)
        if kind in ("ridge", "hip") and (tuple(np.round(p, 1)) < tuple(np.round(q, 1))):
            ridge(mesh, p, q, look, near)
    if near and foot is not None:
        rafters(mesh, building, piece, look, foot)


def ridge(mesh, p, q, look, near):
    size = np.linalg.norm(q - p)
    along = (q - p) / size
    lift = np.array([0, -0.02, 0])
    if look.skin == "Built_Clay" and near:
        for k in range(int(np.ceil(size / 0.36))):
            a, b = p + along * k * 0.36, p + along * min(size, (k + 1) * 0.36 + 0.04)
            tone = tuple(np.array(look.tint) * np.exp(mesh.random.normal(0, 0.1)))
            mesh.tube("Built_Clay", [a + lift, b + lift], [0.135, 0.115], 8, tint=tone, moss=look.moss)
    elif look.skin == "Built_Clay":
        mesh.tube("Built_Clay", [p + lift, q + lift], 0.12, 5, caps=False, tint=look.tint, moss=look.moss)
    else:
        mesh.tube("Built_Metal", [p + lift, q + lift], 0.07, 6, tint=(0.3, 0.31, 0.32))


def rafters(mesh, building, piece, look, foot):
    """Rafter tails under the eaves and purlin heads under the gable, where they leave the walls."""
    if not foot.area:
        return
    n = piece.n
    # The footprint seen in the roof's own axes.
    drop = lambda p: piece.flat(np.stack([p[:, 0], (n @ piece.origin - n[0] * p[:, 0] - n[2] * p[:, 1]) / n[1], p[:, 1]], 1))
    try:
        mask = shapely.transform(foot.buffer(-0.12), drop).buffer(0)
    except shapely.errors.GEOSException:
        return
    west, south, east, north = piece.shape.bounds
    wood, stain = look.trim
    axes = np.stack([piece.v, piece.n, np.cross(piece.v, piece.n)])
    inner = piece.shape.buffer(-0.05)
    count = max(1, int((east - west) / 0.85))
    for x in west + (np.arange(count) + 0.5) * (east - west) / count:
        for a, b in inside_out(inner, mask, [(x, south), (x, north)]):
            if b[1] - a[1] < 0.25 or b[1] - a[1] > 4:
                continue
            mesh.box(wood, piece.at(a), axes, (0, -THICK - 0.15, -0.055), (b[1] - a[1], -THICK, 0.055), "+v", tint=stain)
    axes = np.stack([piece.u, UP, np.cross(piece.u, UP)])
    if mask.is_empty:
        return
    bottom, top = mask.bounds[1], min(mask.bounds[3], north)
    for y in (bottom + 0.12, (bottom + top) / 2, top - 0.16):
        for a, b in inside_out(inner, mask, [(west, y), (east, y)]):
            if b[0] - a[0] > 4:
                continue
            under = -THICK / n[1] - 0.13
            mesh.box(wood, piece.at(a), axes, (0, under - 0.24, -0.1), (b[0] - a[0], under, 0.1), tint=stain)
