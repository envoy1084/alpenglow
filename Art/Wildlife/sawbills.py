"""Near plumage and profiles of common mergansers and their young."""

import numpy as np

import birds as part
from patterns import mix, ramp, rgb
from plumage import WHITE, crest, plume, web
from surface import side


def fringe(bird):
    # The long nape locks trail behind the shorter, swept crown feathers.
    rng = bird.rng
    for x in (-1, 1):
        for i in range(78):
            t = rng.uniform(0, 1)
            start = side(.175 + rng.uniform(-.032, .013), .186 - .043 * t, x * rng.uniform(.017, .039))
            root = bird.skin.settle(start[None])[0]
            way = side(-1, -.077 - .65 * t + rng.normal() * .096, x * rng.uniform(-.06, .12))
            length = (.052 + .041 * np.sin(t * np.pi)) * rng.uniform(.57, 1.13)
            bird.card(root, way, [x, .12, 0], length, rng.uniform(.003, .012),
                      part.CREST, part.B["head"], .11, 5, tilt=rng.uniform(-.3, .3))


def adult(s):
    drake = s["wing"]["above"][0] > .3
    s.update(contour=.024, eye=(.195, .159, .0051),
             neck=[(.151, .046, .047, .97), (.147, .073, .036, .98),
                   (.150, .099, .031, .98), (.155, .129, .034, 1.)],
             head=[(.171, .149, .036, .98), (.195, .147, .028, .95), (.217, .143, .011, .93)])
    s["body"] = [(f, y - .014, r, w) for f, y, r, w in s["body"]]
    # Retain the ankle and toe hinges so the foot never pulls clear of the leg when it rows.
    s["leg"].update(color=rgb("4A2117"), toe=.055)
    s["cells"][part.WEB] = web(s["leg"]["color"])
    s["bill"].update(root=(.204, .144), length=.096, way=(1, -.066), rough=.47,
                     shape=[(0, .011, .017, -.003, -.010), (.22, .008, .009, -.002, -.006),
                            (.77, .0046, .003, -.002, -.0045), (.93, .0047, .0035, -.003, -.005),
                            (.98, .0038, .002, -.005, -.007), (1, .001, -.005, -.008, -.009)],
                     paint=lambda a, r, p: mix(rgb("69231C"), rgb("211919"),
                                                np.maximum(ramp(.925, .97, a), ramp(.48, .84, np.sin(r)))))
    s["fold"].update(tips=(-.132, .060), step=.0038, reach=.155, rise=-.06,
                     layers=[dict(start=(.003, .036), stop=(-.090, .071), rows=6, columns=4,
                                  length=.076, width=.023, lift=.0023, cell=part.TERTIAL,
                                  spread=1.23, down=-.10, hug=1)])
    s["tail"].update(rise=.045, root=(-.204, .032))
    if not drake:
        s["extras"] = fringe
        s["cells"][part.TERTIAL] = plume(rgb("433E43"), dark=rgb("393639"), edge=rgb("615D60"),
                                         band=.88, fine=.30, split=.54, point=1.8)
        s["cells"][part.CREST] = crest(rgb("553425"), rgb("39201A"))
        s["cells"][part.TAIL] = plume(rgb("303035"), edge=rgb("44464B"), band=.94)
    else:
        s["hackles"] = (.157, .181, .025, .026, -.36, .008)
        s["cells"][part.TERTIAL] = plume(rgb("282831"), edge=rgb("3B3B40"), band=.90, fine=.19)


def hen(tiles, silk, m):
    f, y = m["f"], m["y"]
    y = y + (silk - .5) * .009
    flank = mix(rgb("999A9E"), rgb("38363B"), ramp(-.002, .077, y + .016 * tiles.id))
    body = mix(flank, WHITE * .76, ramp(.042, .127, f + y * .38 + (tiles.id - .5) * .022))
    body = mix(body, rgb("252326"), ramp(-.091, -.19, f) * ramp(.006, .051, y))
    y = y + .018
    chestnut = mix(rgb("5A3727"), rgb("33231C"), ramp(.14, .20, y))
    cheek = np.exp(-((y - .154) / .013)**2) * ramp(.114, .185, f)
    head = mix(chestnut, rgb("70452F"), cheek)
    lore = np.exp(-((y - .177 + .23 * (f - .195)) / .005)**2) * ramp(.162, .19, f)
    head = mix(head, rgb("211716"), lore)
    head = mix(head, rgb("1E1713"), .82 * np.exp(-((f - .195) / .012)**2 - ((y - .177) / .006)**2))
    chin = ramp(.183, .210, f) * ramp(.157, .149, y) * ramp(.131, .146, y)
    edge = ramp(.109, .117, y + .21 * (f - .15) + (tiles.id - .5) * .007) * ramp(.046, .080, f)
    return mix(body, mix(head, WHITE * .81, chin), edge)


def chick(s):
    s.update(contour=.0075, chick=True, eye=(.061, .0585, .0033), pupil=.74,
             neck=[(.03, .026, .020, 1), (.036, .033, .019, 1), (.038, .040, .018, 1), (.041, .047, .017, 1)],
             head=[(.050, .056, .022, .97), (.062, .055, .016, 1), (.071, .051, .008, 1)])
    s["bill"].update(root=(.070, .051), length=.025, color=rgb("261B17"), rough=.47)
    s["tail"].update(length=.011, rise=.13)
    s["body"] = [(f, y, r * 1.06, w) for f, y, r, w in s["body"]]


def chick_colour(tiles, silk, m):
    f, y = m["f"], m["y"] + (silk - .5) * .008
    pale, soot = rgb("D8D1C5"), rgb("211E20")
    back = ramp(-.005, .014, y + .007 * np.sin(150 * f + 1.8 * silk))
    spots = np.exp(-((y - .026) / .009)**2) * (np.exp(-((f + .031) / .011)**2) + np.exp(-((f - .009) / .009)**2))
    body = mix(pale, soot, back * (1 - .94 * spots))
    crown = ramp(.055, .062, y + .12 * (.06 - f))
    stripe = np.exp(-((y - .0575 - .12 * (f - .06)) / .0036)**2)
    face = mix(pale, rgb("2D201D"), crown)
    face = mix(face, rgb("835038"), .65 * np.exp(-((f - .046) / .012)**2 - ((y - .053) / .0065)**2))
    face = mix(face, rgb("160F0C"), stripe)
    mask = ramp(.032, .019, f) * ramp(.027, .047, y)
    return mix(body, mix(face, soot, mask), ramp(.024, .034, y) * ramp(.004, .026, f))
