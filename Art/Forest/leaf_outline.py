"""The outline, the veins and the green of each kind of leaf."""

import numpy as np

# Linear albedo of a leaf in full light.
BASE = {
    "beech": (0.055, 0.112, 0.024), "maple": (0.054, 0.102, 0.026), "hazel": (0.053, 0.102, 0.026),
    "willow": (0.077, 0.125, 0.055), "alder": (0.041, 0.087, 0.020), "ash": (0.068, 0.116, 0.024),
    "lime": (0.045, 0.099, 0.021), "whitebeam": (0.054, 0.102, 0.046), "apple": (0.050, 0.096, 0.030),
    "laurel": (0.030, 0.080, 0.016), "hydrangea": (0.052, 0.112, 0.024), "bean": (0.060, 0.125, 0.026),
}


def outline(kind, u, v):
    """Leaf half width along its length, then vein strength, for u in 0..1 and v across."""
    s = np.sign(v) + (v == 0)
    a = np.abs(v)
    if kind == "maple":
        # Five lobes around the stalk.
        x, y = u - 0.22, v
        angle, r = np.arctan2(y, x), np.hypot(x, y)
        reach = np.zeros_like(r)
        vein = np.zeros_like(r)
        for centre, size, wide in [(0, 0.76, 0.50), (0.88, 0.68, 0.50), (-0.88, 0.68, 0.50), (1.85, 0.44, 0.60), (-1.85, 0.44, 0.60)]:
            d = (angle - centre + np.pi) % (2 * np.pi) - np.pi
            tooth = 1 + 0.035 * np.sin(np.abs(d) * 46)
            reach = np.maximum(reach, size * tooth * np.clip(1 - 0.62 * (np.abs(d) / wide) ** 1.15, 0.30, 1))
            vein = np.maximum(vein, np.exp(-((d * r) / 0.011) ** 2) * (r < size * 0.95))
            branch = np.abs((r * 7 - np.abs(d) * r * 5) % 1 - 0.5)
            vein = np.maximum(vein, 0.45 * np.exp(-((branch / 0.09) ** 2)) * (np.abs(d) < wide * 0.6))
        return reach - r, vein, np.sin(r * 22) * 0.25
    if kind == "lime":
        # Unequal heart lobes and a long point, teeth angled towards the tip.
        half = 0.48 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.64) ** 0.75
        half *= (1 + s * 0.08) * (1 + 0.035 * np.sin(u * 128 + 3 * a))
        tilt, count = 0.65, 8
    elif kind == "whitebeam":
        # Prominent parallel ribs end at double teeth.
        half = 0.355 * np.sin(np.pi * np.clip(u, 0, 1) ** 1.17) ** 0.70
        half *= 1 + 0.046 * np.sin(u * 81) + 0.025 * np.sin(u * 162)
        tilt, count = 0.48, 13
    elif kind == "hazel":
        half = 0.46 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.86) ** 0.62 * (1 + 0.05 * np.sin(u * 95))
        tilt, count = 0.62, 9
    elif kind == "willow":
        half = 0.105 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.93) ** 0.86
        tilt, count = 1.28, 18
    elif kind == "alder":
        # Broadest past the middle, with a notch at the tip.
        half = 0.39 * np.sin(np.pi * np.clip(u, 0, 1) ** 1.38) ** 0.54 * (1 + 0.034 * np.sin(u * 116))
        half -= np.clip(u - 0.94, 0, 1) * np.exp(-(a / 0.1)**2) * 6
        tilt, count = 0.53, 7
    elif kind == "apple":
        half = 0.31 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.88) ** 0.72 * (1 + 0.045 * np.sin(u * 150))
        tilt, count = 0.60, 8
    elif kind == "laurel":
        # Leathery, smooth at the rim, with a short point.
        half = 0.205 * np.sin(np.pi * np.clip(u, 0, 1) ** 1.05) ** 0.66
        tilt, count = 0.95, 9
    elif kind == "hydrangea":
        half = 0.36 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.90) ** 0.68 * (1 + 0.06 * np.sin(u * 88))
        tilt, count = 0.72, 8
    elif kind == "bean":
        half = 0.40 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.70) ** 0.80
        tilt, count = 0.80, 5
    elif kind == "ash":
        half = 0.19 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.82) ** 0.85 * (1 + 0.03 * np.sin(u * 80))
        tilt, count = 0.9, 11
    else:
        half = 0.33 * np.sin(np.pi * np.clip(u, 0, 1) ** 0.90) ** 0.80 * (1 + 0.02 * np.sin(u * 60))
        tilt, count = 0.80, 11
    # Secondary veins curve towards the tip, in alternate pairs from the midrib.
    wave = (u - a * (tilt + 0.38 * a) + 0.008 * np.sin(22 * u + 3 * s)) * count + 0.11 * s
    vein = 0.6 * np.exp(-(((wave % 1 - 0.5) / 0.075) ** 2)) * (u > 0.04)
    vein = np.maximum(vein, np.exp(-((a / (0.018 - 0.010 * np.clip(u, 0, 1))) ** 2)))
    return half - a, vein, np.sin(wave * 2 * np.pi) * s * 0.11
