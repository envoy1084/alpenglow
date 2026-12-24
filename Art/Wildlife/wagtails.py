"""White wagtail. The black cap stops above a white brow and a short dark eye stripe."""

import numpy as np

import birds as part
from patterns import mix, ramp, rgb
from plumage import plume


def profile(s):
    s.update(cell=.0017, soft=.0021, contour=.0064, eye=(.0464, .039, .00196), iris=rgb("2F2019"),
             neck=[(.034, .024, .0126, .99), (.036, .031, .0115, .96)],
             head=[(.041, .037, .0126, .97), (.048, .0365, .0098, .94), (.052, .0354, .0066, .97)])
    s["bill"].update(root=(.052, .0357), way=(1, -.042), length=.0205, rough=.45, color=rgb("201B18"),
                     shape=[(0, .0033, .0034, -.0003, -.0029), (.28, .0021, .0022, -.0003, -.0021),
                            (.74, .0012, .00095, -.00032, -.0010), (1, .00014, -.00025, -.0004, -.00055)])
    s["leg"].update(thick=.00101, color=rgb("393536"), toe=.0185, hind=.67)
    s["tail"].update(rise=-.344, roll=.54, cup=.080, spread=.055, width=.0084, fork=-.18)
    s["fold"].update(layers=[], count=0)
    shell, edge = rgb("303137"), rgb("B2B3B0")
    s["cells"][part.COVERT] = plume(rgb("3D4146"), edge=rgb("8A8E90"), band=.81,
                                    tip=rgb("D3D6D2"), tip_at=.74, point=1.5)
    s["cells"][part.TERTIAL] = plume(shell, edge=edge, band=.73, point=1.6)
    s["cells"][part.PRIMARY] = plume(rgb("28272B"), edge=rgb("646668"), band=.92, vane=.36)
    s["extras"] = resting_wing


def resting_wing(bird):
    # The pale margins run along the long tertials, below two short rows of tipped coverts.
    for x in (-1, 1):
        bird.layer(x, (.016, .003), (-.011, .017), 5, 5, .012, .0045, part.COVERT,
                   bone="fold", down=.17, lift=.00045, hug=1)
        for i in range(6):
            p = bird.onto(-.016 - .0014 * i, .010 - .0018 * i, x)
            if p is not None:
                bird.card(p, [-x * .25, -.27 - i * .021, 1], bird.skin.normal(p),
                          .048 - .0011 * i, .0063, part.PRIMARY, part.B["fold"], .065, 5,
                          tilt=.18 * x, hug=.4, lift=.0009)
        for i in range(6):
            t = i / 5
            p = bird.onto(.001 - .008 * t, -.002 + .016 * t, x)
            if p is not None:
                way = [-x * .19, -.26 - .10 * t, 1]
                bird.card(p, way, bird.skin.normal(p), .039 + .007 * t, .0069,
                          part.TERTIAL, part.B["fold"], .04, 5, tilt=.18 * x, hug=.59, lift=.0019)
        for j in range(2):
            for i in range(7):
                t = (i + j * .4) / 7
                p = bird.onto(.014 - .007 * j - .011 * t + .001 * np.sin(i * 2.7), .0002 + .016 * t, x)
                if p is not None:
                    bird.card(p, [0, -.16 - .04 * t, 1], bird.skin.normal(p),
                              .017 + .003 * t + .001 * np.cos(2.4 * i), .0059, part.COVERT, part.B["fold"],
                              .03, 4, tilt=.08 * x, hug=1, lift=.0026 - .00035 * j)


def colour(tiles, silk, m):
    f, y = m["f"], m["y"] + .0023 * (silk - .5)
    dark, pale, ash = rgb("17171A"), rgb("D6D3CC"), rgb("666A71")
    underside = ramp(.008, -.007, y - .11 * f + .004 * (tiles.id - .5))
    c = mix(ash, pale, underside)
    flank = ramp(.005, -.012, f) * ramp(-.004, .002, y - .16 * f) * ramp(.022, .012, y - .16 * f)
    c = mix(c, rgb("38393D"), flank)
    crown = ramp(.040, .043, y + .47 * (.042 - f))
    white = ramp(.030, .040, f + .15 * (y - .030))
    face = mix(ash, pale, white)
    face = mix(face, dark, crown * ramp(.053, .045, f))
    line = np.exp(-((y - .039 + .15 * (.046 - f)) / .0020)**2) * ramp(.039, .046, f) * ramp(.055, .049, f)
    face = mix(face, dark, .86 * line)
    c = mix(c, face, ramp(.018, .029, y))
    bib = ramp(.025, .033, f - .12 * y + .002 * (tiles.id - .5))
    bib *= ramp(.031, .026, y - .16 * (f - .041)) * ramp(.010, .014, y + .21 * (f - .021))
    return mix(c, dark, bib)
