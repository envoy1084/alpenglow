"""A neoprene spray deck stretched from the cockpit rim to the waist, with its tunnel up under the vest."""

import numpy as np
import skeleton as sk
from scipy.ndimage import gaussian_filter1d
from shapes import Piece, grid, noise, resample, ribbon, soften, tube

AROUND = 256


def rim(coaming):
    """The outer edge of the cockpit lip by angle: outermost place and the height of its top."""
    angle = np.arctan2(coaming[:, 0], -coaming[:, 2])
    away = np.hypot(coaming[:, 0], coaming[:, 2])
    column = np.round((angle + np.pi) / (2 * np.pi) * AROUND).astype(int) % AROUND
    reach, top = np.zeros(AROUND), np.zeros(AROUND)
    for c in range(AROUND):
        mine = np.abs((column - c + AROUND // 2) % AROUND - AROUND // 2) <= 2
        reach[c] = away[mine].max()
        top[c] = coaming[mine & (away > reach[c] - 0.03)][:, 1].max()
    reach = gaussian_filter1d(reach, 1.5, mode="wrap")
    top = gaussian_filter1d(top, 2, mode="wrap")
    turn = np.arange(AROUND) / AROUND * 2 * np.pi - np.pi
    return np.stack([np.sin(turn), np.zeros(AROUND), -np.cos(turn)], 1), reach, top


def build(coaming, trunk):
    out, reach, top = rim(coaming)
    turn = np.arange(AROUND) / AROUND * 2 * np.pi - np.pi
    foot = 0.262
    middle = np.polyval(trunk.line, foot)
    # Rings from under the lip, over it, across the deck and up the trunk.
    rings, share = [], []
    edge = [(0.0035, -0.022), (0.0055, -0.014), (0.0058, -0.006), (0.0040, 0.0018), (-0.002, 0.0042), (-0.010, 0.0045)]
    for away, up in edge:
        rings.append(out * (reach + away)[:, None] + np.c_[top * 0, top + up, top * 0])
        share.append(0.0)
    start = rings[-1]
    flare = 0.030
    waist = np.stack([np.sin(turn), np.zeros(AROUND), -np.cos(turn)], 1)
    radius = trunk.radius(turn, np.full(AROUND, foot)) - 0.004
    end = waist * (radius + flare)[:, None] + [0, foot, middle]
    span = 40
    for k in range(1, span + 1):
        v = k / span
        p = start * (1 - v) + end * v
        # Knees lift the sheet, and it hangs a little between them and at the sides.
        knees = np.exp(-(((np.abs(p[:, 0]) - 0.105) / 0.055) ** 2) - ((p[:, 2] + 0.20) / 0.13) ** 2)
        sag = 4 * v * (1 - v)
        p[:, 1] += 0.024 * knees * np.minimum(1, sag * 1.5) - 0.007 * sag * (1 - knees)
        # Stretch lines run out from the waist.
        fold = np.sin(turn * 17 + 2.5 * noise(np.c_[np.sin(turn), np.cos(turn)], 0.4, 5))
        p[:, 1] += 0.0022 * fold * np.exp(-(((v - 0.86) / 0.13) ** 2)) * noise(np.c_[np.sin(turn), np.cos(turn)], 0.5, 9)
        p[:, 1] += 0.0012 * noise(p[:, [0, 2]], 0.05, 3) * sag
        # A round corner into the tunnel.
        p[:, 1] += flare * 0.55 * np.clip((v - 0.86) / 0.14, 0, 1) ** 2
        rings.append(p)
        share.append(v**1.5)
    for k in range(1, 23):
        v = k / 22
        h = foot + flare * 0.55 + v * 0.038
        r = trunk.radius(turn, np.full(AROUND, h)) + 0.003 + flare * (1 - v) ** 6
        r += (
            0.0022
            * np.sin(h * 420 + 3 * noise(np.c_[np.sin(turn), np.cos(turn)], 0.35, 11))
            * noise(np.c_[np.sin(turn) * 2, np.cos(turn) * 2 + v], 0.5, 12)
        )
        rings.append(waist * r[:, None] + np.array([0, 1, 0]) * h + [0, 0, np.polyval(trunk.line, h)])
        share.append(1.0)
    place = np.array(rings)
    length = np.cumsum(np.r_[0, np.linalg.norm(np.diff(place, axis=0), axis=2).mean(1)])
    # The sheet lies flat from the waist outwards, so its cloth does not stretch where it drops over the rim.
    flat = np.stack([place[..., 0], place[..., 2]], -1)
    for k in range(len(edge) + span - 2, -1, -1):
        flat[k] = flat[k + 1] + out[:, [0, 2]] * np.linalg.norm(place[k + 1] - place[k], axis=1, keepdims=True)
    flat[len(edge) + span :] = np.stack(
        [np.broadcast_to(turn * 0.16, (22, AROUND)), np.broadcast_to(length[len(edge) + span :, None], (22, AROUND))], -1
    )
    seam = np.empty(place.shape[:2])
    seam[:] = np.abs(length - length[len(edge) + span - 4])[:, None]
    deck = Piece(
        "Neoprene", place.reshape(-1, 3), grid(len(rings), AROUND, True)[:, ::-1], flat.reshape(-1, 2), seam.ravel()
    )
    deck.tags["share"] = np.repeat(share, AROUND)
    lip = out * (reach + 0.0068)[:, None] + np.c_[top * 0, top - 0.016, top * 0]
    band = tube("Rubber", lip, 0.0052, closed=True, sides=10)
    band.tags["share"] = np.zeros(len(band.place))
    # The release loop at the front.
    front = AROUND // 2
    at = lip[front] + [0, 0.008, -0.002]
    loop = np.array(
        [
            [-0.020, 0.018, 0.045],
            [-0.021, 0.014, 0.010],
            [-0.021, 0.006, -0.012],
            [-0.020, 0.006, -0.024],
            [-0.012, 0.010, -0.040],
            [0.0, 0.012, -0.045],
            [0.012, 0.010, -0.040],
            [0.020, 0.006, -0.024],
            [0.021, 0.006, -0.012],
            [0.021, 0.014, 0.010],
            [0.020, 0.018, 0.045],
        ]
    )
    path = soften(resample(loop, 0.005), 12) + at
    grab = ribbon("Loop", path, np.tile([0, 1.0, 0.25], (len(path), 1)), 0.022, 0.0026, sides=6)
    grab.tags["share"] = np.zeros(len(grab.place))
    return [deck, band, grab]


def loosen(deck):
    """The sheet between the rim and the waist sags and bounces."""
    share = deck.tags["share"] ** (1 / 1.5)
    ahead = sk.step(0.30, -0.10, deck.place[:, 2])
    loose = np.clip(4 * share * (1 - share), 0, 1) * (0.35 + 0.65 * ahead)
    deck.weights *= (1 - loose)[:, None]
    deck.weights[:, sk.DECK] += loose
