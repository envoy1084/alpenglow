"""Mute swan at rest. A curved neck, loose scapulars and a raised tail fan."""

import numpy as np

import birds as part
from patterns import mix, ramp, rgb
from surface import side


def profile(s):
    s.update(contour=.051, eye=(.383, .575, .0068),
             neck=[(.340, .151, .069, .99), (.332, .240, .053, .96),
                   (.305, .324, .042, .94), (.283, .417, .038, .94),
                   (.276, .502, .037, .96), (.302, .550, .045, .96)],
             head=[(.349, .572, .051, .95), (.384, .559, .039, .91), (.407, .547, .023, .91)])
    s["body"] = [(f, h - .025, r, w) for f, h, r, w in s["body"]]
    s["tail"].update(root=(-.410, .119), rise=.59, cup=.34, length=.213, roll=1.23, width=.064, count=20)
    s["fold"].update(tips=(-.238, .183), rise=.045, reach=.262,
                     layers=[dict(start=(.19, .077), stop=(-.13, .192), rows=8, columns=4,
                                  length=.103, width=.053, cell=part.BODY, spread=1.4, lift=.002, hug=1),
                             dict(start=(-.071, .133), stop=(-.174, .224), rows=4, columns=6,
                                  length=.225, width=.058, cell=part.TERTIAL, lift=.011, hug=.78)])
    s["bill"].update(root=(.402, .542), way=(.80, -.60), rough=.46,
                     paint=lambda a, r, p: mix(rgb("B44721"), rgb("140F10"),
                                                np.maximum.reduce([ramp(.14, .045, a), ramp(.90, .97, a),
                                                                   ramp(.06, -.16, np.sin(r))])))
    s["extras"] = knob


def knob(bird):
    bird.mesh.ball(side(.427, .552), .019, part.B["head"], part.LEG, side(.58, 1), 12)
