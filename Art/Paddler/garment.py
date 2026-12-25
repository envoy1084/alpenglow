"""A simulated top as pieces to draw: folded hems, seams, weave and the folds of every key pose."""

import numpy as np
import skeleton as sk
import sleeves
from correctives import COUNT, Lesson
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene
from hands import unit
from portrait import corner_cut, smooth_normals
from scipy.sparse import coo_matrix, diags
from scipy.spatial import cKDTree
from shapes import Piece, grid
from skeleton import step
from tailor import CHANGE, DRESS, FINER, SIT

# Folds are what this many rounds of smoothing take out, up to about three centimetres wide.
FOLD_ROUNDS = 14


def border(quads):
    """Directed edges that only one quad has."""
    ends = np.stack([quads, np.roll(quads, -1, 1)], -1).reshape(-1, 2)
    known = set(map(tuple, ends))
    return np.array([e for e in map(tuple, ends) if e[::-1] not in known])


class Hems:
    """Turns the cloth in along its open edges, whatever pose it is in."""

    # How far in from the edge and how far under the cloth each row of the fold lies.
    ROWS = np.array([[-0.0004, 0.0007], [0.0002, 0.0014], [0.0040, 0.0017], [0.0090, 0.0017]])

    def __init__(self, quads, count):
        self.quads, self.count = quads, count
        self.edge = border(quads)
        self.rim, flat = np.unique(self.edge, return_inverse=True)
        flat = flat.reshape(-1, 2)
        n = len(self.rim)
        rows = [self.rim[flat]] + [count + n * k + flat for k in range(len(self.ROWS))]
        self.turned = np.vstack([np.stack([b[:, 0], b[:, 1], a[:, 1], a[:, 0]], 1) for a, b in zip(rows, rows[1:])])
        self.source = np.r_[np.arange(count), np.tile(self.rim, len(self.ROWS))]
        self.flat = flat
        # Which quad and which corners of it each edge belongs to.
        found = {(q[k], q[k - 3]): (i, k, k - 3) for i, q in enumerate(quads) for k in range(4)}
        self.sides = np.array([found[tuple(e)] for e in self.edge])

    def pattern(self, uv):
        """Texture corners of the cloth and its folds, which go on past the edge."""
        quad, a, b = self.sides.T
        first, second = uv[quad, a], uv[quad, b]
        ahead = second - first
        out = np.stack([ahead[:, 1], -ahead[:, 0]], 1)
        out *= np.sign((out * (first - uv[quad].mean(1))).sum(1, keepdims=True))
        out = unit(out)
        rows = [0.0, *np.cumsum([0.0009, 0.0009, 0.0038, 0.0050])]
        strips = [
            np.stack([first + out * p, second + out * p, second + out * q, first + out * q], 1)[:, ::-1]
            for p, q in zip(rows, rows[1:])
        ]
        return np.vstack([uv, *strips])

    def carried(self, place, shapes):
        """The turned edge is sewn to the cloth over it and moves as that does, or it would slip out from under it."""
        gap, near = cKDTree(place[: self.count]).query(place[self.count :], k=4)
        share = 1 / (gap + 0.0005) ** 2
        return np.einsum("nk,nk...->n...", share / share.sum(1, keepdims=True), shapes[near])

    def fold(self, place):
        normal = smooth_normals(place, self.quads)
        ahead = np.zeros((len(self.rim), 3))
        step_ = place[self.edge[:, 1]] - place[self.edge[:, 0]]
        for k in range(2):
            np.add.at(ahead, self.flat[:, k], step_)
        n = normal[self.rim]
        inward = np.cross(n, unit(ahead + 1e-12))
        rings = [place[self.rim] + inward * a - n * b for a, b in self.ROWS]
        # Where the cloth curls, straight in from the edge can be out through its face.
        tree = cKDTree(place)
        for k in (2, 3):
            for _ in range(2):
                _, near = tree.query(rings[k])
                over = ((rings[k] - place[near]) * normal[near]).sum(1) + self.ROWS[k, 1] * 0.8
                rings[k] = rings[k] - normal[near] * np.maximum(over, 0)[:, None]
        return np.vstack([place, *rings])


