"""Cut a semi-dry top around the chest and the bent arms in the bind pose."""

import numpy as np
import skeleton as sk
from hands import unit
from scipy.interpolate import PchipInterpolator
from scipy.spatial import cKDTree
from shapes import Piece, grid, noise, ribbon, tube
from skeleton import step
from skimage.measure import marching_cubes

# Height, half width, half depth, centre of a section through the dressed torso.
SECTIONS = np.array(
    [
        [0.145, 0.147, 0.110, 0.128],
        [0.260, 0.148, 0.109, 0.128],
        [0.320, 0.150, 0.112, 0.121],
        [0.415, 0.164, 0.122, 0.108],
        [0.482, 0.172, 0.128, 0.097],
        [0.527, 0.177, 0.126, 0.093],
        [0.563, 0.186, 0.116, 0.092],
        [0.598, 0.189, 0.102, 0.092],
        [0.618, 0.184, 0.091, 0.090],
        [0.638, 0.166, 0.078, 0.087],
        [0.649, 0.129, 0.070, 0.084],
        [0.657, 0.090, 0.066, 0.082],
        [0.661, 0.077, 0.062, 0.081],
    ]
)
PROFILE = PchipInterpolator(SECTIONS[:, 0], SECTIONS[:, 1:], axis=0)


class Torso:
    """The jacket and the foam use the same pattern and skin weights under the shoulder straps."""

    line = np.polyfit(SECTIONS[1:8, 0], SECTIONS[1:8, 3], 1)

    def radius(self, angle, height):
        w, d, z = np.moveaxis(PROFILE(height), -1, 0)
        # A little flatter than an ellipse across the pectorals.
        radius = ((abs(np.sin(angle)) / w) ** 2.28 + (abs(np.cos(angle)) / d) ** 2.28) ** (-1 / 2.28)
        return radius + (np.polyval(self.line, height) - z) * np.cos(angle)

    def wrap(self, flat, lift):
        angle, height = flat[:, 0] / 0.15, flat[:, 1]
        r = self.radius(angle, height) + lift
        return np.stack([np.sin(angle) * r, height, np.polyval(self.line, height) - np.cos(angle) * r], 1)

    def out(self, flat):
        angle = flat[:, 0] / 0.15
        return np.stack([np.sin(angle), np.zeros(len(flat)), -np.cos(angle)], 1)

    def weights(self, place):
        x, y, z = place.T
        weights = sk.trunk_weights(place)
        for side, sign in zip("LR", [-1, 1]):
            follows = step(0.485, 0.635, y) * step(0.055, 0.178, sign * x)
            back = step(0.075, 0.118, z)
            weights *= 1 - follows[:, None]
            weights[:, sk.arm(side, sk.CLAVICLE)] = follows * 0.55
            weights[:, sk.extra(side, "scapula")] = follows * 0.45 * back
            weights[:, sk.extra(side, "pectoral")] = follows * 0.45 * (1 - back)
        neck = step(0.599, 0.665, y) * step(0.155, 0.06, abs(x))
        weights *= 1 - neck[:, None]
        weights[:, sk.NECK] += neck
        return weights

    def cut(self, points):
        x, y, z = points.T
        z = z - np.polyval(self.line, y)
        a = np.arctan2(x, -z)
        uv = np.stack([a * 0.15, y], 1)
        offset = np.hypot(x, z) - self.radius(a, y.clip(0.145, 0.661))
        free = step(0.48, 0.578, y)
        wrinkled = noise(uv, 0.029, 31)
        tension = np.sin(169 * y + 11 * np.cos(2 * a) + 2 * wrinkled)
        offset -= -0.003 + free * (0.0019 * tension + 0.002 * wrinkled + 0.0014 * noise(uv, 0.011, 12))
        return np.maximum.reduce([offset, y - 0.659, 0.154 - y]), uv, 0.57 - y + 0.033 * np.sin(a) ** 2


def neck_seal():
    angle = np.arange(96) * 2 * np.pi / 96
    # The inner lip folds back against the nape. It is narrowest under the jaw.
    rows = np.array(
        [
            [0.610, 0.103, 0.098],
            [0.636, 0.102, 0.095],
            [0.649, 0.097, 0.087],
            [0.652, 0.099, 0.089],
            [0.655, 0.098, 0.090],
            [0.657, 0.092, 0.087],
            [0.665, 0.078, 0.075],
            [0.671, 0.076, 0.073],
            [0.673, 0.077, 0.074],
            [0.675, 0.075, 0.072],
            [0.675, 0.067, 0.061],
            [0.666, 0.052, 0.045],
            [0.642, 0.069, 0.065],
        ]
    )
    y, w, d = rows.T[..., None]
    z = 0.081 - (y - 0.645) * 0.42
    place = np.stack([w * np.sin(angle), y - 0.004 * np.cos(angle), z - d * np.cos(angle)], -1)
    uv = np.stack(np.broadcast_arrays(0.076 * angle, y), -1)
    seal = Piece(
        "Cuff",
        place.reshape(-1, 3),
        grid(len(rows), 96, True)[:, ::-1],
        uv.reshape(-1, 2),
        abs(uv[..., 1] - 0.657).ravel(),
    )
    rim = tube("Cuff", place[2], 0.0016, closed=True)
    return sk.rigid(seal, sk.NECK), sk.rigid(rim, sk.NECK)


