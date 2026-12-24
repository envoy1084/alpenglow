"""Fishing heron with loose hackles, long scapulars and two swept crown plumes."""

import numpy as np

import birds as part
from patterns import mix, ramp, rgb
from surface import side


def profile(s):
    s.update(contour=.034, eye=(.184, .459, .0062), iris=rgb("B79545"),
             neck=[(.161, .168, .044, .92), (.158, .216, .032, .92), (.111, .265, .027, .91),
                   (.064, .320, .025, .91), (.069, .388, .022, .92), (.113, .432, .025, .93)],
             head=[(.153, .453, .031, .92), (.184, .454, .023, .89), (.211, .449, .013, .90)],
             extras=hackles)
    s["body"] = [(f, y, r * 1.08, w) for f, y, r, w in s["body"]]
    s["bill"].update(root=(.200, .450), length=.145, rough=.47,
                     paint=lambda a, r, p: mix(rgb("B67931"), rgb("53422C"),
                                                ramp(.22, .89, np.sin(r)) * (.95 - .36 * a)))
    s["fold"].update(layers=[dict(start=(.095, .025), stop=(-.078, .113), rows=9, columns=8,
                                   length=.071, width=.039, cell=part.BODY, spread=1.45, lift=.004,
                                   down=.40, hug=1),
                              dict(start=(.031, -.014), stop=(-.079, .080), rows=6, columns=6,
                                   length=.146, width=.038, cell=part.TERTIAL, down=.40, lift=.006)])
    s["wing"].update(finger=.57, secondary=.18)
    s["tail"].update(roll=.65, cup=.12, length=.142)


def hackles(bird):
    rng = bird.rng
    for x in (-1, 1):
        for i in range(3):
            root = bird.skin.settle(side(.146, .467 - i * .003, x * .017)[None])[0]
            bird.card(root, side(-1, -.14 - .082 * i, x * .064), [x, .55, 0], .136 - .022 * i,
                      .008 - .001 * i, part.CREST, part.B["head"], .095, 7)
        # Stagger the silvery hackles down the breast and sweep the long pale plumes over the back.
        for i in range(32):
            r = rng.uniform(0, 1)
            p = bird.onto(.149 - .031 * r, .164 - .107 * r, x)
            if p is not None:
                bird.card(p, side(-.12 - .20 * r, -1, x * .24), [x, 0, -.6], rng.uniform(.086, .148),
                          rng.uniform(.007, .014), part.SOFT, part.B["body"], .07, 5)
            p = bird.onto(.056 - .161 * r, .143 - .078 * r, x)
            if p is not None:
                bird.card(p, side(-1, -.29 - .23 * r, x * .09), [x, 1, 0], rng.uniform(.132, .225),
                          rng.uniform(.008, .019), part.SOFT, part.B["fold"], .085, 6)
