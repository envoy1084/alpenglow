"""Metre-gauge permanent way. The centre line continues inside both surveyed station footprints."""

import numpy as np

from mesh import unit
from surveyed import UP

TRACK = (np.array([3363.0, 9.3, -1992.5]), np.array([3668.0, 95.4, -2039.3]), 8.0)
START, END = -11 / 305, 1 + 12 / 305
IRON = (0.16, 0.15, 0.15)
ZINC = (0.33, 0.36, 0.37)
RAIL = (0.26, 0.21, 0.17)
RUST = (0.235, 0.116, 0.072)
METAL = "Built_Metal"


def track(t):
    a, b, rise = TRACK
    t = np.asarray(t, float)[..., None]
    # The half-metre Falls survey is up to 1.8 m higher than the basin grid beneath the upper platform.
    entering = np.clip((t * 305 - 294) / 24, 0, 1)
    up = 1.62 * entering**2 * (3 - 2 * entering)
    return a + (b - a) * t + (rise * 4 * t * (1 - t) + up) * UP


def frame(t):
    along = unit(track(t + 1e-4) - track(t - 1e-4))
    side = unit(np.cross(along, UP))
    return np.stack([along, np.cross(side, along), side], -2)


def apart(t):
    """Half the track spacing. Both ends of the transition meet the straight rail tangentially."""
    r = np.clip((34 - np.abs(t - 0.5) * 320) / 17, 0, 1)
    return 1.46 * r * r * (3 - 2 * r)


def strip(mesh, path, up, side, profile, colour, omit=None):
    """Sweep a closed rail section along the bend. Adjacent segments share exact end positions."""
    yz = np.asarray(profile)[::-1]
    rim = path[:, None] + up[:, None] * yz[:, :1] + side[:, None] * yz[:, 1:]
    step = np.r_[0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]
    lengths = np.r_[0, np.cumsum(np.linalg.norm(np.diff(yz, axis=0), axis=1))]
    uv = np.stack(np.broadcast_arrays(step[:, None], lengths[None, :]), 2)
    def spans(p):
        faces = np.stack([p[:-1, :-1], p[1:, :-1], p[1:, 1:], p[:-1, 1:]], 2)
        return faces if omit is None else faces[~omit]
    mesh.quads(METAL, spans(rim), spans(uv), tint=colour, grime=0.44)


def rectangle(bottom, top, z, width):
    return [(bottom, z - width), (top, z - width), (top, z + width), (bottom, z + width), (bottom, z - width)]


def rails(mesh, middle, lo, hi, near):
    # Insert samples at the turnouts even where the terrain pieces do not end there.
    count = int(np.ceil((hi - lo) * 320 / (0.48 if near else 4.2)))
    split = 0.5 + np.array([-34, -17, 17, 34]) / 320
    t = np.sort(np.r_[np.linspace(lo, hi, count + 1), split[(split > lo) & (split < hi)]])
    axes = frame(t)
    path, up, side = track(t) - middle, axes[:, 1], axes[:, 2]
    gap = apart(t)
    average = (gap[1:] + gap[:-1]) / 2
    for sign in (-1, 1):
        lane = path + side * gap[:, None] * sign
        for s in (-1, 1):
            # The flanged wheel stays on the continuous outside rail. The plain wheel spans short breaks.
            outer = sign == s
            omit = None if outer else ((average < 0.045) | (np.abs(average - 0.5) < 0.05))
            rail = lane + 0.5 * s * side
            strip(mesh, rail, up, side, rectangle(0.054 if near else -0.054, 0.09, 0, 0.029), RAIL, omit)
            if near:
                strip(mesh, rail, up, side, rectangle(-0.045, 0.054, 0, 0.007), RUST, omit)
                strip(mesh, rail, up, side, rectangle(-0.064, -0.045, 0, 0.06), RUST, omit)
        omit = average < 0.07 if sign < 0 else None
        if not near:
            strip(mesh, lane, up, side, rectangle(-0.04, 0.065, 0, 0.065), IRON, omit)
            continue
        # Riggenbach ladder rack for the brake pinion.
        for z in (-0.058, 0.058):
            strip(mesh, lane, up, side, rectangle(-0.048, 0.095, z, 0.009), RUST, omit)
        cable = lane + side * sign * 0.235 + 0.129 * up
        angle = np.linspace(0, np.pi * 2, 9)
        strip(mesh, cable, up, side, 0.013 * np.stack([np.cos(angle), np.sin(angle)], 1), IRON)
    if hi <= 0 or lo >= 1:
        return
    # The maintenance walk follows the outside of the loop all the way to the portal.
    here = (t >= 0) & (t <= 1)
    deck = path[here] + side[here] * (1.12 + gap[here, None])
    strip(mesh, deck, up[here], side[here], rectangle(-0.135, -0.055, 0.425, 0.425), ZINC)
    for high in ((0.35, 0.7, 1.05) if near else (1.05,)):
        bar = deck + high * UP + 0.81 * side[here]
        mesh.tube(METAL, bar, 0.022, 8 if near else 4, caps=False, tint=ZINC)