def linked(quads, count):
    """A matrix that gives each point the mean of its neighbours."""
    ends = np.stack([quads, np.roll(quads, -1, 1)], -1).reshape(-1, 2)
    ends = np.vstack([ends, ends[:, ::-1]])
    link = coo_matrix((np.ones(len(ends)), ends.T), (count, count)).tocsr()
    return link.multiply(1 / np.asarray(link.sum(1))).tocsr()


def opened(place, quads, link, rounds=14):
    """Rounds off folds that are pinched tighter than jersey bends, and leaves the others alone."""
    normals = smooth_normals(place, quads)
    tight = step(0.90, 0.66, ((link @ normals) * normals).sum(1))
    # The cloth on both sides of a pinch gives way with it.
    tight = np.maximum(tight, np.minimum(1, 1.6 * (link @ tight)))[:, None]
    for _ in range(rounds):
        place = place + 0.5 * tight * (link @ place - place)
    return place


def evened(place, quads, lines, link, rim, rounds=2):
    """Takes the jitter of single threads out of a simulated pose. Ribbing and stitched hems lie in smooth curves."""
    for _ in range(rounds):
        for share in (0.5, -0.52):
            place = place + share * (link @ place - place)
    place = opened(place, quads, link)
    tight = np.maximum(step(0.024, 0.010, lines[:, 0]), 0.8 * step(0.034, 0.008, lines[:, 1]))[:, None]
    # Along the rim only the rim counts, or the hole would grow.
    ring = np.zeros(len(place), bool)
    ring[rim] = True
    alone = diags(ring.astype(float)) @ link @ diags(ring.astype(float))
    alone = diags(1 / np.maximum(np.asarray(alone.sum(1)).ravel(), 1e-9)) @ alone
    mixed = diags((~ring).astype(float)) @ link + alone
    for _ in range(24):
        for share in (0.5, -0.51):
            place = place + share * tight * (mixed @ place - place)
    for _ in range(14):
        place = place + 0.5 * tight * ring[:, None] * (alone @ place - place)
    return place


def seams(lines, top):
    """Signed metres to the nearest sewn edge, negative on the collar."""
    neck, sleeve, armhole, shoulder = lines.T
    ribbed = neck - top.collar
    others = np.abs(np.stack([sleeve - top.cuff, armhole, shoulder]))
    away = np.minimum(others.min(0), np.abs(ribbed))
    return np.where(ribbed < 0, -np.minimum(away, -ribbed), away)


def kept_off(lesson, frame, shown, body, quads, link):
    """How far each point has to move out so that no skin comes through, in the seated pose."""
    _, near = cKDTree(body).query(shown)
    n = smooth_normals(body, quads)[near]
    short = 0.004 - ((shown - body[near]) * n).sum(1)
    push = n * (np.clip(short, 0, 0.03) * (np.linalg.norm(shown - body[near], axis=1) < 0.04))[:, None]
    # One point alone would stick out of the cloth, so its neighbours come along.
    for _ in range(4):
        push = 0.5 * push + 0.5 * (link @ push)
    return lesson.turned_back(frame, push)


def creased(lesson, targets, rest, link, depth):
    """What to add to the fitted shapes for folds as deep as in the simulation. Frames near one pose have their
    folds in slightly different places, so the fit averages them away. Each shape takes them from the one frame
    closest to its pose instead."""

    def broad(values):
        flat = values.reshape(len(values), -1)
        for _ in range(FOLD_ROUNDS):
            flat = 0.5 * flat + 0.5 * (link @ flat)
        return flat.reshape(values.shape)

    fitted, own = lesson.fit(targets, rest), np.empty((len(rest), COUNT, 3), np.float32)
    for mine, shares in lesson.groups:
        for key, frame in enumerate(shares.argmax(0)):
            own[mine, key] = targets[frame, mine] - rest[mine]
    return depth * (own - broad(own)) - (fitted - broad(fitted))


