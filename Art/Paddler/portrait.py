"""Cut the visage into the pieces the game draws: skin, eyes, tears, teeth, lashes, brows, stubble and hair.

Pieces that move with the face carry their shapes in `tags["shapes"]`, one row of offsets for each entry of `visage.SHAPES`.
"""

import numpy as np
import skeleton as sk
import visage as vs
from cap import Skull, cap, cap_line
from glasses import glasses
from hands import unit
from scipy.interpolate import LinearNDInterpolator
from scipy.spatial import cKDTree
from shapes import Piece, grid, noise
from skeleton import step
from strands import cards, scatter, strands

# Eyes in the shader are drawn for a ball of this radius.
DRAWN_BALL = 0.01205


def corner_cut(place, quads, uv, look):
    """One point for each place and texture corner."""
    keys = np.concatenate([quads.reshape(-1, 1), np.round(uv.reshape(-1, 2) * 65535)], 1).astype(int)
    unique, first, inverse = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    f, ids = inverse.reshape(-1, 4), unique[:, 0]
    coords = uv.reshape(-1, 2)[first]
    triangles = np.vstack([f[:, [0, 1, 2]], f[:, [0, 2, 3]]])
    return Piece(look, place[ids], triangles, np.stack([coords[:, 0], 1 - coords[:, 1]], 1)), ids


def smooth_normals(place, quads):
    a, b, c, d = (place[quads[:, k]] for k in range(4))
    face = np.cross(c - a, d - b)
    out = np.zeros_like(place)
    for k in range(4):
        np.add.at(out, quads[:, k], face)
    return unit(out + 1e-14)


def moved(place, shapes, quads):
    """How each shape turns the normals."""
    still = smooth_normals(place, quads)
    return still, np.stack([smooth_normals(place + shapes[:, k], quads) - still for k in range(shapes.shape[1])], 1)


class Collar:
    """Leads the neck of the model into the shirt: flat against the body that wears it, and moving with it."""

    def __init__(self, figure, inside):
        self.place, self.weights = figure.pose() - sk.LIFT, figure.weights
        self.normals = smooth_normals(self.place, figure.quads)
        self.inside, self.tree = inside, cKDTree(self.place)

    def near(self, place):
        apart, at = self.tree.query(place)
        return at, np.where(apart < 0.04, self.inside[at], -1.0)

    def fit(self, place):
        at, inside = self.near(place)
        n = self.normals[at]
        above = ((place - self.place[at]) * n).sum(1, keepdims=True)
        return place - n * (above + 0.003) * (step(-0.045, 0.002, inside) * step(0.662, 0.625, place[:, 1]))[:, None]

    def lay(self, place):
        """Onto the body, as deep as `fit` leaves the neck."""
        at = self.tree.query(place)[1]
        n = self.normals[at]
        return place - n * (((place - self.place[at]) * n).sum(1, keepdims=True) + 0.003)

    def follow(self, place):
        at, inside = self.near(place)
        share = step(-0.040, 0.004, inside)[:, None]
        return follow_neck(place) * (1 - share) + self.weights[at] * share


def continued(place, shapes, quads, uv, collar, rows=5, pace=0.010):
    """The model ends just inside the neckline. Its open edge goes on along the body, so a loose collar shows skin."""
    sides = np.stack([quads, np.roll(quads, -1, 1)], -1).reshape(-1, 2)
    keys = np.sort(sides, 1) @ [len(place), 1]
    _, first, uses = np.unique(keys, return_index=True, return_counts=True)
    mine = first[uses == 1]
    edge, source = sides[mine], mine // 4
    inside = collar.near(place)[1]
    chosen = ((inside[edge] > 0) & (inside[edge] < 0.045)).all(1)
    edge, source, corner = edge[chosen], source[chosen], mine[chosen] % 4
    rim, flat = np.unique(edge, return_inverse=True)
    flat = flat.reshape(-1, 2)
    ahead, middle = place[edge[:, 1]] - place[edge[:, 0]], np.zeros((len(rim), 3))
    out = unit(np.cross(ahead, smooth_normals(place, quads)[edge].mean(1)))
    for k in range(2):
        np.add.at(middle, flat[:, k], out)
    out, ring, ids = unit(middle), place[rim], [edge]
    points, strips = [place], []
    for k in range(rows):
        ring = collar.lay(ring + out * pace)
        points.append(ring)
        ids.append(len(place) + k * len(rim) + flat)
    for a, b in zip(ids, ids[1:]):
        strips.append(np.stack([a[:, 1], a[:, 0], b[:, 0], b[:, 1]], 1))
    first, second = uv[source, corner], uv[source, (corner + 1) % 4]
    strip = np.tile(np.stack([second, first, first, second], 1), (rows, 1, 1))
    return (
        np.vstack(points),
        np.vstack([shapes, np.tile(shapes[rim] * 0, (rows, 1, 1))]),
        np.vstack([quads, *strips]),
        np.vstack([uv, strip]),
        np.r_[np.arange(len(quads)), np.tile(source, rows)],
    )


