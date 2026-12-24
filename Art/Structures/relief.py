"""Close-range masonry, planed grain and carved motifs. Heights come from the scan used by the material."""

from functools import cache

import numpy as np
import shapely
from scipy.ndimage import gaussian_filter, map_coordinates, minimum_filter

from mesh import Mesh, REACH, unit
from scans import SCANS, read
from surveyed import UP

# Grid pitch in metres along and across the grain. Range of the scan and peak height in metres.
CUTS = {
    "Built_Log": (0.039, 0.017, 111, 188, 0.008),
    "Built_NewBoard": (0.039, 0.017, 171, 231, 0.006),
    "Built_Board": (0.039, 0.017, 205, 239, 0.007),
    "Built_Rubble": (0.021, 0.021, 83, 235, 0.042),
    "Built_Ashlar": (0.021, 0.021, 42, 193, 0.035),
    "Built_Plaster": (0.041, 0.041, 184, 207, 0.004),
}


@cache
def heights(skin):
    dx, dy, low, high, height = CUTS[skin]
    image = np.asarray(read(SCANS[skin][0], "Displacement"), np.float32)
    # The normal map still carries the grain finer than the spacing of this mesh.
    sigma = min(dx, dy) * len(image) / REACH[skin][0] * 0.42
    source = gaussian_filter(image, sigma, mode="wrap")
    return 0.001 + height * np.clip((source - low) / (high - low), 0, 1)


def surface(wall, shape, origin, u, v, skin, uv=None, **look):
    if wall.detail is None or skin not in CUTS or shape.area < 0.02:
        return
    dx, dy = CUTS[skin][:2]
    for part in shapely.get_parts(shape):
        if part.area < 0.02:
            continue
        a, b, c, d = part.bounds
        x = np.linspace(a, c, int(np.ceil((c - a) / dx)) + 1)
        y = np.linspace(b, d, int(np.ceil((d - b) / dy)) + 1)
        if min(len(x), len(y)) < 3:
            continue
        grid = np.stack(np.meshgrid(x, y), 2)
        inside = shapely.intersects_xy(part, grid[..., 0], grid[..., 1])
        valid = inside[1:, 1:] & inside[:-1, 1:] & inside[1:, :-1] & inside[:-1, :-1]
        if not np.any(valid):
            continue
        q = grid.reshape(-1, 2)
        tex = q / REACH[skin] if uv is None else uv(q)
        scan = heights(skin)
        h = map_coordinates(scan, (tex[:, ::-1] * [-len(scan), len(scan)] - 0.5).T,
                            order=1, mode="grid-wrap").reshape(inside.shape)
        # Return to the continuous backing along openings and cut edges.
        h[~minimum_filter(inside, 3, mode="constant")] = 0.0006
        dv, du = np.gradient(h, y, x)
        n = unit(np.cross(u, v))
        normal = unit(n - du.reshape(-1, 1) * u - dv.reshape(-1, 1) * v)
        points = origin + q[:, :1] * u + q[:, 1:] * v + h.reshape(-1, 1) * n
        j, i = np.nonzero(valid)
        start = (j * len(x) + i)[:, None]
        faces = (start + [0, 1, len(x) + 1, 0, len(x) + 1, len(x)]).reshape(-1, 3)
        # Only glass uses the random number. Relief instead stores the height above the backing.
        wall.detail.add(skin, points, normal, tex, faces, seed=h.ravel() / 0.05, **look)


def panels(wall):
    """Split only at export. Tiles share edge vertices and normals, even across a cut stone."""
    tiles = {}
    for skin, blocks in wall.detail.blocks.items():
        for p, n, uv, faces, look in blocks:
            local = np.stack([p @ wall.u, p[:, 1]], 1)
            cell = np.floor(local[faces[:, 0]] / [7, 5]).astype(int)
            code = cell[:, 0] * 10000 + cell[:, 1]
            for key in np.unique(code):
                if key not in tiles:
                    tiles[key] = Mesh()
                take, remap = np.unique(faces[code == key], return_inverse=True)
                tiles[key].blocks.setdefault(skin, []).append((p[take], n[take], uv[take], remap.reshape(-1, 3), look[take]))
    wall.mesh.details.extend((wall.n, tile) for tile in tiles.values() if tile.count() > 90)