def build(keys, top, data, runs):
    """The garment, and its cuffs if they are of other cloth. `runs` are pairs of a simulation's input and output."""
    quads, count = data["quads"], len(data["place"])
    hems = Hems(quads, count)
    whole = np.vstack([quads, hems.turned])
    lines, weights = data["lines"][hems.source], data["weights"][hems.source]
    # A band of double cloth stands out from the rest, and its seam draws it in.
    ribbed = lines[:, 0] - top.collar
    band = 0.0012 * step(0.0005, -0.0030, ribbed) - 0.0007 * np.exp(-((ribbed / 0.0025) ** 2))
    band += 0.0006 * step(0.001, -0.001, lines[:, 1] - top.cuff)
    # The rib rides just clear of the neck.
    band += 0.0010 * step(0.012, 0.0, lines[:, 0])
    band[count:] = 0

    threads = linked(quads, count)

    def finished(place):
        p = hems.fold(evened(place.astype(float), quads, data["lines"], threads, hems.rim))
        p = p + smooth_normals(p, whole) * band[:, None]
        return p, smooth_normals(p, whole)

    first = DRESS + SIT
    place, normals = finished(runs[0][1][first - 1])
    link = linked(whole, len(place))
    frames = [(run, k) for run, (_, draped) in enumerate(runs) for k in range(first + CHANGE, len(draped), FINER)]
    lesson = Lesson(keys, weights, place, np.array([runs[r][0]["arms"][k] for r, k in frames]))
    targets, turns = (np.empty((len(frames), len(place), 3), np.float32) for _ in range(2))
    for i, (run, k) in enumerate(frames):
        p, n = finished(runs[run][1][k])
        targets[i], turns[i] = lesson.back(i, p), lesson.turned_back(i, n)
    # The collar is too stiff for folds of its own.
    free = step(top.collar - 0.009, top.collar + 0.017, lines[:, 0])[:, None, None]
    folds = free * creased(lesson, targets, place, link, top.folds)
    shapes = lesson.fit(targets, place) + folds
    error = np.sqrt(np.mean([(lesson.back(i, lesson.shown(i, shapes)) - targets[i]) ** 2 for i in range(0, len(frames), 9)]))
    print(f"{top.look} learned from {len(frames)} frames, {1000 * error:.1f} mm off on average")
    bodies = [run["body"] for run, _ in runs]
    touch = runs[0][0]["body_quads"]
    for _ in range(3):
        pushed = 0
        for i, (run, k) in enumerate(frames):
            push = kept_off(lesson, i, lesson.shown(i, shapes), bodies[run][k].astype(float), touch, link)
            targets[i] += push * 1.6
            pushed += (np.abs(push).max(1) > 0.004).mean()
        shapes = lesson.fit(targets, place) + folds
        print(f"Skin came through {100 * pushed / len(frames):.2f} % of the cloth")
    shapes[count:] = hems.carried(place, shapes)
    uv = hems.pattern(data["uv"])
    piece, ids = corner_cut(place, whole, uv, top.look)
    piece.uv[:, 1] = 1 - piece.uv[:, 1]
    piece.weights = weights[ids]
    piece.seam = seams(lines, top)[ids]
    edge = np.zeros(len(weights))
    edge[hems.rim] = 1
    piece.tags["sleeve"] = data["along"][hems.source][ids] > -0.5
    piece.tags["edge"], piece.tags["neck"], piece.tags["end"] = edge[ids], lines[ids, 0] - top.collar, lines[ids, 1]
    under = np.zeros(len(weights))
    under[count:] = np.repeat(hems.ROWS[:, 1], len(hems.rim))
    piece.tags["under"] = under[ids]
    piece.tags["grip"] = np.stack(sleeves.grip(data["along"][hems.source], under), 1)[ids]
    pose_turns = lesson.fit(turns, normals) + free * creased(lesson, turns, normals, link, top.folds)
    piece.tags.update(normals=normals[ids], poses=shapes[ids], pose_turns=pose_turns[ids])
    return piece