def skin(visage, collar):
    place, shapes, quads, uv = visage.part((0, vs.BACK[1]))
    count = 4 * (vs.FACE[1] - vs.FACE[0])
    fitted, shapes, quads, uv, source = continued(collar.fit(place), shapes, quads, uv, collar)
    normals, turns = moved(fitted, shapes, quads)
    middle = fitted[quads].mean(1)
    kept = (collar.near(fitted)[1][quads] < 0.038).any(1) & (middle[:, 1] < cap_line(middle[:, 2]) + 0.03)
    pieces = []
    for look, mine, shift in (("Face", source < count, 0), ("Scalp", source >= count, 1)):
        rows = mine & kept
        piece, ids = corner_cut(fitted, quads[rows], uv[rows] - [shift, 0], look)
        piece.tags["normals"] = normals[ids]
        piece.tags["shapes"], piece.tags["turns"] = shapes[ids], turns[ids]
        piece.weights = collar.follow(piece.place)
        pieces.append(piece)
    return pieces


def follow_neck(place):
    """The skull is stiff. Only the neck below the jaw and the nape bends."""
    low = np.interp(place[:, 2], [-0.02, 0.08], [0.640, 0.700])
    share = step(low, low + 0.045, place[:, 1])
    out = sk.weights(len(place))
    out[:, sk.NECK], out[:, sk.HEAD] = 1 - share, share
    return out


def rigid(piece):
    return sk.rigid(piece, sk.HEAD)


def inner_parts(visage):
    """Teeth and the film of tears along each lid."""
    pieces = []
    for look, span, rounds in (("Teeth", vs.TEETH, 0), ("Gums", (14034, 17006), 0), ("Tear", vs.TEARS, 1)):
        place, shapes, quads, uv = visage.part(span, rounds)
        piece, ids = corner_cut(place, quads, uv % 1, look)
        normals, turns = moved(place, shapes, quads)
        piece.tags.update(normals=normals[ids], shapes=shapes[ids], turns=turns[ids])
        pieces.append(rigid(piece))
    return pieces


def eyeballs(visage):
    """Spheres whose UV is the angle from the line of sight, so the shader can draw the iris."""
    pieces = []
    for k, (middle, radius) in enumerate(visage.balls):
        rows, columns = 48, 64
        polar = np.linspace(0, 1, rows)[:, None] ** 1.3 * 2.1
        turn = np.arange(columns) / columns * 2 * np.pi
        d = np.stack([np.sin(polar) * np.cos(turn), np.sin(polar) * np.sin(turn), -np.cos(polar) * np.ones(columns)], -1)
        scale = radius / DRAWN_BALL
        cornea = 0.0019 * np.clip(1 - (polar * scale / 0.56) ** 2, 0, 1) ** 1.15
        uv = np.stack([polar * np.cos(turn), polar * np.sin(turn)], -1) * scale
        place = middle + d * (radius + cornea[..., None])
        ball = Piece("Eye", place.reshape(-1, 3), grid(rows, columns, True), uv.reshape(-1, 2))
        pieces.append(sk.rigid(ball, sk.EYE + k))
    return pieces


def lashes(visage, rng):
    """Single hairs along the lash strips of the model, clumped a little at their tips."""
    paths, shapes = [], []
    span = vs.LASHES
    place, moved, quads, uv = visage.part(span, 0)
    each = (span[1] - span[0]) // 12
    for strip in range(12):
        q, t = quads[strip * each : (strip + 1) * each], uv[strip * each : (strip + 1) * each]
        ids, spot = np.unique(q, return_index=True)
        corner = t.reshape(-1, 2)[spot]
        low, high = corner.min(0), corner.max(0)
        corner = (corner - low) / (high - low)
        find = LinearNDInterpolator(corner, np.c_[place[ids], moved[ids].reshape(len(ids), -1)], fill_value=np.nan)
        upper = strip % 6 < 3
        count, reach = (96, 0.98) if upper else (46, 0.62)
        root = np.sort(rng.uniform(0.012, 0.988, count))
        clump = np.round(root * 30) / 30
        tip = root + (clump - root) * 0.55 + rng.normal(0, 0.006, count)
        length = reach * rng.uniform(0.72, 1.0, count)
        steps = np.linspace(0, 1, 5)
        across = root + (np.clip(tip, 0.004, 0.996) - root) * steps[:, None] ** 1.6
        found = find(across.ravel(), 0.998 - np.outer(steps, length).ravel() * 0.99).reshape(5, count, -1)
        good = np.isfinite(found).all((0, 2))
        paths.append(found[:, good, :3])
        shapes.append(found[:, good, 3:])
    path, moves = np.concatenate(paths, 1), np.concatenate(shapes, 1)
    piece = cards("Lashes", path, np.array([0, 0, -1.0]), np.full(path.shape[1], 0.00034), rng)
    piece.tags["shapes"] = np.repeat(moves.transpose(1, 0, 2), 2, 1).reshape(len(piece.place), -1, 3)
    piece.tags["turns"] = np.zeros_like(piece.tags["shapes"])
    return rigid(piece)


