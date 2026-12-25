"""Cut one of the `tops` over the sculpt, for `drape.py` to hang on the moving body.

python Art/Paddler/tailor.py FOLDER TOP    writes TOP.npz, the cloth, and TOP_runN.npz, the moving body
"""

import sys
from pathlib import Path

import numpy as np
import skeleton as sk
from figure import STANDING, Figure, axes, smoother
from hands import unit
from scipy.ndimage import gaussian_filter1d, maximum_filter1d
from scipy.spatial import cKDTree
from scipy.spatial.transform import Rotation
from skeleton import step
from stroke_poses import SEATED, blend, recorded, skeleton_in
from tops import TOPS

# Frames to put the garment on, to sit down, and to go from one stroke to the next. Then frames for each recorded one.
DRESS, SIT, CHANGE, FINER = 16, 26, 8, 2
# The strokes are shared out over this many simulations that can run side by side.
RUNS = 3
# The hand begins this far down the arm.
WRIST = sk.UPPER_LENGTH + sk.LOWER_LENGTH
# Subdivision of the sculpt that the cloth is cut from.
LEVEL = 2


def load(folder):
    seated_ = np.load(folder / "seated.npz")
    held = dict(zip("LR", seated_["held"]))
    grip = {
        "turn": {s: h[:3] for s, h in held.items()},
        "centre": {s: h[3] for s, h in held.items()},
        "seat": {s: h[4] for s, h in held.items()},
    }
    return Figure(np.load(folder / "body2.npz"), grip, seated_["joints"])


def pattern(figure, coarse, top):
    """The quads of the coarse sculpt inside the edge, with their outer corners slid onto it."""
    apart, at = cKDTree(figure.rest).query(coarse["place"])
    inside = np.where(apart < 0.004, top.reach(figure)[at], -1.0)
    quads = coarse["quads"]
    tile = np.floor(coarse["uv"].mean(1)).astype(int)
    mine = (inside[quads] > 0).any(1) & (inside[quads] > -0.03).all(1) & (tile[:, 0] <= 3)
    used, flat = np.unique(quads[mine], return_inverse=True)
    uv = coarse["uv"][mine]
    quads = flat.reshape(-1, 4)
    ends = np.stack([quads, np.roll(quads, -1, 1)], -1).reshape(-1, 2)
    ends = np.vstack([ends, ends[:, ::-1]])
    value = inside[used]
    a, b = ends.T
    crossing = (value[a] <= 0) & (value[b] > 0)
    share = np.zeros(len(used))
    toward = np.arange(len(used))
    share[a[crossing]] = value[a[crossing]] / (value[a[crossing]] - value[b[crossing]])
    toward[a[crossing]] = b[crossing]
    stray = (value <= 0) & (toward == np.arange(len(used)))
    keep = ~stray[quads].any(1)
    return at[used], toward, share, quads[keep], uv[keep]


def metric(uv, corners):
    """The sculpt's own flat pattern of each panel, drawn to scale in metres."""
    tile = np.floor(uv.mean(1)).astype(int)
    out = np.zeros_like(uv)
    for key in np.unique(tile, axis=0):
        mine = (tile == key).all(1)
        flat = uv[mine] - key
        wide = np.linalg.norm(flat - np.roll(flat, -1, 1), axis=2)
        real = np.linalg.norm(corners[mine] - np.roll(corners[mine], -1, 1), axis=2)
        out[mine] = (flat + key * 2) * (real.sum() / wide.sum())
    return out


def cut(figure, coarse, body, top):
    """The garment over `body`, with room to move, and what each of its points takes from the body."""
    ids, toward, share, quads, uv = pattern(figure, coarse, top)

    def slid(values):
        values = values[ids]
        return values + (values[toward] - values) * share.reshape(-1, *[1] * (values.ndim - 1))

    used, flat = np.unique(quads, return_inverse=True)
    remap = np.full(len(ids), -1)
    remap[used] = np.arange(len(used))
    quads = flat.reshape(-1, 4)
    soft, first = smoother(figure.quads, len(body), 40)
    base = soft(body)
    out = axes(base, figure.quads, first)[..., 2]
    room = top.room(figure)
    # The vest and the deck press the cloth flat.
    pressed = pinned(figure, np.arange(len(body)), figure.pose()).astype(float)
    room = room + (0.004 - room) * soft(pressed)
    # Smoothing sinks a limb. Never cut the cloth closer than a few millimetres to the skin.
    sunk = ((body - base) * out).sum(1)
    place = base + out * np.maximum(room, sunk + 0.003)[:, None]
    if top.bridged:
        place = tubes(figure, stretched(figure, place, body, room, top), room, top)
    taken = {"along": figure.along, "lines": top.lines(figure), "led": top.led(figure), "weights": soft(figure.weights)}
    taken = {name: slid(values)[used] for name, values in taken.items()}
    taken["uv"] = metric(uv, slid(place)[used][quads])
    return slid(place)[used], quads, ids[used], taken


def stretched(figure, place, body, room, top):
    """Pulls the cloth tight from one hill of the body to the next. Its edges stay where they were cut."""
    once, first = smoother(figure.quads, len(body), 1)
    out = axes(body, figure.quads, first)[..., 2]
    free = 0.99 * step(0.0, 0.05, top.reach(figure))[:, None]
    for _ in range(top.bridged):
        place = place + free * (once(place) - place)
        short = 0.75 * room - ((place - body) * out).sum(1)
        place = place + out * np.clip(short, 0, 0.02)[:, None]
    return place


