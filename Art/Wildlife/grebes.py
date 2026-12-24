"""Breeding and winter plumage of the great crested grebe."""

import numpy as np

import birds as part
from patterns import mix, ramp, rgb
from plumage import crest
from surface import side


def ruff(u, v):
    tint, cover, relief, rough = crest(rgb("793718"), rgb("391D12"))(u, v)
    return mix(tint, rgb("100F10"), ramp(.26, .60, v)), cover, relief, rough


def profile(s):
    summer = "extras" in s
    s.update(contour=.018, eye=(.128, .203, .0046), iris=rgb("831D12"),
             neck=[(.111, .047, .031, 1), (.111, .083, .023, .97), (.099, .117, .021, .94),
                   (.088, .147, .020, .96), (.085, .176, .025, .96)],
             head=[(.107, .200, .027, .93), (.130, .198, .021, .89), (.148, .194, .010, .94)])
    s["bill"].update(root=(.144, .192), length=.080, way=(1, -.245), rough=.47,
                     paint=lambda a, r, p: mix(rgb("794A42"), rgb("281D1C"),
                                                np.maximum(ramp(.1, .8, np.sin(r)), ramp(.83, 1, a))))
    s["bill"]["shape"] = [(t, w, h * 1.28, g, b * 1.19) for t, w, h, g, b in s["bill"]["shape"]]
    s["fold"].update(layers=[], step=.004, reach=.087, rise=-.06)
    s["tail"].update(rise=.43, roll=.74, cup=.28)
    if summer:
        s["extras"] = plumes
        s["cells"][part.OUTER] = ruff
        s["cells"][part.SOFT] = crest(rgb("5E2B17"), rgb("201612"))


def plumes(bird):
    rng = bird.rng
    for x in (-1, 1):
        # Two fans, each with a narrow black ear tuft and a spreading ruff below it.
        for _ in range(28):
            root = side(rng.uniform(.091, .122), .226, x * rng.uniform(.005, .017))
            root = bird.skin.settle(root[None])[0]
            way = side(-1, rng.uniform(-.06, .19), x * rng.uniform(.08, .36))
            bird.card(root, way, [x, .45, 0], rng.uniform(.034, .059), rng.uniform(.004, .010),
                      part.CREST, part.B["head"], .035)
        for _ in range(81):
            a = rng.uniform(-.05, 1.48)
            root = side(.092 + .020 * np.sin(a), .200 - .012 * np.sin(a), x * rng.uniform(.016, .027))
            root = bird.skin.settle(root[None])[0]
            way = side(-np.cos(a), -np.sin(a), x * rng.uniform(.1, .52))
            bird.card(root, way, [x, 0, -.40], (.031 + .034 * a) * rng.uniform(.69, 1.12),
                      rng.uniform(.005, .012), part.OUTER if a > .23 else part.SOFT,
                      part.B["head"], .05, tilt=rng.uniform(-.24, .24))