def ride(piece, face):
    """Hairs move with the skin at their roots."""
    points = piece.tags.pop("roots")
    near = cKDTree(face.place).query(points)[1]
    piece.tags["shapes"], piece.tags["turns"] = face.tags["shapes"][near], face.tags["turns"][near]
    piece.weights = face.weights[near]
    return piece


def brow_offset(p, marks):
    """Where a point lies across its brow: 0 on the line, 1 and -1 at the edges."""
    a, b = marks[17:22], marks[22:27][::-1]
    x = np.abs(p[..., 0])
    line = (np.interp(x, np.abs(a[::-1, 0]), a[::-1, 1]) + np.interp(x, np.abs(b[::-1, 0]), b[::-1, 1])) / 2 - 0.0024
    inner, outer = 0.0105, 0.0605
    wide = np.interp(x, [inner, 0.015, 0.034, 0.048, outer], [0.0026, 0.0050, 0.0044, 0.0030, 0.0006])
    return (p[..., 1] - line) / wide, step(inner - 0.001, inner + 0.004, x) * step(outer, outer - 0.004, x)


def brows(face, marks, rng):
    middle = face.place[face.triangles].mean(1)
    off, along = brow_offset(middle, marks)
    near = (np.abs(off) < 1.6) & (np.abs(middle[:, 0]) < 0.064) & (middle[:, 2] < 0.0)
    root, normal = scatter(face.place, face.tags["normals"], face.triangles[near], 12500, rng)
    off, along = brow_offset(root, marks)
    keep = (np.abs(off) < 1) & (rng.random(len(root)) < along * (1.0 - 0.9 * np.abs(off) ** 1.3))
    root, normal, off = root[keep], normal[keep], off[keep]
    x, side = np.abs(root[:, 0]), np.sign(root[:, 0])
    # Upright at the inner end, then combed out, the upper hairs down and the lower ones up.
    up = np.interp(x, [0.010, 0.018, 0.036, 0.058], [2.4, 0.85, 0.15, -0.35]) - off * 0.55
    flow = np.stack([side, up, 0 * up], 1) + rng.normal(0, 0.13, root.shape)
    length = rng.uniform(0.0050, 0.0095, len(root)) * np.interp(x, [0.010, 0.02, 0.058], [0.75, 1, 0.8])
    return strands("Brows", root, normal, flow, length, rng.uniform(0.00009, 0.00015, len(root)), rng, lift=0.16)


def beard_share(p, marks):
    """How thick a beard would grow here, 0 to 1. Also used to paint the shadow of the shaved hair."""
    x, y, z = np.abs(p[..., 0]), p[..., 1], p[..., 2]
    mouth, chin, nose = marks[[48, 54], 1].mean(), marks[8, 1], marks[33, 1]
    lip_top, lip_low = marks[51, 1], marks[57, 1]
    cheek = np.interp(x, [0.0, 0.030, 0.050, 0.070], [mouth - 0.002, mouth + 0.004, mouth + 0.016, mouth + 0.048])
    jaw = step(cheek + 0.007, cheek - 0.007, y) * step(chin - 0.036, chin - 0.018, y) * step(0.056, 0.034, z)
    top = nose - 0.0025 - 0.20 * np.maximum(x - 0.006, 0)
    lip = step(top + 0.002, top - 0.003, y) * step(lip_top - 0.001, lip_top + 0.002, y) * step(0.036, 0.024, x)
    lips = step(0.030, 0.026, x) * step(lip_low - 0.002, lip_low + 0.001, y) * step(lip_top + 0.001, lip_top - 0.001, y)
    bare = np.exp(-((x / 0.017) ** 4) - ((y - lip_low + 0.0035) / 0.0032) ** 4) * 0.55
    front = step(0.03, 0.0, z)
    return np.clip(np.maximum(jaw * (1 - bare), lip * front), 0, 1) * (1 - lips * front)


