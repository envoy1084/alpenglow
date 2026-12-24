"""Sawbill families and tufted ducks. Angles and lengths refer to the resting pose."""

import numpy as np

import birds as part
import sawbills
from birds import B
from landbirds import coat
from patterns import mix, ramp, rgb
from plumage import WHITE, crest, painter, plume, web
from surface import side
from waterfowl import BLACK, DUCK_BILL, duckling


def hackles(bird):
    """Loose nape feathers of a sawbill or the narrower drooping tuft of Aythya."""
    f, y, length, spread, drop, width = bird.spec["hackles"]
    for x in (-1, 1):
        count = 4 if bird.level else 16
        for k in range(count):
            t = k / count
            start = side(f, y - spread * t, x * (.005 + .006 * t))
            root = bird.skin.settle(start[None])[0]
            way = side(-1, drop - .28 * t + .11 * np.cos(k * 13.7), x * .12)
            bird.card(root, way, [x, .4, 0], length * (.91 + .17 * np.cos(k * 17.3)), width,
                      part.CREST, B["head"], .1, 5)


def goosander(drake=False):
    ash, silver, brown, red = rgb("4C5256"), rgb("959BA4"), rgb("662E18"), rgb("942B1B")
    spec = dict(
        cell=.0046, soft=.005, seed=51, iris=rgb("452412"), pupil=.78, close=sawbills.adult,
        body=[(-.232, .041, .016, 1.3), (-.155, .034, .048, 1.36), (-.06, .023, .067, 1.29),
              (.063, .012, .069, 1.23), (.143, .024, .055, 1.15)],
        neck=[(.157, .062, .036, .98), (.154, .104, .030, .98), (.152, .145, .027, .96), (.151, .181, .032, .98)],
        head=[(.175, .200, .036, .94), (.199, .197, .025, .9), (.214, .188, .013, .95)],
        eye=(.185, .202, .0061), hackles=(.156, .220, .052, .042, -.08, .010), extras=hackles,
        bill=dict(root=(.205, .189), way=(1, -.09), length=.093, color=red, rough=.34,
                  shape=[(0, .009, .012, -.003, -.009), (.28, .006, .007, -.003, -.007),
                         (.80, .005, .004, -.002, -.006), (.94, .005, .004, -.003, -.006),
                         (1, .001, .000, -.007, -.008)],
                  paint=lambda a, r, p: mix(red, rgb("392821"), np.maximum(ramp(.93, .98, a), ramp(.63, .93, np.sin(r)) * .8))),
        leg=dict(joints=[(-.082, .0, .042), (-.113, -.061, .045), (-.092, -.112, .05)],
                 thick=.005, thigh=.016, toe=.069, web=1, hind=.18, color=red),
        fold=dict(shoulder=(.08, .062), out=.063, drop=-.02, length=.29, width=.09, tips=(-.102, .069),
                  step=.004, reach=.147, rise=.0,
                  layers=[dict(start=(.088, .022), stop=(-.12, .093), rows=14, columns=9,
                               length=.057, width=.024, cell=part.BODY, spread=1.4),
                          dict(start=(.100, -.015), stop=(-.144, .029), rows=15, columns=5,
                               length=.05, width=.017, cell=part.FLANK, bone="body", down=-.12),
                          dict(start=(-.055, .046), stop=(-.114, .072), rows=4, columns=3,
                               length=.108, width=.027, cell=part.TERTIAL, lift=.003)]),
        tail=dict(root=(-.204, .04), length=.116, width=.019, base=.018, rise=.13, spread=.28, count=16),
        wing=dict(shoulder=(.075, .057, .052), span=.381, chord=.144, bend=.038, thick=1., narrow=.19,
                  tip=[(0, .21), (.74, .345), (1, .32)], above=ash, below=WHITE))

    if drake:
        ash, silver, brown = rgb("181C21"), rgb("EBD7BA"), rgb("0D241D")
        spec["hackles"] = (.155, .213, .025, .029, -.34, .012)
        spec["wing"]["above"] = WHITE * .82

    def color(tiles, silk, m):
        if not drake and "contour" in spec:
            return sawbills.hen(tiles, silk, m)
        if drake:
            back = ramp(.033, .067, m["y"]) * ramp(.105, .055, m["f"])
            body = mix(silver, ash, back)
            line = m["y"] + .005 * (silk - .5) + (.018 if "contour" in spec else 0)
            return mix(body, brown, ramp(.121, .127, line))
        flank = mix(WHITE, ash, ramp(-.008, .052, m["y"] + .014 * tiles.id))
        c = mix(flank, WHITE * .91, ramp(.08, .124, m["f"]))
        head = mix(brown, rgb("572A1A"), ramp(.19, .225, m["y"]) * .7)
        chin = ramp(.161, .182, m["f"]) * ramp(.187, .175, m["y"])
        edge = ramp(.129, .136, m["y"] + .008 * (silk - .5))
        return mix(c, mix(head, WHITE, chin), edge)

    grey = plume(ash, edge=ash * 1.23, band=.93)
    spec["cells"] = [grey, plume(silver, edge=silver * 1.11, band=.94), grey, plume(ash, half=rgb("34383B"), edge=ash),
                     plume(BLACK, vane=.35), plume(WHITE), grey, crest(brown, rgb("462818")), web(red)]
    if drake:
        spec["cells"][part.TERTIAL] = plume(WHITE, half=ash)
        spec["cells"][part.CREST] = crest(brown, BLACK)
    return spec, painter(spec, coat(spec, (.016, .005, .0026), .00085, color, .60,
                                    shine=lambda m: m["head"] * (.37 if drake and "contour" not in spec else 0)))


