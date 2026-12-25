"""Fine hair on the outside of the forearms: painted into the skin, and as cards that catch the light at its edge."""

import numpy as np
from drawn_hair import drawn
from hands import unit
from portrait import smooth_normals
from scipy.spatial import cKDTree
from skeleton import step
from strands import scatter, strands


def thickness(place, normal, along):
    """How dense it grows, 0 to 1, at points of the resting body: most along the edge of the ulna, none inside the arm."""
    outside = step(-0.35, 0.65, np.sign(place[..., 0]) * normal[..., 0] + 0.35 * normal[..., 2])
    length = step(0.22, 0.36, along) * step(0.565, 0.500, along)
    # It thins out over the back of the hand and ends before the knuckles.
    length = np.maximum(length, 0.30 * step(0.48, 0.52, along) * step(0.655, 0.600, along))
    return outside * (length + 0.10 * step(0.12, 0.20, along) * step(0.36, 0.26, along))


def axes(place, along, reach=(0.30, 0.44)):
    """Which way each arm runs towards the hand, for the left and the right side."""
    out = []
    for sign in (-1, 1):
        mine = place[:, 0] * sign > 0
        ends = [place[mine & (np.abs(along - at) < 0.01)].mean(0) for at in reach]
        out.append(unit(ends[1] - ends[0]))
    return np.array(out)


def combed(place, normal, axes_):
    """Hair lies towards the hand and turns over the edge of the ulna to the back of the arm."""
    ahead = axes_[(place[:, 0] > 0).astype(int)]
    side = np.sign(place[:, :1])
    return ahead + 0.55 * side * np.cross(normal, ahead)


def painted(figure, place, normal, along, rng):
    """Coverage of hairs over the texture of the arms. `place` and the others are images of the resting body."""
    axes_ = axes(figure.rest, figure.along)
    share = thickness(place, normal, along)
    # `drawn` asks for directions by place, so look the normal up again.
    flat, tree = normal.reshape(-1, 3)[::7], cKDTree(place.reshape(-1, 3)[::7])

    def flow(root):
        return combed(root, flat[tree.query(root)[1]], axes_)

    return drawn(place, share, 5200, flow, lambda root: np.full(len(root), 0.0105), rng, 0.9)


def cards(figure, arm, rng):
    """Hairs that ride on the piece `arm` of the seated body."""
    rest = figure.rest[cKDTree(figure.pose()).query(arm.place)[1]]
    row = cKDTree(figure.rest).query(rest)[1]
    along, normal = figure.along[row], arm.tags["normals"]
    share = thickness(rest, smooth_normals(figure.rest, figure.quads)[row], along)
    grows = share[arm.triangles].mean(1) > 0.15
    root, facing = scatter(arm.place, normal, arm.triangles[grows], 3600, rng)
    near = cKDTree(arm.place).query(root)[1]
    keep = rng.random(len(root)) < share[near]
    root, facing, near = root[keep], facing[keep], near[keep]
    flow = combed(root, facing, axes(arm.place, along)) + rng.normal(0, 0.30, root.shape)
    length = rng.uniform(0.006, 0.014, len(root))
    width = rng.uniform(0.00006, 0.00010, len(root))
    piece = strands("ArmHair", root, facing, flow, length, width, rng, curl=0.6, lift=0.34, steps=3)
    row = cKDTree(root).query(piece.tags.pop("roots"))[1]
    piece.weights = arm.weights[near][row]
    piece.tags["poses"], piece.tags["pose_turns"] = arm.tags["poses"][near][row], arm.tags["pose_turns"][near][row]
    return piece