def sleeve_weights(side, distance):
    length = sk.UPPER_LENGTH
    bones = [
        sk.arm(side, sk.SHOULDER),
        sk.arm(side, sk.UPPER),
        sk.extra(side, "biceps"),
        sk.extra(side, "olecranon"),
        sk.arm(side, sk.ELBOW),
        sk.arm(side, sk.FOREARM),
        sk.extra(side, "radius"),
        sk.extra(side, "carpal"),
    ]
    # The bisector owns a whole section of the elbow. The row cannot shrink as the hinge closes.
    knots = [0.028, 0.136, length - 0.065, length, length + 0.061, length + 0.13, length + 0.21, length + 0.262]
    weights = sk.weights(len(distance))
    for i, bone in enumerate(bones):
        before = step(knots[i - 1], knots[i], distance) if i else 1
        after = step(knots[i], knots[i + 1], distance) if i + 1 < len(bones) else 0
        weights[:, bone] = before - after
    return weights


def frames(joints, side, distance):
    shoulder, elbow, wrist = [joints[sk.arm(side, bone)] for bone in (sk.SHOULDER, sk.ELBOW, sk.HAND)]
    upper, lower = unit(elbow - shoulder), unit(wrist - elbow)
    u = distance[:, None] - sk.UPPER_LENGTH
    # Sweep the centre of each loop along a rounded elbow, keeping its normal on the tangent.
    offset = 0.070
    blend = np.clip((u + offset) / (2 * offset), 0, 1)
    along = unit(upper * (1 - blend) + lower * blend)
    centre = elbow + upper * u + (lower - upper) * (offset * blend**2 + np.maximum(0, u - offset))
    hinge = unit(np.cross(upper, lower))
    return centre, hinge, np.cross(hinge, along)


def arm_cut(points, joints, side):
    length = sk.UPPER_LENGTH
    path = np.linspace(-0.079, length + 0.23, 320)
    centre, hinge, inner = frames(joints, side, path)
    nearest = cKDTree(centre).query(points)[1]
    q = points - centre[nearest]
    along = np.cross(inner[nearest], hinge)
    d = path[nearest] + np.sum(q * along, axis=1)
    u = d - length
    elbow = np.exp(-((u / 0.092) ** 2))
    x = q @ hinge
    y = np.sum(q * inner[nearest], axis=1) / (1 - 0.085 * elbow)
    a = np.arctan2(y, x)
    uv = np.stack([a * 0.059, d], 1)
    radius = PchipInterpolator(
        [
            -0.079,
            -0.061,
            -0.034,
            0,
            0.052,
            0.152,
            0.245,
            length,
            length + 0.060,
            length + 0.130,
            length + 0.185,
            length + 0.210,
            length + 0.225,
        ],
        [0.003, 0.039, 0.060, 0.070, 0.071, 0.066, 0.058, 0.055, 0.058, 0.051, 0.046, 0.046, 0.036],
    )(d.clip(path[0], length + 0.225))
    seed = 13 if side == "R" else 57
    grain = noise(uv, 0.035, seed)
    gathered = np.exp(-(((u - 0.189) / 0.041) ** 2))
    armpit = np.exp(-(((d - 0.095) / 0.077) ** 2))
    # Folds radiate from the inside elbow. Long creases run down from the shoulder.
    inside = 0.5 + 0.5 * np.sin(a)
    wave = 146 * d + 8.6 * np.cos(a + 7 * d) + 3.3 * grain + 1.1 * np.sin(4.5 * a + 36 * d)
    wave += (0.7 if side == "R" else -0.7) * np.cos(a - 8 * d)
    pitch = np.sin(wave) - 0.35 * np.sin(wave * 2 + 0.5)
    fold = pitch * (0.0003 + 0.0036 * elbow * inside + 0.0033 * gathered + 0.0013 * armpit * (1 - inside))
    fold += 0.0016 * grain + 0.0016 * np.sin(9 * a + 1.3 * grain + 21 * d) + 0.00095 * noise(uv, 0.014, seed)
    seam = np.minimum(0.13 - u + 0.042 * np.cos(a), d - 0.06 - 0.041 * np.sin(a))
    radius += step(-0.062, 0.03, d) * (fold - 0.0014 * np.exp(-((seam / 0.0031) ** 2)))
    return np.maximum.reduce([np.hypot(x, y) - radius, path[0] - d, d - length - 0.216]), uv, seam


