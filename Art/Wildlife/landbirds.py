"""Measurements and plumage of the birds of the bank, the trees and the air, as they look in mid July.

The origin is the middle of the body. The legs hang down as they stand.
"""

import numpy as np

import birds as part
import herons
import wagtails
from birds import B
from patterns import cloud, mix, ramp, rgb
from plumage import WHITE, blank, contour, crest, down, painter, plume
from surface import side
from waterfowl import BLACK, along_of, girths, sizes


def scale(value, k):
    """Every length in a nested description times `k`. Only for tuples of lengths."""
    return tuple(scale(v, k) if isinstance(v, (tuple, list)) else v * k for v in value)


def coat(spec, pitch, relief, color, rough=.7, shine=None):
    """Tiles on the body and combed down on the head. `color(t, tiles, silk, marks)` gives the plumage."""

    def skin(t):
        n, h, end = along_of(spec)
        tiles, silk = contour(t, sizes(spec, *pitch), girths(spec), .9), down(t, pitch[2] * .35)
        look = blank(t, WHITE, rough)
        f, y = -t["place"][:, 2], t["place"][:, 1]
        marks = dict(s=t["along"], f=f, y=y, turn=np.abs(t["round"]), head=ramp(h - pitch[1] * 1.5, h, t["along"]),
                     neck=ramp(n, n + (h - n) * .6, t["along"]), x=np.abs(t["place"][:, 0]))
        look["color"] = color(tiles, silk, marks) * (.84 + .16 * tiles.barbs() + .16 * silk)[:, None]
        look["height"] = tiles.height * relief * (1 - .7 * marks["neck"]) + silk * relief * .5
        if shine is not None:
            look["shine"] = shine(marks)
        return look

    return skin


def perching(k, **more):
    """A small songbird: `k` is the length of its body from throat to tail root."""
    q = lambda v: scale(v, k)
    spec = dict(
        cell=k * .032, soft=k * .042,
        body=[q(p[:3]) + (p[3],) for p in [(-.50, -.06, .05, 1.2), (-.30, -.03, .15, 1.12), (-.02, .0, .235, 1.04), (.22, .08, .205, 1.0), (.34, .18, .155, .98)]],
        neck=[q(p[:3]) + (p[3],) for p in [(.385, .29, .120, .98), (.41, .38, .108, .96)]],
        head=[q(p[:3]) + (p[3],) for p in [(.455, .475, .128, .94), (.535, .470, .098, .90), (.585, .455, .060, .95)]],
        bill=dict(root=q((.600, .448)), way=(1, -.12), length=k * .20, color=(.05, .045, .04), rough=.35,
                  shape=[(0,) + q((.048, .055, -.006, -.045)), (.4,) + q((.030, .034, -.006, -.030)), (1,) + q((.003, -.002, -.006, -.010))]),
        eye=q((.530, .492, .034)), pupil=.75, iris=(.02, .01, .006),
        leg=dict(joints=[q((-.02, -.12, .10)), q((-.12, -.34, .11)), q((.02, -.60, .11))], thick=k * .017, thigh=k * .07, toe=k * .20, web=0, hind=.8, color=rgb("5A4A40")),
        fold=dict(shoulder=q((.22, .14)), out=k * .19, drop=-.22, length=k * .85, width=k * .28, tips=q((-.22, .06)), step=k * .022, reach=k * .52, rise=-.10, count=6, cross=.12,
                  layers=[dict(start=q((.26, .00)), stop=q((-.10, .24)), rows=8, columns=6, length=k * .17, width=k * .12, cell=part.BODY, lift=k * .006),
                          dict(start=q((.12, -.02)), stop=q((-.16, .13)), rows=4, columns=5, length=k * .28, width=k * .10, cell=part.COVERT, lift=k * .012),
                          dict(start=q((-.08, .02)), stop=q((-.24, .15)), rows=3, columns=4, length=k * .36, width=k * .11, cell=part.TERTIAL, lift=k * .018)]),
        tail=dict(root=q((-.46, -.05)), length=k * .72, width=k * .13, spread=.10, base=k * .05, rise=-.12, count=10),
        wing=dict(shoulder=q((.22, .12, .13)), span=k * 1.35, chord=k * .72, bend=k * .20, thick=1.0, narrow=.17, tip=[(0, .36), (.7, .46), (1, .40)],
                  above=rgb("4A423A"), below=(.45, .43, .40), primaries=9, secondaries=9))
    for key, value in more.items():
        spec[key] = spec[key] | value if isinstance(value, dict) and key in spec else value
    return spec


