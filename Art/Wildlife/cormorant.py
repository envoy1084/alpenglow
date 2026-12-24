"""Great cormorant. Resting upright with the weight over the feet and tail below the pile top."""

import birds as part
from landbirds import coat
from patterns import mix, ramp, rgb
from plumage import painter, plume, web


def cormorant():
    carbon, bronze, black = rgb("181F23"), rgb("332F2B"), rgb("121416")
    amber, bone = rgb("BF7216"), rgb("AD9B77")
    spec = dict(
        cell=.0052, soft=.006, seed=61, iris=rgb("498C79"), pupil=.57,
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
        chin = ramp(.102, .130, f) * ramp(.322, .341, y) * ramp(.38, .355, y)
        c = mix(c, rgb("C8BFA5"), chin)
        return mix(c, amber, ramp(.119, .138, f) * ramp(.326, .352, y) * ramp(.372, .364, y))

    scale = plume(bronze, edge=black, band=.84)
    primary = plume(black, half=carbon, vane=.33, fine=.18)
    spec["cells"] = [scale, scale, scale, scale, primary, plume(carbon, edge=black, band=.91),
                     primary, scale, web(black)]
    return spec, painter(spec, coat(spec, (.018, .005, .0026), .00096, color, .52,
                                    shine=lambda m: (.14 + .08 * m["neck"]) * (1 - m["head"])))