def chick():
    spec, _ = duckling()
    spec["close"] = sawbills.chick
    umber, soot = rgb("542915"), rgb("302623")
    spec["bill"]["shape"] = [(a, b * .56, c, d, e) for a, b, c, d, e in spec["bill"]["shape"]]
    spec["bill"].update(length=.026, color=BLACK)
    spec["neck"] = [(f, y - i * .006, r, k) for i, (f, y, r, k) in enumerate(spec["neck"])]
    spec["head"] = [(f, y - .018, r, k) for f, y, r, k in spec["head"]]
    spec["bill"]["root"] = (.0715, .0625)
    spec["eye"] = (.064, .0725, .0038)

    def color(tiles, silk, m):
        if "contour" in spec:
            return sawbills.chick_colour(tiles, silk, m)
        f, y = m["f"], m["y"] + (silk - .5) * .008
        body = mix(WHITE, soot, ramp(-.006, .009, y + .012 * np.sin(154 * f + silk)))
        stripe = np.exp(-(((y - .072 - .13 * (f - .06)) / .0035) ** 2))
        face = mix(WHITE, umber, ramp(.061, .069, y))
        face = mix(face, soot, stripe * ramp(.032, .055, f))
        white = np.exp(-((y - .021) / .009)**2 - ((f + .021) / .017)**2)
        body = mix(body, WHITE, white)
        return mix(body, face, ramp(.034, .046, y) * ramp(.007, .036, f))

    spec["cells"][part.TAIL] = plume(soot)
    return spec, painter(spec, coat(spec, (.006, .003, .0016), .00055, color, .86))


def tufted(drake, eclipse=False):
    back, side_color = (rgb("141318"), WHITE) if drake else (rgb("392A23"), rgb("664F3C"))
    if eclipse:
        back, side_color = rgb("292523"), rgb("A08D78")
    bill = rgb("718890" if drake else "4A5A61")
    spec = dict(
        cell=.0035, soft=.0039, seed=57 + drake, iris=rgb("F5BC23"), pupil=.47,
        body=[(-.166, .035, .016, 1.45), (-.12, .026, .045, 1.27), (-.038, .018, .063, 1.22),
              (.048, .009, .061, 1.19), (.101, .017, .055, 1.08)],
        neck=[(.118, .056, .037, .94), (.115, .077, .029, .9), (.114, .098, .021, .89), (.118, .116, .026, .93)],
        head=[(.129, .14, .031, .94), (.149, .139, .026, .88), (.164, .129, .015, .94)],
        eye=(.145, .142, .0050), hackles=(.118, .159, .068 if drake and not eclipse else .035, .009, -1.01, .005), extras=hackles,
        bill=dict(root=(.164, .129), way=(1, -.44), length=.062, color=bill, rough=.32,
                  shape=[(a, b, c * .91, d, e) for a, b, c, d, e in DUCK_BILL],
                  paint=lambda a, r, p: mix(bill, BLACK, ramp(.73, .83, a))),
        leg=dict(joints=[(-.056, 0, .035), (-.091, -.049, .04), (-.072, -.090, .044)],
                 thick=.004, thigh=.013, toe=.052, web=1, hind=.18, color=rgb("475151")),
        fold=dict(shoulder=(.06, .051), out=.049, drop=-.04, length=.217, width=.084,
                  tips=(-.077, .064), step=.004, reach=.101, rise=-.05,
                  layers=[dict(start=(.058, .042), stop=(-.109, .085), rows=12, columns=6, length=.042,
                               width=.021, cell=part.BODY, spread=1.32),
                          dict(start=(.052, -.013), stop=(-.112, .042), rows=14, columns=6, length=.041,
                               width=.018, cell=part.FLANK, bone="body", down=-.065)]),
        tail=dict(root=(-.151, .034), length=.061, width=.018, base=.018, spread=.48, rise=.19),
        wing=dict(shoulder=(.052, .054, .045), span=.297, chord=.11, bend=.041, thick=1., narrow=.21,
                  tip=[(0, .21), (.72, .34), (1, .31)], above=back, below=WHITE))

    def color(tiles, silk, m):
        f, y = m["f"], m["y"]
        border = np.hypot((f + .034) / .112, (y + .013) / .067)
        c = mix(back, side_color, ramp(1.02, .93, border + .04 * (tiles.id - .5)))
        if eclipse:
            c = mix(c, rgb("706557"), (1 - m["head"]) * tiles.id * .54)
        return mix(c, WHITE * .80, ramp(-.01, -.044, y))

    plain = plume(back, edge=back * 1.25, band=.9)
    spec["cells"] = [plain, plume(side_color, edge=side_color * .89, dark=side_color * (.96 if drake and not eclipse else .56)), plain, plain,
                     plume(BLACK, vane=.33), plume(WHITE, tip=BLACK, tip_at=.88),
                     plain, crest(back, back * .85), web(rgb("475151"))]
    return spec, painter(spec, coat(spec, (.012, .0045, .0024), .00064, color, .58,
                                    shine=lambda m: m["head"] * (.48 if drake and not eclipse else .05)))


SPECIES = dict(Goosander=goosander, GoosanderDrake=lambda: goosander(True), SawbillChick=chick,
               TuftedHen=lambda: tufted(False), TuftedDrake=lambda: tufted(True), TuftedEclipse=lambda: tufted(True, eclipse=True))