def finch():
    """Chaffinch, a singing male."""
    pink, slate, brown = rgb("B9735A"), rgb("6E7F8E"), rgb("7A5038")
    spec = perching(.079, seed=31, wing=dict(above=rgb("2B2724"), paint=lambda c, r, a, top: mix(c, WHITE, np.maximum(ramp(.80, .86, a) * ramp(.40, .35, r), np.exp(-((a - .35) / .06) ** 2)) * top)))

    def color(t, silk, m):
        c = mix(mix(brown, rgb("6E7A4A"), ramp(-.01, -.035, m["f"])), pink, ramp(1.0, 1.5, m["turn"]))
        c = mix(c, WHITE * .85, ramp(-.012, -.035, m["f"]) * ramp(1.6, 2.2, m["turn"]))
        cap = mix(slate, pink, ramp(1.3, 1.7, m["turn"]) * (1 - .3 * m["head"]))
        return mix(c, cap, ramp(.3, .8, m["neck"]))

    bar, black = plume(rgb("26221F"), tip=WHITE, tip_at=.72), plume(rgb("2A2522"), edge=rgb("8A8A5A"), band=.93, vane=.35)
    spec["cells"] = [plume(brown, edge=brown * 1.2), plume(pink), bar, plume(rgb("332B26"), edge=rgb("A08A6A")), black, black, plume(rgb("2A2624")), *[plume(brown)] * 3,
                     plume(rgb("2A2624"), half=WHITE), plume(brown)]
    spec["tail"]["outer"] = True
    return spec, painter(spec, coat(spec, (.0055, .003, .002), .0004, color))


def wagtail():
    grey, coal = rgb("8D9298"), BLACK * 1.3
    spec = perching(.088, seed=33, close=wagtails.profile, tail=dict(length=.078, width=.010, outer=True, spread=.07), wing=dict(above=rgb("4A4B4D"), span=.110), eye=scale((.530, .492, .033), .088))

    def color(t, silk, m):
        if "contour" in spec:
            return wagtails.colour(t, silk, m)
        c = mix(grey, WHITE, ramp(1.1, 1.5, m["turn"]))
        bib = ramp(.012, .022, m["f"]) * ramp(1.5, 1.9, m["turn"]) * ramp(1.05, .9, m["head"])
        c = mix(c, coal, bib)
        ef, eu, _ = spec["eye"]
        c = mix(c, coal, np.maximum(ramp(.4, .9, m["neck"]) * ramp(.8, .5, m["turn"]), 0) * ramp(ef + .008, ef - .002, m["f"]))
        face = ramp(.6, 1, m["head"]) * ramp(.65, .95, m["turn"]) * ramp(eu - .012, eu - .008, m["y"])
        return mix(c, WHITE, face)

    dark = plume(rgb("35363A"), edge=WHITE * .9, band=.86)
    spec["cells"] = [plume(grey), plume(WHITE), dark, dark, plume(rgb("35363A"), vane=.35), dark, plume(coal), *[plume(grey)] * 3, plume(WHITE), plume(grey)]
    return spec, painter(spec, coat(spec, (.0055, .003, .002), .0004, color))