def cuffed(worn, top):
    """The garment without its cuffs, and the cuffs."""
    if not top.cuff_look:
        return [worn]
    cuff = worn.tags["end"][worn.triangles].mean(1) < top.cuff
    out = []
    for look, mine in ((top.look, ~cuff), (top.cuff_look, cuff)):
        ids, flat = np.unique(worn.triangles[mine], return_inverse=True)
        part = Piece(look, worn.place[ids], flat.reshape(-1, 3), worn.uv[ids], worn.seam[ids], worn.weights[ids])
        part.tags = {name: values[ids] for name, values in worn.tags.items()}
        out.append(part)
    return out


def hung(worn):
    """How loosely each point of a long sleeve hangs from the arm, and how near it is to the cuff, both 0 to 1."""
    up = np.where(worn.tags["sleeve"], worn.tags["end"], 1.0)
    # Tight where the cuff gathers it and over the bent elbow, and loosest in between, under the arm.
    lower = step(0.055, 0.120, up) * step(0.262, 0.185, up)
    upper = 0.6 * step(0.300, 0.360, up) * step(0.470, 0.400, up)
    below = step(0.5, -0.8, worn.tags["normals"][:, 1])
    return np.stack([(lower + upper) * (0.25 + 0.75 * below), np.clip(1 - up / 0.56, 0, 1) * worn.tags["sleeve"]], 1)


def tuck(worn, over, trunk):
    """Presses the garment flat where the pieces `over` it lie. There it moves with the `trunk`, as they do."""
    scene = EmbreeScene()
    for piece in over:
        TriangleMesh(scene, piece.place[piece.triangles].astype(np.float32))
    normal = worn.tags["normals"]
    start = (worn.place - normal * 0.012).astype(np.float32)
    far = np.full(len(start), 0.05, np.float32)
    covered = (scene.run(start, normal.astype(np.float32), far, query="DISTANCE") < 0.049).astype(float)
    # A sleeve only lies against the vest in this pose. Held there it would tear away from a raised arm.
    covered[worn.tags["sleeve"]] = -1
    _, spot = np.unique(np.round(worn.place, 5), axis=0, return_inverse=True)
    spot = spot.ravel()
    ends = spot[worn.triangles[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)]
    ends = np.vstack([ends, ends[:, ::-1]])
    count = np.maximum(np.bincount(ends[:, 0]), 1)
    share = firm = np.bincount(spot, covered) / np.bincount(spot)
    # The cloth rises from under the edge of what covers it.
    for _ in range(5):
        share = 0.5 * share + 0.5 * np.bincount(ends[:, 0], share[ends[:, 1]]) / count
    # A narrow strap must hold the cloth down over its whole width.
    share = np.maximum(share, firm)
    share = (step(0.25, 0.85, share)[spot] * step(0.001, 0.017, worn.tags["neck"]))[:, None]
    worn.place -= normal * 0.006 * share
    worn.weights = worn.weights * (1 - share) + trunk.weights(worn.place) * share
    worn.tags["poses"] *= 1 - share[..., None]
    worn.tags["pose_turns"] *= 1 - share[..., None]


def collar_floor(worn, look):
    """Closes the neckline, which is only seen with the head left out."""
    rim = worn.place[(worn.tags["neck"] < 0) & (worn.tags["edge"] > 0)]
    middle = rim.mean(0)
    order = np.argsort(np.arctan2(rim[:, 0] - middle[0], middle[2] - rim[:, 2]))
    rim = rim[order][:: max(1, len(rim) // 48)]
    rings = np.array([middle + (rim - middle) * share - [0, 0.008, 0] for share in (0.96, 0.5, 0.02)])
    count = len(rim)
    floor = Piece(look, rings.reshape(-1, 3), grid(3, count, True), rings.reshape(-1, 3)[:, [0, 2]].copy())
    return sk.rigid(floor, sk.NECK)