def beard(face, marks, rng):
    share = beard_share(face.place[face.triangles].mean(1), marks)
    root, normal = scatter(face.place, face.tags["normals"], face.triangles[share > 0.05], 30000, rng)
    patchy = 0.8 + 0.3 * noise(root, 0.010, 83)
    keep = rng.random(len(root)) < beard_share(root, marks) * patchy
    root, normal = root[keep], normal[keep]
    flow = np.stack([root[:, 0] * 8, np.full(len(root), -1.0), np.full(len(root), 0.5)], 1)
    flow += rng.normal(0, 0.35, flow.shape)
    length = rng.uniform(0.0010, 0.0026, len(root))
    return strands("Beard", root, normal, flow, length, rng.uniform(0.00008, 0.00013, len(root)), rng, lift=0.6, steps=1)


def ear_middle(visage):
    """Height and depth of the middle of an ear."""
    p = visage.place[: vs.TEETH[0]]
    shell = p[(np.abs(p[:, 0]) > 0.0815) & (p[:, 1] > 0.73)]
    return shell[:, 1:].mean(0)


def scalp(p, ear):
    """How thick the hair of the head grows here, 0 to 1."""
    x, y, z = np.abs(p[..., 0]), p[..., 1] - ear[0], p[..., 2] - ear[1]
    # The shell of the ear and the skin it covers stay bare.
    tilt = z + 0.25 * y
    shell = np.exp(-((tilt / 0.019) ** 4) - (y / 0.037) ** 4) * step(0.060, 0.068, x)
    front = np.interp(y, [-0.030, -0.005, 0.012, 0.026, 0.045, 0.065], [-0.022, -0.030, -0.038, -0.054, -0.074, -0.080])
    ragged = 0.0030 * noise(p.reshape(-1, 3), 0.004, 71).reshape(x.shape)
    side = step(front - 0.004, front + 0.012, z + ragged) * step(-0.014, 0.012, y + ragged)
    nape = step(-0.058, -0.022, y + ragged) * step(0.008, 0.022, z)
    return np.maximum(np.where(z < 0.016, side, 0), nape) * (1 - np.clip(shell * 1.5, 0, 1))


def hair(pieces, ear, rng):
    cards_ = []
    for piece in pieces:
        middle = piece.place[piece.triangles].mean(1)
        grows = (scalp(middle, ear) > 0.1) & (middle[:, 1] < cap_line(middle[:, 2]) + 0.012)
        root, normal = scatter(piece.place, piece.tags["normals"], piece.triangles[grows], 46000, rng)
        thick = scalp(root, ear)
        keep = rng.random(len(root)) < thick
        root, normal, thick = root[keep], normal[keep], thick[keep]
        high = np.clip((root[:, 1] - ear[0] + 0.03) / 0.07, 0, 1)
        back = np.clip((root[:, 2] - ear[1]) / 0.06, 0, 1)[:, None]
        flow = np.array([0, -0.85, 0.55]) * (1 - back) + np.array([0, -1.0, 0.02]) * back
        flow = flow + rng.normal(0, 0.20, root.shape)
        length = (0.0035 + 0.0105 * high) * rng.uniform(0.7, 1.15, len(root)) * (0.45 + 0.55 * thick)
        width = rng.uniform(0.00014, 0.00030, len(root))
        cards_.append(rigid(strands("Hair", root, normal, flow, length, width, rng, lift=0.20, steps=2)))
    return cards_


def build(eyes, collar, rng):
    """Every piece above the collar, in the rig's own frame. Those that carry shapes come first."""
    visage = vs.Visage(eyes)
    face, back = skin(visage, collar)
    all_skin, all_normals = (np.vstack(a) for a in ((face.place, back.place), (face.tags["normals"], back.tags["normals"])))
    skull = Skull(all_skin)
    ear = ear_middle(visage)
    moving = [
        face,
        back,
        *inner_parts(visage),
        ride(brows(face, visage.marks, rng), face),
        ride(beard(face, visage.marks, rng), face),
        lashes(visage, rng),
    ]
    still = [*eyeballs(visage), *hair([face, back], ear, rng), *map(rigid, cap(skull)), *map(rigid, glasses(all_skin, all_normals))]
    for piece in moving + still:
        piece.place += sk.LIFT
    return moving + still, visage