def swallow():
    blue, rust = rgb("141C36"), rgb("6E2B1A")
    spec = perching(.080, seed=35,
                    tail=dict(length=.057, width=.012, spread=.24, fork=1.05, outer=False, count=12, base=.008),
                    wing=dict(span=.121, chord=.045, bend=.019, narrow=.21, sweep=1.42, curl=.02, tip=[(0, .24), (.5, .42), (1, .60)], above=rgb("141B30"), below=(.36, .30, .25)),
                    bill=dict(length=.011), leg=dict(toe=.010))

    def color(t, silk, m):
        c = mix(blue, rgb("D9C3A8"), ramp(1.45, 1.75, m["turn"]))
        throat = ramp(.4, .8, m["neck"]) * ramp(1.5, 1.8, m["turn"])
        c = mix(c, rust, throat)
        band = np.exp(-(((m["f"] - .026) / .006) ** 2)) * ramp(1.4, 1.8, m["turn"])
        return mix(c, blue * .8, band)

    gloss, wing = plume(blue, rough=.4), plume(rgb("1E2026"), vane=.33, point=3)
    spec["cells"] = [gloss, plume(rgb("D9C3A8")), gloss, gloss, wing, wing, plume(rgb("1B1E28"), vane=.4), *[gloss] * 5]
    return spec, painter(spec, coat(spec, (.005, .003, .002), .0003, color, .45, lambda m: ramp(1.6, 1.3, m["turn"]) * .5))


def chough():
    spec = perching(.215, seed=37, cell=.0062, soft=.010,
                    bill=dict(length=.034, color=rgb("E0A818"), way=(1, -.2)),
                    leg=dict(color=rgb("C8321A"), toe=.036), eye=scale((.530, .492, .025), .215),
                    tail=dict(length=.165, width=.030, spread=.16),
                    wing=dict(span=.33, chord=.155, bend=.035, narrow=.21, sweep=1.25, tip=[(0, .36), (.6, .52), (1, .42)], above=rgb("15151A"), below=(.035, .035, .04), outer=.5))
    ink = rgb("131318")
    color = lambda t, silk, m: ink * (.8 + .5 * t.id)[:, None]
    black = plume(ink, edge=ink * 1.7, rough=.45)
    long = plume(ink, vane=.33, point=3.5, rough=.45)
    spec["cells"] = [black] * 4 + [long, black, black, black, black, black, long, black]
    return spec, painter(spec, coat(spec, (.011, .006, .004), .0006, color, .48))


def hooded_gull(s):
    s.update(contour=.016, soft=.006, eye=(.109, .099, .0041), iris=rgb("2E1E19"),
             head=[(.093, .095, .025, .96), (.109, .095, .019, .94), (.121, .090, .011, .95)])
    s["bill"].update(root=(.118, .091), way=(1, -.16), length=.044, rough=.46,
                     shape=[(0, .005, .006, -.001, -.005), (.36, .0033, .0038, -.0008, -.0043),
                            (.84, .0024, .0024, -.0007, -.0028), (1, .0005, -.001, -.002, -.0025)])
    s["fold"].update(layers=[], tips=(-.066, .004), rise=-.06, reach=.161)
    s["tail"].update(roll=.39, cup=.065, spread=.36)
    s["wing"].update(finger=.91, narrow=.206, secondary=.208,
                     coverts={1: (part.BODY, part.COVERT, part.BODY), -1: (part.FLANK, part.SOFT, part.FLANK)})
    s["cells"][part.PRIMARY] = plume(rgb("929BA7"), half=rgb("4B4B4E"), edge=WHITE * .93,
                                     band=.94, tip=BLACK, tip_at=.92, vane=.28, point=3)
    s["cells"][part.OUTER] = plume(WHITE, half=rgb("C2C7CF"), tip=BLACK, tip_at=.88, vane=.29, point=3)
    s["cells"][part.SOFT] = plume(WHITE * .85, edge=WHITE, band=.90, fine=.08)