def ties(mesh, middle, lo, hi, near):
    """A common pitch across piece boundaries keeps the rack teeth and sleepers in register."""
    pitch = 0.104
    for k in range(int(np.ceil(lo * 320 / pitch)), int(np.ceil(hi * 320 / pitch)), 1 if near else 18):
        t = k * pitch / 320
        axes = frame(t)
        p = track(t) - middle
        gap = apart(t)
        if near:
            for lane in ((-gap, gap) if gap > 0.067 else (gap,)):
                mesh.box(METAL, p, axes, (-0.016, 0.046, lane - 0.05), (0.016, 0.079, lane + 0.05),
                         "-w+w", tint=RAIL, grime=0.32)
            if k % 6:
                continue
        wide = gap + 1.12
        walk = 0 <= t <= 1
        mesh.box("Built_Beam", p, axes, (-0.098, -0.215, -wide), (0.098, -0.065, wide + (0.85 if walk else 0)),
                 tint=(0.55, 0.48, 0.45), grime=0.72)
        if walk:
            if k % 12 == 0 or not near:
                post = p + axes[2] * (wide + 0.81)
                mesh.tube(METAL, [post - UP * 0.14, post + UP * 1.05], 0.024, 6 if near else 4, tint=ZINC)
            if near:
                for x in (-0.21, 0, 0.21):
                    mesh.box(METAL, p, axes, (x, -0.058, wide + 0.02), (x + 0.018, -0.042, wide + 0.79), tint=IRON)
        if not near:
            continue
        for lane in ((-gap, gap) if gap > 0.085 else (gap,)):
            for z in (lane - 0.5, lane + 0.5):
                mesh.box(METAL, p, axes, (-0.08, -0.069, z - 0.125), (0.08, -0.048, z + 0.125), tint=IRON)
                for side in (-1, 1):
                    stud = p + (z + side * 0.085) * axes[2]
                    mesh.tube(METAL, [stud - 0.05 * axes[1], stud - 0.019 * axes[1]], 0.023, 6, tint=RAIL)
                if k % 72 == 0:
                    mesh.box(METAL, p, axes, (-0.22, -0.029, z - 0.018), (0.22, 0.039, z + 0.018), tint=RAIL)
                    for along in (-0.15, -0.056, 0.056, 0.15):
                        bolt = p + axes[0] * along + z * axes[2]
                        mesh.tube(METAL, [bolt - 0.03 * axes[2], bolt + 0.03 * axes[2]], 0.015, 6, tint=IRON)
        if k % 36 == 0:
            for sign in (-1, 1):
                centre = p + axes[2] * sign * (gap + 0.235) + 0.027 * axes[1]
                mesh.tube(METAL, [centre + z * axes[2] for z in (-0.061, -0.044, -0.022, 0.022, 0.044, 0.061)],
                          [0.103, 0.103, 0.089, 0.089, 0.103, 0.103], 14, tint=IRON)