def raglan(joints, torso):
    """Join both sleeves and the yoke before skinning. The same fillet controls shape and weights."""
    spacing = 0.0037
    origin = np.array([-0.45, 0.141, -0.327])
    axes = [np.arange(lo, hi, spacing) for lo, hi in zip(origin, [0.45, 0.71, 0.276])]
    field = np.empty(tuple(map(len, axes)), np.float32)

    def cut(points, skin=False):
        distance, uv, seam = torso.cut(points)
        if skin:
            weights = torso.weights(points)
        for side, sign in zip("LR", (-1, 1)):
            selected = (points[:, 0] * sign > 0.036) & (points[:, 1] > 0.263)
            sleeve, fabric, edge = arm_cut(points[selected], joints, side)
            width = 0.075 * step(0.18, 0.018, fabric[:, 1]) + 0.011
            trunk = distance[selected]
            share = np.clip(0.5 + 0.5 * (trunk - sleeve) / width, 0, 1)
            distance[selected] = trunk * (1 - share) + sleeve * share - width * share * (1 - share)
            if skin:
                blend = share[:, None]
                weights[selected] = weights[selected] * (1 - blend) + sleeve_weights(side, fabric[:, 1]) * blend
                uv[selected] = np.where(blend > 0.5, fabric, uv[selected])
                seam[selected] += share * (edge - seam[selected])
        return (uv, seam, weights) if skin else distance

    for i in range(0, len(axes[0]), 8):
        coords = np.stack(np.meshgrid(axes[0][i : i + 8], *axes[1:], indexing="ij"), -1)
        field[i : i + 8] = cut(coords.reshape(-1, 3)).reshape(coords.shape[:3])
    place, triangles, _, _ = marching_cubes(field, 0, spacing=[spacing] * 3, gradient_direction="descent")
    place += origin
    # Relax the marching grid, particularly at the inner elbow where the two sleeves of a fold meet.
    a, b = triangles[:, [0, 1, 2]].ravel(), triangles[:, [1, 2, 0]].ravel()
    num = np.maximum(1, np.bincount(a, minlength=len(place)))
    for _ in range(4):
        average = np.stack([np.bincount(a, place[b, k], len(place)) / num for k in range(3)], 1)
        place = 0.56 * place + 0.44 * average
    uv, seam, weights = cut(place, True)
    return Piece("Jacket", place, triangles, uv, seam, weights)


def wrist_seal(side, joints):
    # The gasket and the last sleeve rings share an axis and the same twist ramp.
    rows = np.array(
        [
            [-0.066, 0.041],
            [-0.054, 0.051],
            [-0.052, 0.052],
            [-0.043, 0.050],
            [-0.032, 0.047],
            [-0.030, 0.049],
            [-0.028, 0.046],
            [-0.022, 0.042],
            [-0.010, 0.034],
            [0.003, 0.033],
            [0.005, 0.034],
            [0.008, 0.033],
            [0.009, 0.025],
            [0.004, 0.018],
            [-0.030, 0.022],
        ]
    )
    distance = sk.UPPER_LENGTH + sk.LOWER_LENGTH + rows[:, 0]
    centre, hinge, inner = frames(joints, side, distance)
    angle = np.arange(80) * 2 * np.pi / 80
    radial = hinge * np.cos(angle)[:, None] + inner[:, None] * np.sin(angle)[:, None]
    place = centre[:, None] + rows[:, 1, None, None] * radial
    uv = np.stack(np.broadcast_arrays(angle * 0.038, rows[:, 0, None]), -1)
    seal = Piece(
        "Cuff",
        place.reshape(-1, 3),
        grid(len(rows), 80, True)[:, ::-1],
        uv.reshape(-1, 2),
        abs(uv[..., 1] + 0.034).ravel(),
    )
    seal.weights = sleeve_weights(side, np.repeat(distance, 80))
    strap = ribbon("Webbing", place[3, :63] + 0.0018 * radial[3, :63], radial[3, :63], 0.016, 0.0028)
    strap.weights = sleeve_weights(side, np.full(len(strap.place), distance[3]))
    rim = tube("Cuff", place[6], 0.0013, closed=True)
    rim.weights = sleeve_weights(side, np.full(len(rim.place), distance[6]))
    return seal, strap, rim