def gull():
    """Black-headed gull in its brown summer hood."""
    grey, hood = rgb("A2AAB4"), rgb("2B1A14")
    spec = perching(.205, seed=41, close=hooded_gull, cell=.0052, soft=.010,
                    bill=dict(length=.038, color=rgb("8E1C16"), way=(1, -.12), root=scale((.595, .448), .205)),
                    eye=scale((.525, .488, .023), .205), lid=WHITE * .9,
                    leg=dict(color=rgb("9C2018"), toe=.040, web=1, thick=.0035, joints=[scale(j, .205) for j in ((-.06, -.14, .10), (-.14, -.32, .11), (-.03, -.56, .11))]),
                    fold=dict(rise=.04, reach=.15, drop=.0),
                    tail=dict(length=.105, width=.026, spread=.24, count=12),
                    wing=dict(span=.46, chord=.115, bend=.055, narrow=.17, sweep=1.42, curl=-.02, tip=[(0, .22), (.6, .36), (1, .44)], above=grey, below=(.62, .63, .65), outer=.55, secondaries=16))

    def color(t, silk, m):
        c = mix(grey, WHITE, ramp(.95, 1.25, m["turn"] + ramp(-.05, -.09, m["f"]) * 2))
        c = mix(c, WHITE, ramp(.1, .4, m["neck"]))
        ef, eu, _ = spec["eye"]
        if "contour" in spec:
            f, y = m["f"], m["y"] + (silk - .5) * .004
            cap = ramp(.061, .067, y + .28 * (f - .092)) * ramp(.063, .071, f)
            c = mix(c, rgb("342421"), cap)
            rim = np.hypot((f - ef) / .0069, (y - eu) / .0059)
            arcs = np.exp(-((rim - 1) / .18)**2) * ramp(.002, .004, np.abs(y - eu))
            return mix(c, WHITE, arcs)
        edge = m["head"] + (m["f"] - ef) * 12 + ramp(eu, eu - .03, m["y"]) * .35
        c = mix(c, hood, ramp(.30, .55, edge))
        rim = np.hypot((m["f"] - ef + .003) / .0085, (m["y"] - eu) / .0075)
        return mix(c, WHITE, ramp(1.15, 1.0, rim) * ramp(ef + .002, ef - .001, m["f"]))

    pale, white = plume(grey, edge=grey * 1.1), plume(WHITE)
    spec["cells"] = [pale, white, pale, plume(grey, edge=WHITE), plume(grey * .95, tip=BLACK, tip_at=.86, vane=.35, point=3), plume(grey, edge=WHITE * .95, band=.9), white, pale, pale, pale,
                     plume(WHITE, tip=BLACK, tip_at=.84, vane=.33, point=3), pale]
    from plumage import web
    spec["cells"][part.WEB] = web(rgb("9C2018"))
    return spec, painter(spec, coat(spec, (.011, .006, .004), .0006, color))