def rosette(mesh, centre, u, face, colour):
    """Faceted six-petal chip carving, picked out in lighter end grain."""
    angle = np.arange(6) * np.pi / 3
    spoke = np.cos(angle[:, None]) * u + np.sin(angle[:, None]) * UP
    side = np.cross(face, spoke)
    root = centre + spoke * 0.003
    crest = centre + spoke * 0.014 + face * 0.008
    tip = centre + spoke * 0.024
    for hand in (-1, 1):
        flank = centre + spoke * 0.014 + hand * 0.009 * side
        corners = np.stack([root, crest, tip, flank], 1)
        mesh.quads("Built_Beam", corners[:, ::hand], np.tile([[0, 0], [0.04, 0], [0.08, 0], [0.04, 0.02]], (6, 1, 1)),
                   tint=tuple(np.array(colour) * 1.35), grime=0.15, seed=0.21)


def sash_bead(wall, sash, back, tint):
    """The rounded glazing bead steps down from each sash to the glass."""
    rings = []
    for depth, width in ((0.057, 0.042), (0.061, 0.048), (0.057, 0.054), (0.014, 0.060)):
        shape = sash.buffer(-width, join_style="mitre")
        if shape.is_empty or shape.geom_type != "Polygon":
            return
        rim = shapely.geometry.polygon.orient(shape).exterior
        ring = np.asarray(rim.coords)
        if rings and len(ring) != len(rings[0]):
            return
        rings.append(wall.at(0, 0, back + depth) + ring[:, :1] * wall.u + ring[:, 1:] * UP)
    for outer, inner in zip(rings, rings[1:]):
        corners = np.stack([outer[:-1], outer[1:], inner[1:], inner[:-1]], 1)
        run = np.linalg.norm(np.diff(outer, axis=0), axis=1)
        uv = np.zeros((len(run), 4, 2))
        uv[:, 1:3, 0], uv[:, 2:, 1] = run[:, None], 0.012
        wall.detail.quads("Built_Paint", corners, uv, tint=tint, seed=0.25)


def revetment(mesh, corners, uv, look):
    """A bay of the sloping road wall, retaining its continuous texture across piers."""
    a, b, c, d = corners
    normal = unit(np.cross(b - a, d - a))
    rows = int(np.ceil(max(np.linalg.norm(a - d), np.linalg.norm(b - c)) / 0.021)) + 1
    cols = int(np.ceil(np.linalg.norm(a - b) / 0.021)) + 1
    x, y = np.meshgrid(np.linspace(0, 1, cols), np.linspace(0, 1, rows))
    weights = np.stack([1 - np.maximum(x, y), np.maximum(x - y, 0), np.minimum(x, y), np.maximum(y - x, 0)], -1)
    tex = weights @ uv
    scan = heights("Built_Ashlar")
    h = map_coordinates(scan, np.moveaxis(tex[..., ::-1] * [-len(scan), len(scan)] - 0.5, -1, 0),
                        order=1, mode="grid-wrap")
    h[:, [0, -1]] = 0.0005
    points = weights @ corners + h[..., None] * normal
    n = unit(np.cross(np.gradient(points, axis=1), np.gradient(points, axis=0)))
    start = np.arange(rows * cols).reshape(rows, cols)[:-1, :-1, None]
    faces = start + [0, 1, cols + 1, 0, cols + 1, cols]
    tile = Mesh()
    tile.add("Built_Ashlar", points.reshape(-1, 3), n.reshape(-1, 3), tex.reshape(-1, 2), faces.reshape(-1, 3),
             seed=h.ravel() / 0.05, **look)
    mesh.details.append((normal, tile))
