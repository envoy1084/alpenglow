"""Birds seen on the wing over the lake, from low passes to thermals over the ridge."""

import numpy as np

from landbirds import coat, perching, scale
from patterns import mix, ramp, rgb
from plumage import WHITE, painter, plume


def martin():
    """Eurasian crag martin. Pale throat, sooty axillaries and white windows across a square tail."""
    back, buff, smoke = rgb("68584D"), rgb("C9B9A3"), rgb("433933")
    spec = perching(.087, seed=137,
                    tail=dict(length=.046, width=.012, spread=.49, fork=.05, count=12, base=.007, outer=True),
                    wing=dict(span=.131, chord=.052, bend=.026, sweep=1.18, tip=[(0, .28), (.66, .44), (1, .485)],
                              above=back, below=smoke, narrow=.21),
                    bill=dict(length=.008), leg=dict(toe=.010))

    def color(t, silk, m):
        pale = mix(buff * .42, buff, ramp(-.025, .04, m["f"]))
        return mix(back, pale, ramp(1.40, 1.75, m["turn"]))

    brown = plume(back, edge=back * 1.25)
    long = plume(smoke, vane=.33, point=3)
    spec["cells"] = [brown, plume(buff), brown, brown, long, long, plume(smoke, bars=1, bar=WHITE, mid=WHITE), *[brown] * 3, long, brown]
    return spec, painter(spec, coat(spec, (.005, .003, .002), .0003, color))


def swift():
    """Alpine swift. A white throat and belly divided by the dark breast band."""
    coffee, grey = rgb("483E35"), rgb("635951")
    spec = perching(.129, seed=139, tail=dict(length=.062, width=.016, spread=.32, fork=.44, count=10, base=.009),
                    wing=dict(span=.202, chord=.059, bend=.043, narrow=.245, sweep=1.06, curl=.02,
                              tip=[(0, .20), (.54, .38), (1, .62)], above=coffee, below=grey),
                    leg=dict(toe=.010, joints=[(-.002, -.015, .010), (-.012, -.030, .012), (.002, -.038, .012)]),
                    bill=dict(length=.009, way=(1, -.22)))

    def color(t, silk, m):
        band = ramp(.021, .027, m["f"]) * ramp(.047, .041, m["f"])
        white = ramp(-.060, -.044, m["f"]) * ramp(1.40, 1.88, m["turn"]) * (1 - band)
        return mix(coffee, WHITE * .90, white)

    brown = plume(coffee, edge=grey)
    long = plume(coffee, vane=.38, point=3.2, edge=grey, band=.96)
    spec["cells"] = [brown, plume(WHITE), brown, brown, long, long, long, *[brown] * 5]
    return spec, painter(spec, coat(spec, (.006, .003, .002), .0004, color))


def kingfisher():
    """Common kingfisher. Short tail, heavy straight bill and a narrow electric blue streak on the back."""
    teal, blue, orange = rgb("075A69"), rgb("15B5D0"), rgb("C86D25")
    spec = perching(.095, seed=149,
                    head=[(.042, .045, .017, .98), (.052, .045, .014, .94), (.059, .044, .008, .91)],
                    eye=(.052, .0465, .0030), pupil=.84, iris=rgb("341A0D"),
                    tail=dict(length=.025, width=.010, spread=.22, base=.005),
                    wing=dict(span=.103, chord=.054, bend=.010, inner=.58, narrow=.22, sweep=1.32,
                              tip=[(0, .34), (.6, .48), (1, .37)], above=teal, below=rgb("556462")),
                    bill=dict(root=(.059, .044), length=.037, way=(1, -.035), color=rgb("242328")),
                    leg=dict(color=rgb("BC3B17"), toe=.008, thick=.0014, joints=[(-.003, -.010, .009), (-.010, -.022, .009), (.002, -.031, .009)]))

    def color(t, silk, m):
        f, u, a = m["f"], m["y"], m["turn"]
        back = mix(teal, blue, ramp(.78, .16, a) * (1 - m["neck"]))
        breast = mix(orange, WHITE, m["neck"] * ramp(1.75, 2.3, a))
        c = mix(back, breast, ramp(1.32, 1.68, a))
        cheek = ramp(.049, .045, u) * ramp(.035, .039, u) * ramp(.026, .034, f) * ramp(.055, .050, f)
        return mix(c, mix(WHITE, orange, ramp(.038, .041, f)), cheek)

    cover = plume(teal, tip=blue, tip_at=.88, rough=.43)
    long = plume(rgb("243D4D"), half=teal * .6, vane=.33, point=3, rough=.48)
    spec["cells"] = [cover, plume(orange), cover, cover, long, long, plume(blue), *[cover] * 5]
    return spec, painter(spec, coat(spec, (.004, .0025, .0018), .0003, color, .5, lambda m: .6 * ramp(1.5, .6, m["turn"])))