def kite():
    """Red kite. Long pale hands with black fingers and a deep fork in the rust tail."""
    dark, warm, pale = rgb("372115"), rgb("A2582C"), rgb("B9B4A8")
    spec = perching(.30, seed=43, cell=.0080, soft=.014,
                    bill=dict(length=.036, color=rgb("24211F"), way=(1, -.35), rough=.3,
                              paint=lambda a, r, p: mix(rgb("22201E"), rgb("C9A640"), ramp(.42, .30, a)),
                              shape=[(0, .0085, .0125, -.003, -.009), (.4, .0070, .0100, -.003, -.009), (.75, .0042, .0050, -.004, -.0085), (1, .0008, -.010, -.0125, -.0126)]),
                    eye=scale((.530, .492, .024), .30), iris=rgb("8A6A35"), pupil=.5,
                    leg=dict(color=rgb("D0AE48"), toe=.055, thick=.0055, thigh=.028, joints=[scale(j, .30) for j in ((-.12, -.14, .10), (-.22, -.30, .11), (-.10, -.44, .11))]),
                    tail=dict(length=.224, width=.054, spread=.32, fork=.55, count=12, base=.020),
                    wing=dict(span=.792, chord=.245, bend=.075, thick=1.0, narrow=.165, sweep=1.40, curl=-.10, tip=[(0, .24), (.45, .38), (.75, .44), (1, .36)],
                              above=rgb("693E2B"), below=warm, rim=pale, rimmed=.29, outer=.56, secondaries=14,
                              paint=lambda c, r, a, top: mix(c, WHITE, (~top) * ramp(.5, .59, r) * ramp(.86, .73, r) * ramp(.86, .55, a))))

    def color(t, silk, m):
        c = mix(warm, dark, ramp(.75, .3, t.rim) * .8) * (.8 + .4 * t.id)[:, None]
        head = mix(pale * 1.05, dark, ramp(.48, .68, silk) * .8)
        c = mix(c, head, ramp(.2, .9, m["neck"]))
        ef, eu, _ = spec["eye"]
        return mix(c, dark * .7, np.exp(-(((m["f"] - ef + .012) / .016) ** 2 + ((m["y"] - eu + .002) / .007) ** 2)) * .8)

    barred = dict(bars=8, bar=rgb("241A14"))
    spec["cells"] = [plume(warm, dark=dark, edge=pale, band=.88), plume(warm, dark=dark), plume(rgb("3A2B21"), edge=rgb("5E4C3C"), band=.9), plume(dark, edge=warm),
                     # Inner primaries carry the pale window under the hand.
                     plume(WHITE * .70, tip=dark, tip_at=.76, vane=.35), plume(rgb("453427"), **barred), plume(rgb("B36130"), edge=warm * .7, band=.95), *[plume(dark)] * 3,
                     plume(rgb("231A15"), vane=.30, point=4, half=rgb("33261D")), plume(warm)]
    return spec, painter(spec, coat(spec, (.017, .009, .006), .0009, color))


