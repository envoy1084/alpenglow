"""Seated legs in reinforced trousers and neoprene paddling shoes."""

import numpy as np
import skeleton as sk
from hands import unit
from scipy.interpolate import PchipInterpolator
from shapes import Piece, grid, noise, ribbon


def seat():
    """The seat continues behind both hips and tucks inside the lower hem of the jacket."""
    # Height, half width, half depth and centre of the seat from the cockpit centre.
    profile = np.array(
        [
            [0.014, 0.000, 0.000, 0.131],
            [0.025, 0.129, 0.092, 0.136],
            [0.058, 0.166, 0.114, 0.129],
            [0.096, 0.172, 0.121, 0.122],
            [0.134, 0.164, 0.118, 0.124],
            [0.151, 0.148, 0.111, 0.126],
            [0.166, 0.140, 0.104, 0.127],
            [0.201, 0.132, 0.098, 0.128],
        ]
    )
    heights = np.linspace(profile[0, 0], profile[-1, 0], 48)
    a, y = np.meshgrid(np.linspace(-np.pi, np.pi, 93), heights)
    w, d, z = PchipInterpolator(profile[:, 0], profile[:, 1:], axis=0)(heights).T[..., None]
    uv = np.stack([0.131 * a, y], -1).reshape(-1, 2)
    gather = sk.step(0.06, 0.13, y) * sk.step(0.159, 0.139, y)
    fold = gather * (0.0018 * noise(uv, 0.016, 12).reshape(y.shape) + 0.0016 * np.sin(174 * y + 5 * np.cos(3 * a)))
    place = np.stack([(w + fold) * np.sin(a), y, z - (d + fold) * np.cos(a)], -1).reshape(-1, 3)
    seam = np.minimum(abs(uv[:, 0]) - 0.004, 0.136 - uv[:, 1])
    cover = Piece("Trousers", place, grid(*a.shape)[:, ::-1], uv, seam)
    cover.weights = sk.trunk_weights(place)
    return cover


def trousers(joints, side):
    hip, knee, ankle = (sk.extra(side, name) for name in ("thigh", "knee", "foot"))
    points = joints[[hip, knee, ankle]]
    v = np.linspace(-0.23, 2, 105)
    path = PchipInterpolator([0, 1, 2], points)(v)
    direction = unit(np.gradient(path, axis=0))
    across = unit(np.cross(direction, [0, 1, 0]))
    up = np.cross(across, direction)
    a = np.linspace(-np.pi, np.pi, 57)
    radius = PchipInterpolator(
        [-0.23, -0.18, -0.06, 0.19, 0.73, 1, 1.28, 1.79, 2],
        [0.008, 0.053, 0.086, 0.088, 0.065, 0.056, 0.059, 0.038, 0.035],
    )(v)
    uv = np.stack(np.broadcast_arrays(a * 0.060, 0.448 * v[:, None]), -1).reshape(-1, 2)
    u, t = uv.T
    gather = np.exp(-(((t - 0.46) / 0.085) ** 2)) + np.exp(-(((t - 0.82) / 0.046) ** 2))
    radius = radius[:, None] + (0.0017 * noise(uv, 0.02, 3) + 0.003 * gather * np.sin(197 * t + 35 * u)).reshape(
        len(v), -1
    )
    radial = across[:, None] * np.cos(a)[:, None] + 0.89 * up[:, None] * np.sin(a)[:, None]
    place = path[:, None] + radial * radius[..., None]
    seam = np.maximum(abs(t - 0.448) - 0.085, abs(u - 0.094) - 0.071)
    leg = Piece("Trousers", place.reshape(-1, 3), grid(len(v), len(a))[:, ::-1], uv, seam)
    leg.weights = sk.weights(len(uv))
    bend, foot = sk.step(0.38, 0.51, t), sk.step(0.80, 0.90, t)
    leg.weights[:, hip], leg.weights[:, knee], leg.weights[:, ankle] = 1 - bend, bend - foot, foot
    return leg


def shoe(joints, side):
    bone = sk.extra(side, "foot")
    # Heel to toe, width, depth, rise above the sole.
    sections = np.array(
        [
            [-0.046, 0.004, 0.005, 0.026],
            [-0.036, 0.031, 0.057, 0.044],
            [0.006, 0.042, 0.098, 0.050],
            [0.055, 0.042, 0.092, 0.046],
            [0.116, 0.045, 0.073, 0.036],
            [0.158, 0.051, 0.060, 0.030],
            [0.192, 0.047, 0.052, 0.026],
            [0.212, 0.037, 0.043, 0.023],
            [0.224, 0.002, 0.005, 0.019],
        ]
    )
    t = np.linspace(-0.046, 0.224, 54)
    w, d, h = PchipInterpolator(sections[:, 0], sections[:, 1:])(t).T[..., None]
    a = np.arange(48) * 2 * np.pi / 48
    toe = unit(np.array([0, 0.72, -0.69]))
    sole = np.cross([1.0, 0, 0], toe)
    heel = joints[bone] - sole * 0.064

    def arc(x):
        return np.sign(x) * np.abs(x) ** 0.64

    depth = h + d * arc(np.sin(a)) / 2
    depth += 0.002 * np.sin(t[:, None] * 330) * sk.step(0.01, 0, depth)
    path = heel + np.outer(t, toe)
    place = path[:, None] + depth[..., None] * sole + (w * arc(np.cos(a)))[..., None] * [1.0, 0, 0]
    uv = np.stack(np.broadcast_arrays(a * 0.038, t[:, None]), -1)
    boot = Piece(
        "Shoe", place.reshape(-1, 3), grid(len(t), len(a), True)[:, ::-1], uv.reshape(-1, 2), depth.ravel() - 0.013
    )
    caps = []
    for row in (0, len(t) - 1):
        ring = np.arange(len(a)) + row * len(a)
        triangles = np.array([[ring[0], ring[k], ring[k + 1]] for k in range(1, len(a) - 1)])
        if row != 0:
            triangles = triangles[:, ::-1]
        caps.append(triangles)
    boot.triangles = np.vstack([boot.triangles, *caps])
    pieces = [boot]
    for row in [18, 24]:
        normal = unit(place[row, :24] - place[row].mean(0))
        pieces.append(ribbon("Shoe", place[row, :24] + normal * 0.001, normal, 0.013, 0.0025))
    return [sk.rigid(p, bone) for p in pieces]