def raven():
    """A long wedge tail, a deep arched bill and long separated outer primaries."""
    ink, sheen = rgb("17171C"), rgb("28283B")
    spec = perching(.345, seed=151, cell=.009, soft=.015, eye=scale((.530, .492, .022), .345),
                    bill=dict(length=.070, color=ink, way=(1, -.12),
                              shape=[(0, .016, .023, -.002, -.015), (.52, .012, .016, -.002, -.013),
                                     (.83, .007, .008, -.003, -.009), (1, .001, -.006, -.008, -.009)]),
                    leg=dict(color=ink, toe=.053), tail=dict(length=.185, width=.049, spread=.46, fork=-.39),
                    wing=dict(span=.558, chord=.240, bend=.055, narrow=.163, sweep=1.28,
                              tip=[(0, .30), (.68, .50), (1, .345)], above=ink, below=sheen, outer=.6))

    def color(t, silk, m):
        return mix(ink, sheen, t.id * .5 * ramp(2, .6, m["turn"]))

    dark = plume(ink, edge=sheen, rough=.43)
    long = plume(ink, half=sheen * .60, vane=.34, point=3.5, rough=.48)
    spec["cells"] = [dark] * 4 + [long, dark, dark, dark, dark, dark, long, dark]
    return spec, painter(spec, coat(spec, (.014, .007, .005), .0008, color, .50))


def eagle():
    """Adult golden eagle. Broad secondaries, fingered hands and a pale golden nape."""
    dark, umber, gold = rgb("2F241E"), rgb("50392A"), rgb("AC7C48")
    spec = perching(.47, seed=157, cell=.011, soft=.020, eye=scale((.530, .492, .022), .47), pupil=.57, iris=gold,
                    bill=dict(length=.058, color=dark, way=(1, -.24),
                              paint=lambda a, r, p: mix(rgb("25232A"), rgb("BE8A2C"), ramp(.47, .33, a)),
                              shape=[(0, .016, .025, -.005, -.019), (.43, .014, .021, -.005, -.017),
                                     (.75, .009, .012, -.007, -.015), (1, .001, -.017, -.022, -.023)]),
                    leg=dict(color=rgb("A7873C"), toe=.080, thick=.011, thigh=.052,
                             joints=[(-.052, -.072, .041), (-.102, -.144, .041), (-.045, -.199, .041)]),
                    tail=dict(length=.290, width=.078, spread=.44, fork=-.19, count=12, base=.035),
                    wing=dict(span=.94, chord=.385, bend=.080, narrow=.137, sweep=1.34, curl=-.08,
                              tip=[(0, .295), (.63, .509), (.82, .461), (1, .312)], above=umber, below=dark,
                              rim=gold * .58, rimmed=.32, outer=.55, primaries=10, secondaries=17))

    def color(t, silk, m):
        c = mix(dark, umber, t.rim) * (.74 + .48 * t.id)[:, None]
        nape = ramp(.13, .18, m["f"]) * ramp(.245, .20, m["f"]) * ramp(1.68, .72, m["turn"])
        return mix(c, gold, (.36 + .52 * silk) * nape)

    cover = plume(umber, dark=dark, edge=gold * .65, band=.90)
    barred = plume(rgb("514D49"), tip=dark, tip_at=.68, bars=8, bar=dark)
    finger = plume(rgb("211916"), vane=.32, point=4, half=dark)
    spec["cells"] = [cover] * 4 + [barred, barred, barred, cover, cover, cover, finger, cover]
    return spec, painter(spec, coat(spec, (.023, .014, .008), .0012, color))


SPECIES = dict(CragMartin=martin, AlpineSwift=swift, Kingfisher=kingfisher, Raven=raven, GoldenEagle=eagle)
