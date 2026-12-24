"""Cut a loose paddling shirt over the sculpt, for `drape.py` to hang on the moving body.

python Art/Paddler/shirt.py FOLDER    writes shirt.npz: the cloth, and the body in every frame of the strokes
"""

import sys
from pathlib import Path

import numpy as np
import skeleton as sk
from figure import STANDING, Figure, axes, smoother
from hands import unit
from scipy.spatial import cKDTree
from scipy.spatial.transform import Rotation
from skeleton import step
from stroke_poses import SEATED, blend, recorded, skeleton_in

# Frames to put the shirt on, to sit down, and to go from one stroke to the next. Then frames for each recorded one.
DRESS, SIT, CHANGE, FINER = 16, 26, 8, 2
# The strokes are shared out over this many simulations that can run side by side.
RUNS = 3
# The sleeve ends this far down the arm, and the hem this high on the standing sculpt.
SLEEVE, HEM = 0.200, 1.005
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


def neckline(p):
    """The neckline is an ellipse square to the neck, which leans forward."""
    y, z = p[:, 1] - 1.4425, p[:, 2] + 0.010
    inside = (np.hypot(p[:, 0] / 0.076, (0.476 * y + 0.879 * z) / 0.069) - 1) * 0.072
    return np.where(0.879 * y - 0.476 * z > -0.03, inside, 1.0)


def lines(figure):
    """Metres from each point of the standing sculpt to the neckline, the sleeve's end, and the seams of armhole and shoulder."""
    p = figure.rest
    side = np.abs(p[:, 0])
    shoulder = STANDING["shoulder"]
    armhole = (np.stack([side, p[:, 1]], 1) - shoulder[:2]) @ unit(np.array([-0.93, 0.36])) + 0.012
    ridge = np.where((p[:, 1] > 1.40) & (side < shoulder[0] + 0.02), p[:, 2] - 0.012 - 0.12 * (0.18 - side), 0.3)
    return np.stack([neckline(p), sleeve_end(figure), armhole, ridge], 1)


def sleeve_end(figure):
    return np.where(figure.along > -0.5, SLEEVE - figure.along, 1.0)


def reach(figure):
    """Metres inside the edge of the shirt at each point of the standing sculpt, negative outside it."""
    return np.minimum.reduce([neckline(figure.rest), sleeve_end(figure), figure.rest[:, 1] - HEM])


def pattern(figure, coarse):
    """The quads of the coarse sculpt inside the edge, with their outer corners slid onto it."""
    apart, at = cKDTree(figure.rest).query(coarse["place"])
    inside = np.where(apart < 0.004, reach(figure)[at], -1.0)
    quads = coarse["quads"]
    tile = np.floor(coarse["uv"].mean(1)).astype(int)
    body = ((tile[:, 0] == 2) & (tile[:, 1] % 2 == 0)) | (tile[:, 0] > 3)
    mine = (inside[quads] > 0).any(1) & (inside[quads] > -0.03).all(1) & ~body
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


def cut(figure, coarse, body):
    """The shirt over `body`, with the muscles smoothed away and room to move, and what each point takes from the body."""
    ids, toward, share, quads, uv = pattern(figure, coarse)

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
    along, y = figure.along, figure.rest[:, 1]
    room = 0.013 + 0.006 * step(0.02, 0.18, along) + 0.006 * step(1.30, 1.12, y) * (along < 0)
    room = np.where(y > 1.42, 0.013 - 0.008 * step(1.42, 1.48, y), room)
    # The vest and the deck press the cloth flat.
    pressed = pinned(figure, np.arange(len(body)), figure.pose()).astype(float)
    room = room + (0.004 - room) * soft(pressed)
    # Smoothing sinks a limb. Never cut the cloth closer than a few millimetres to the skin.
    sunk = ((body - base) * out).sum(1)
    place = base + out * np.maximum(room, sunk + 0.003)[:, None]
    taken = {"along": figure.along, "lines": lines(figure), "weights": soft(figure.weights)}
    taken = {name: slid(values)[used] for name, values in taken.items()}
    taken["uv"] = metric(uv, slid(place)[used][quads])
    return slid(place)[used], quads, ids[used], taken


def pinned(figure, ids, body):
    """Where the vest and the spray deck hold the shirt against the body."""
    p = body[ids]
    turn = np.abs(np.arctan2(p[:, 0], -(p[:, 2] - 0.115)))
    x, y = np.abs(p[:, 0]), p[:, 1]
    front = (turn * 0.15 < 0.098) & (y < 0.545) & (p[:, 2] < 0.10)
    back = (np.abs(np.pi - turn) * 0.15 < 0.115) & (y < 0.555)
    strap = (x > 0.086) & (x < 0.122) & (y > 0.5)
    return (front | back | strap | (y < 0.36)) & (figure.along[ids] < 0)


def held(figure, ids, along):
    """How firmly each point is led by the shirt as it was cut. Without a light pull a raised arm slides out of its
    sleeve, and the cloth never finds its way back."""
    return np.maximum(pinned(figure, ids, figure.pose()), 0.13 + 0.40 * step(-0.02, 0.06, along))


class Collider:
    """The coarse trunk and upper arms, which are all that the shirt touches."""

    def __init__(self, figure, coarse):
        apart, at = cKDTree(figure.rest).query(coarse["place"])
        near = (apart < 0.004) & (figure.along[at] < SLEEVE + 0.11)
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


def main(folder):
    figure = load(folder)
    collider = Collider(figure, np.load(folder / "body1.npz"))
    coarse = np.load(folder / f"body{LEVEL}.npz")
    dressed = figure.pose(*skeleton_in(path(figure, 0)[0], figure.joints))
    place, quads, ids, taken = cut(figure, coarse, dressed)
    np.savez(folder / "shirt.npz", place=place, quads=quads, held=held(figure, ids, taken["along"]), **taken)
    for run in range(RUNS):
        arms, body, guide = path(figure, run), [], []
        for pose in arms:
            now = figure.pose(*skeleton_in(pose, figure.joints))
            local = axes(now, figure.quads, figure.first)[ids]
            if not guide:
                offset = np.einsum("nji,nj->ni", local, place - now[ids])
            # The cut shirt carried along by the body leads the points that are held.
            guide.append((now[ids] + np.einsum("nij,nj->ni", local, offset)).astype(np.float32))
            body.append(now[collider.points].astype(np.float32))
        np.savez(folder / f"run{run}.npz", arms=arms, body=body, body_quads=collider.quads, guide=guide)
        print("Run", run, len(arms), "frames", flush=True)
    print("Shirt", len(place), "points,", len(collider.points), "points to touch")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