def tubes(figure, place, room, top):
    """A sleeve is a tapered tube, sewn from one flat piece. It does not follow the muscles."""
    place, along = place.copy(), figure.along
    for sign in (-1, 1):
        mine = (along > -0.5) & (figure.rest[:, 0] * sign > 0)
        rows = np.linspace(0, along.max(), 160)
        at = np.clip(np.searchsorted(rows, along[mine]), 0, len(rows) - 1)
        p = place[mine]
        count = np.bincount(at, minlength=len(rows)).astype(float)
        line = np.stack([gaussian_filter1d(np.bincount(at, p[:, k], len(rows)), 6) for k in range(3)], 1)
        line /= gaussian_filter1d(count, 6)[:, None]
        middle = np.stack([np.interp(along[mine], rows, line[:, k]) for k in range(3)], 1)
        way = unit(np.stack([np.interp(along[mine], rows, np.gradient(line[:, k])) for k in range(3)], 1))
        off = p - middle
        off -= way * (off * way).sum(1, keepdims=True)
        far = np.linalg.norm(off, axis=1)
        wide = np.zeros(len(rows))
        np.maximum.at(wide, at, far)
        # Next to the armpit the sleeve is not round yet.
        round_ = rows > 0.17
        wide[~round_] = wide[round_][:8].mean()
        wide = np.interp(along[mine], rows, gaussian_filter1d(maximum_filter1d(wide, 9), 9))
        gathered = top.sleeve - top.cuff
        share = 0.8 * step(0.08, 0.22, along[mine]) * step(gathered - 0.01, gathered - 0.09, along[mine])
        place[mine] = p + off * (share * (np.maximum(0.94 * wide, far) / np.maximum(far, 1e-6) - 1))[:, None]
    return place


def pinned(figure, ids, body):
    """Where the vest and the spray deck hold the garment against the body."""
    p = body[ids]
    turn = np.abs(np.arctan2(p[:, 0], -(p[:, 2] - 0.115)))
    x, y = np.abs(p[:, 0]), p[:, 1]
    front = (turn * 0.15 < 0.098) & (y < 0.545) & (p[:, 2] < 0.10)
    back = (np.abs(np.pi - turn) * 0.15 < 0.115) & (y < 0.555)
    strap = (x > 0.086) & (x < 0.122) & (y > 0.5)
    return (front | back | strap | (y < 0.36)) & (figure.along[ids] < 0)


class Collider:
    """The coarse trunk and arms, as far as the garment touches them."""

    def __init__(self, figure, coarse, top):
        apart, at = cKDTree(figure.rest).query(coarse["place"])
        near = (apart < 0.004) & (figure.along[at] < min(top.sleeve + 0.11, WRIST))
        quads = coarse["quads"][near[coarse["quads"]].all(1)]
        used, flat = np.unique(quads, return_inverse=True)
        self.points, self.quads = at[used], flat.reshape(-1, 4)


def path(figure, run):
    """The arms in every frame of one simulation."""
    frames = [np.broadcast_to(standing(figure), SEATED.shape)] * DRESS
    frames += [blend(frames[0], SEATED, s) for s in np.linspace(0, 1, SIT)]
    for stroke in recorded()[run::RUNS]:
        last = frames[-1]
        frames += [blend(last, stroke[0], s) for s in np.linspace(0, 1, CHANGE + 1)[1:-1]]
        for a, b in zip(stroke, stroke[1:]):
            frames += [blend(a, b, s) for s in np.arange(FINER) / FINER]
        frames.append(stroke[-1])
    return np.array(frames)


def standing(figure):
    """The turns that bring the seated arm back to where the sculpt holds it."""
    chest = figure.bones[sk.CHEST].matrix
    chest = chest / np.linalg.norm(chest, axis=0)
    arm = SEATED[0].copy()
    for b in range(1, 6):
        m = figure.bones[sk.arm("R", b)].matrix
        u, _, v = np.linalg.svd(m)
        arm[b] = Rotation.from_matrix(chest @ (u @ v).T).as_quat()
    return arm


def main(folder, top):
    figure = load(folder)
    collider = Collider(figure, np.load(folder / "body1.npz"), top)
    coarse = np.load(folder / f"body{LEVEL}.npz")
    dressed = figure.pose(*skeleton_in(path(figure, 0)[0], figure.joints))
    place, quads, ids, taken = cut(figure, coarse, dressed, top)
    held = np.maximum(pinned(figure, ids, figure.pose()), taken.pop("led"))
    taken.update(held=held, cloth=list(top.cloth), values=list(top.cloth.values()))
    np.savez(folder / f"{top.name}.npz", place=place, quads=quads, **taken)
    for run in range(RUNS):
        arms, body, guide = path(figure, run), [], []
        for pose in arms:
            now = figure.pose(*skeleton_in(pose, figure.joints))
            local = axes(now, figure.quads, figure.first)[ids]
            if not guide:
                offset = np.einsum("nji,nj->ni", local, place - now[ids])
            # The cut garment carried along by the body leads the points that are held.
            guide.append((now[ids] + np.einsum("nij,nj->ni", local, offset)).astype(np.float32))
            body.append(now[collider.points].astype(np.float32))
        np.savez(folder / f"{top.name}_run{run}.npz", arms=arms, body=body, body_quads=collider.quads, guide=guide)
        print("Run", run, len(arms), "frames", flush=True)
    print(top.name, len(place), "points,", len(collider.points), "points to touch")


if __name__ == "__main__":
    main(Path(sys.argv[1]), TOPS[sys.argv[2]])
