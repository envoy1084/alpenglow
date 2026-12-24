"""The bare arms: the sculpt from under the sleeve to the wrist, grown together with the closed hands of `body.py`."""

import numpy as np
import skeleton as sk
from correctives import residual
from hands import unit
from key_poses import KEYS, skeleton_in
from portrait import corner_cut, smooth_normals
from scipy.spatial import cKDTree
from skeleton import step

# The arm starts this far down from the shoulder, where no sleeve rides up to.
START = 0.012
# Tiles of the sculpt's texture: hands, and arms.
HAND, ARM = 2, 3


def layout(quads, uv, tile, column):
    """Texture corners of one kind of tile, each side in its own half."""
    mine = (tile[:, 0] == column) & (tile[:, 1] % 2 == 0)
    spot = (uv[mine] - tile[mine][:, None]) * 0.98 + 0.01
    spot[..., 0] = (spot[..., 0] + (tile[mine][:, 1:] == 2)) / 2
    return quads[mine], spot


def shoulder(figure, sleeve, spot):
    """The rest of the skin under a sleeve belongs to the trunk's texture. It borrows the nearest paint of the arm."""
    top = (figure.along[figure.quads] > START).all(1) & (figure.tile[:, 1] % 2 == 1)
    quads = figure.quads[top]
    ids, first = np.unique(sleeve, return_index=True)
    near = cKDTree(figure.rest[ids]).query(figure.rest[quads].mean(1))[1]
    return quads, np.repeat(spot.reshape(-1, 2)[first][near][:, None], 4, 1)


def grown(figure, seated):
    """The seated places and weights of the whole arm, with the closed hand from `body.py` at its end."""
    place, weights = figure.pose(), figure.weights.copy()
    spot = np.searchsorted(figure.ids, seated["ids"])
    assert (figure.ids[spot] == seated["ids"]).all()
    joints = figure.joints
    share = np.zeros(len(spot))
    for side, sign in zip("LR", (-1, 1)):
        wrist, elbow = joints[sk.arm(side, sk.HAND)], joints[sk.arm(side, sk.ELBOW)]
        mine = seated["place"][:, 0] * sign > 0
        share[mine] = step(-0.004, 0.030, (seated["place"][mine] - wrist) @ unit(wrist - elbow))
    share = share[:, None]
    place[spot] = place[spot] * (1 - share) + seated["place"] * share
    weights[spot] = weights[spot] * (1 - share) + seated["weights"] * share
    return place, weights, spot, share


def build(figure, seated):
    """The hands and the arms as two looks that share their edge."""
    place, weights, spot, share = grown(figure, seated)
    still = figure.pose()
    normals = smooth_normals(place, figure.quads)
    posed, turned = [], []
    for arm in KEYS:
        turns, places = skeleton_in(arm, figure.joints)
        p = figure.pose(turns, places)
        posed.append(p)
        turned.append(smooth_normals(p, figure.quads))
    moves, turns = residual(figure.weights, figure.joints, still, smooth_normals(still, figure.quads), posed, turned)
    # The closed hand is stiff.
    moves[spot] *= 1 - share[..., None]
    turns[spot] *= 1 - share[..., None]
    # What the sleeve covers lies a little deeper, so that no fold of the shirt can touch it.
    place = place - normals * (0.006 * step(0.150, 0.095, figure.along))[:, None]
    pieces = []
    for look, column in (("Hands", HAND), ("Arms", ARM)):
        quads, uv = layout(figure.quads, figure.uv, figure.tile, column)
        if column == ARM:
            quads, uv = map(np.vstack, zip((quads, uv), shoulder(figure, quads, uv)))
        piece, ids = corner_cut(place, quads, uv, look)
        piece.weights = weights[ids]
        piece.tags.update(normals=normals[ids], poses=moves[ids], pose_turns=turns[ids])
        pieces.append(piece)
    return pieces