def heron():
    grey, pale = rgb("505863"), np.array([.40, .40, .38])
    spec = dict(
        cell=.0072, soft=.012, seed=47, close=herons.profile, iris=rgb("D9B52A"), pupil=.45,
        body=[(-.215, -.075, .020, 1.2), (-.155, -.050, .050, 1.10), (-.040, .000, .096, 1.01), (.075, .065, .088, .95), (.120, .125, .050, .85)],
        neck=[(.162, .173, .033, .85), (.165, .228, .023, .85), (.113, .274, .019, .85), (.060, .324, .017, .85), (.067, .389, .0155, .85), (.115, .433, .019, .88)],
        head=[(.150, .455, .0260, .84), (.185, .457, .0205, .82), (.212, .453, .0120, .85)],
        bill=dict(root=(.208, .453), way=(1, -.116), length=.133, color=rgb("C98A2C"), rough=.35,
                  shape=[(0, .0085, .0115, -.001, -.0100), (.3, .0068, .0085, -.001, -.0080), (.7, .0040, .0045, -.001, -.0050), (1, .0006, .0002, -.0006, -.0014)],
                  paint=lambda a, r, p: mix(rgb("D0922E"), rgb("5B4A30"), ramp(.3, 1.6, r) * ramp(2.8, 1.6, r) * .5)),
        eye=(.182, .4610, .0068), lid=rgb("8A8A3A"),
        leg=dict(joints=[(-.030, -.060, .035), (-.075, -.250, .042), (-.030, -.470, .045)], thick=.0060, thigh=.019, toe=.085, web=0, hind=.75, color=rgb("6E6248")),
        fold=dict(shoulder=(.08, .09), out=.075, drop=-.42, length=.36, width=.16, tips=(-.120, -.010), step=.008, reach=.17, rise=-.48, count=7, cross=.15,
                  layers=[dict(start=(.095, .02), stop=(-.10, .105), rows=11, columns=9, length=.060, width=.042, cell=part.BODY, spread=1.6, lift=.002, down=.35),
                          dict(start=(.03, -.045), stop=(-.12, .03), rows=6, columns=5, length=.095, width=.040, cell=part.COVERT, lift=.004, down=.40),
                          dict(start=(-.03, -.01), stop=(-.15, .06), rows=5, columns=5, length=.150, width=.040, cell=part.TERTIAL, lift=.007, down=.45)]),
        tail=dict(root=(-.20, -.070), length=.155, width=.040, spread=.20, base=.024, rise=-.30, count=12),
        wing=dict(shoulder=(.08, .085, .055), span=.842, chord=.32, bend=.09, thick=1.0, narrow=.165, sweep=1.30, curl=.06, tip=[(0, .26), (.6, .36), (1, .30)],
                  above=grey, below=grey * .8, secondaries=16,
                  paint=lambda c, r, a, top: mix(c, mix(WHITE, BLACK, ramp(.40, .46, r) * .9), ramp(.88, .97, a))))
    ink = rgb("15171C")

    def color(t, silk, m):
        c = mix(grey, pale, ramp(1.5, 2.2, m["turn"]))
        neck = mix(rgb("85858A"), WHITE * .85, ramp(1.0, 1.9, m["turn"]))
        # Two broken black lines run down the front of the neck.
        stripe = np.exp(-(((m["turn"] - 2.72) / .16) ** 2)) * ramp(.40, .50, cloud(np.stack([m["s"] * 55, m["s"] * 0], -1), 5, 2)) * ramp(.05, .3, m["neck"])
        c = mix(c, mix(neck, ink, stripe * .95), ramp(.0, .25, m["neck"]))
        ef, eu, _ = spec["eye"]
        c = mix(c, WHITE, m["head"])
        brow = m["head"] * np.exp(-(((m["y"] - eu - .0105 - (ef - m["f"]) * .02) / .0055) ** 2)) * ramp(ef + .012, ef - .004, m["f"])
        if "contour" in spec:
            brow = m["head"] * ramp(.464, .473, m["y"] + .33 * (ef - m["f"]) + (silk - .5) * .006)
            brow *= ramp(.202, .182, m["f"]) * ramp(.002, .012, m["x"])
        return mix(c, ink, np.clip(brow * 1.4, 0, 1))

    def extras(bird):
        for x in (-1, 1):
            for i in range(2):  # long black plumes at the nape
                p = bird.skin.settle(side(.140 - .006 * i, .472, x * .010)[None])[0]
                bird.card(p, side(-1, -.30 - .12 * i) + [x * .06, 0, 0], [x * .3, 1, 0], .15 - .03 * i, .010, part.CREST, B["head"], .10, 6)
            for i in range(5):  # loose silver plumes over the breast and the back
                p = bird.onto(.125 - .008 * i, .115 - .014 * i, x)
                if p is not None:
                    bird.card(p, side(-.25, -1), [x, 0, .5], .14, .014, part.SOFT, B["body"], .05, 4)
                p = bird.onto(.0 - .02 * i, .080 - .010 * i, x)
                if p is not None:
                    bird.card(p + [x * .004, .004, 0], side(-1, -.45), [x, .8, 0], .19, .020, part.SOFT, B["fold"], .03, 5)

    spec["extras"] = extras
    slate = rgb("2A2E36")
    spec["cells"] = [plume(grey, edge=grey * 1.12, fine=.06), plume(pale), plume(grey, edge=grey * 1.2), plume(grey * .92, edge=grey * 1.25, band=.9), plume(slate, vane=.35, point=3),
                     plume(slate), plume(grey), plume(ink, point=6), plume(grey), plume(grey), plume(slate), crest(grey * 1.1, pale * 1.1)]
    return spec, painter(spec, coat(spec, (.020, .009, .006), .0010, color))


SPECIES = dict(Finch=finch, Wagtail=wagtail, Swallow=swallow, Chough=chough, Gull=gull, Kite=kite, Heron=heron)
