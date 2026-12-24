"""Great cormorant. Resting upright with the weight over the feet and tail below the pile top."""

import numpy as np

import birds as part
from landbirds import coat
from patterns import mix, ramp, rgb
from plumage import painter, plume, web


def cormorant():
    carbon, bronze, black = rgb("181F23"), rgb("332F2B"), rgb("121416")
    amber, bone = rgb("BF7216"), rgb("AD9B77")
    spec = dict(
        cell=.0052, soft=.006, seed=61, close=profile, iris=rgb("498C79"), pupil=.57,
        body=[(-.149, -.136, .029, 1.18), (-.108, -.09, .061, 1.2), (-.027, -.022, .097, 1.06),
              (.052, .061, .101, .99), (.100, .146, .071, .98)],
        neck=[(.110, .193, .042, .94), (.076, .251, .032, .88), (.063, .309, .029, .86), (.087, .351, .036, .91)],
        head=[(.118, .367, .039, .91), (.149, .363, .025, .88), (.173, .358, .015, .92)],
        bill=dict(root=(.162, .358), way=(1, .096), length=.103, rough=.31, color=bone,
                  shape=[(0, .013, .015, -.001, -.017), (.25, .009, .009, -.002, -.010),
                         (.76, .007, .007, -.002, -.007), (.91, .006, .005, -.004, -.010),
                         (.97, .004, .002, -.010, -.012), (1, .001, -.013, -.018, -.019)],
                  paint=lambda a, r, p: mix(amber, bone, ramp(.04, .42, a))),
        eye=(.144, .367, .0074),
        leg=dict(joints=[(-.052, -.066, .040), (-.064, -.151, .051), (-.006, -.221, .054)],
                 thick=.008, thigh=.026, toe=.096, web=1, hind=.31, color=black),
        fold=dict(shoulder=(.066, .120), out=.072, drop=-.81, length=.383, width=.153,
                  tips=(-.091, -.054), step=.005, reach=.217, rise=-.73,
                  layers=[dict(start=(.079, .028), stop=(-.126, .118), rows=16, columns=9, length=.066,
                               width=.033, cell=part.BODY, down=.81, spread=1.31),
                          dict(start=(.026, -.064), stop=(-.126, .027), rows=14, columns=7, length=.091,
                               width=.03, cell=part.COVERT, down=.85, lift=.003)]),
        tail=dict(root=(-.129, -.115), length=.216, width=.039, base=.027, rise=-.76, spread=.33, count=14),
        wing=dict(shoulder=(.065, .121, .070), span=.625, chord=.233, bend=.056, thick=1., narrow=.206,
                  tip=[(0, .235), (.77, .385), (1, .329)], above=bronze, below=carbon, secondaries=17))

    def color(tiles, silk, m):
        y, f = m["y"] + (silk - .5) * .008, m["f"]
        c = mix(carbon, bronze, ramp(.91, .25, m["turn"]) * (1 - m["neck"]))
        if "contour" in spec:
            # A pale crescent surrounds the yellow gular pouch. Leave the crown and eye dark.
            corner = np.hypot((f - .145) / .043, (y - .350 - .2 * (f - .145)) / .016)
            c = mix(c, rgb("B29B7D"), ramp(1.20, .81, corner) * (.68 + .32 * silk))
            gape = np.hypot((f - .158) / .029, (y - .355 - .36 * (f - .158)) / .008)
            return mix(c, rgb("B57914"), ramp(1.18, .68, gape))
        chin = ramp(.102, .130, f) * ramp(.322, .341, y) * ramp(.38, .355, y)
        c = mix(c, rgb("C8BFA5"), chin)
        return mix(c, amber, ramp(.119, .138, f) * ramp(.326, .352, y) * ramp(.372, .364, y))

    scale = plume(bronze, edge=black, band=.84)
    primary = plume(black, half=carbon, vane=.33, fine=.18)
    spec["cells"] = [scale, scale, scale, scale, primary, plume(carbon, edge=black, band=.91),
                     primary, scale, web(black)]
    return spec, painter(spec, coat(spec, (.018, .005, .0026), .00096, color, .52,
                                    shine=lambda m: (.14 + .08 * m["neck"]) * (1 - m["head"])))


def profile(s):
    s.update(contour=.031, eye=(.139, .366, .0058),
             neck=[(.104, .188, .046, .96), (.067, .246, .036, .91),
                   (.053, .302, .032, .89), (.079, .345, .035, .93)],
             head=[(.111, .363, .038, .91), (.145, .364, .025, .86), (.171, .360, .012, .92)])
    s["bill"].update(root=(.154, .359), length=.112, way=(1, .164), rough=.48)
    s["fold"]["layers"] = []
    s["tail"].update(roll=.65, cup=.14)
    # The bronze belongs to the back of the wing. The camera on the pile sees the underwing too.
    s["wing"].update(above=rgb("282729"), below=rgb("1E2024"), thick=1.05, finger=.51,
                     secondary=.145, inner=.76, narrow=.175, curl=-.084,
                     leading=[(0, .11), (.14, .20), (.27, .14), (.37, .05), (.46, -.038),
                              (.51, -.006), (.58, .095), (.69, .15), (.83, .06)],
                     coverts={1: (part.BODY, part.COVERT, part.TERTIAL),
                              -1: (part.FLANK, part.CREST, part.FLANK)})
    ink = rgb("101115")
    s["cells"][part.BODY] = plume(rgb("302F2E"), edge=ink, band=.78, fine=.18, split=.58)
    s["cells"][part.COVERT] = plume(rgb("2A2929"), edge=ink, band=.83, fine=.16)
    s["cells"][part.TERTIAL] = plume(rgb("282729"), edge=ink, band=.89, fine=.16)
    s["cells"][part.FLANK] = plume(rgb("25252A"), edge=ink, band=.79, fine=.16)
    s["cells"][part.CREST] = plume(rgb("242329"), edge=ink, band=.83, fine=.19)
    s["cells"][part.PRIMARY] = plume(rgb("16161A"), half=rgb("232329"), vane=.29,
                                     point=1.8, edge=ink, band=.92, fine=.19, split=.42)
    s["cells"][part.SECONDARY] = plume(rgb("292629"), half=rgb("1A1B20"), dark=rgb("302E32"),
                                       edge=ink, band=.83, fine=.20, split=.51)
