"""Cut a loose paddling shirt over the sculpt, for `drape.py` to hang on the moving body.

python Art/Paddler/shirt.py FOLDER    writes shirt.npz: the cloth, the body in every frame, and when to look
"""

import sys
from pathlib import Path

import numpy as np
import skeleton as sk
from figure import STANDING, Figure, axes, smoother
from hands import unit
from key_poses import KEYS, blend, seated, skeleton_in
from scipy.spatial import cKDTree
from scipy.spatial.transform import Rotation
from skeleton import step

MOVE, REST = 22, 16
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
    taken = {"along": figure.along, "lines": lines(figure), "weights": figure.weights}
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


def guide(figure, body, place, ids):
    """The cut shirt carried along by the body, which leads the points that are held."""
    frames = []
    for now in body:
        local = axes(now.astype(float), figure.quads, figure.first)[ids]
        if not frames:
            offset = np.einsum("nji,nj->ni", local, place - now[ids])
        frames.append(now[ids] + np.einsum("nij,nj->ni", local, offset))
    return np.array(frames, np.float32)


def standing(figure):
    """The turns that bring the seated arm back to where the sculpt holds it."""
    chest = figure.bones[sk.CHEST].matrix
    chest = chest / np.linalg.norm(chest, axis=0)
    arm = seated()
    for b in range(1, 6):
        m = figure.bones[sk.arm("R", b)].matrix
        u, _, v = np.linalg.svd(m)
        arm[b] = Rotation.from_matrix(chest @ (u @ v).T).as_quat()
    return arm


def main(folder):
    figure = load(folder)
    arms = [standing(figure), seated(), *KEYS]
    path, marks = [], []
    for k, arm in enumerate(arms):
        if k:
            path += [blend(arms[k - 1], arm, s) for s in np.linspace(0, 1, MOVE + 1)[1:]]
        path += [arm] * REST
        marks.append(len(path))
    body = np.array([figure.pose(*skeleton_in(arm, figure.joints)) for arm in path], np.float32)
    coarse = np.load(folder / f"body{LEVEL}.npz")
    place, quads, ids, taken = cut(figure, coarse, body[0].astype(float))
    np.savez(
        folder / "shirt.npz",
        place=place,
        quads=quads,
        **taken,
        held=pinned(figure, ids, figure.pose()).astype(np.float32),
        guide=guide(figure, body, place, ids),
        body=body,
        body_quads=figure.quads,
        marks=marks,
    )
    print("Shirt", len(place), "points,", len(path), "frames, keys settle at", marks)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
