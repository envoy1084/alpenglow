"""Near mallard profiles and the downy markings of a young mallard."""

import numpy as np

import birds as part
from patterns import mix, ramp, rgb
from plumage import plume, web


def adult(s):
    s.update(contour=.020, eye=(.177, .1625, .0047),
             neck=[(.127, .063, .042, 1.), (.133, .090, .029, 1.),
                   (.132, .119, .028, .97), (.140, .142, .032, .98)],
             head=[(.161, .160, .036, .97), (.184, .157, .028, .96), (.201, .149, .013, .96)])
    # The upper mandible rises between the lores. The flat spatulate nail touches the lower one.
    s["bill"].update(root=(.188, .151), way=(1, -.29), length=.085, rough=.46)
    s["bill"]["shape"] = [(t, x * 1.12, h * (1.52 if t < .23 else 1.27), g, b)
                          for t, x, h, g, b in s["bill"]["shape"]]
    s["leg"]["color"] = rgb("89421E")
    s["cells"][part.WEB] = web(s["leg"]["color"])
    if "extras" not in s:
        # Broad pale edges enclose a second broken buff crescent in each scapular.
        s["cells"][part.BODY] = plume(rgb("584539"), edge=rgb("BDA68D"), band=.83, dark=rgb("362A25"),
                                      mid=rgb("977E67"), split=.32, fine=.17, point=2)
        s["cells"][part.FLANK] = plume(rgb("674F3F"), edge=rgb("BBAB96"), dark=rgb("3B2C24"), band=.76,
                                       mid=rgb("886D59"), split=.48, fine=.19, point=1.7)
        s["cells"][part.TERTIAL] = plume(rgb("463B36"), edge=rgb("C4B390"), band=.86, fine=.2, point=2)
    # Leave a sliver of the blue speculum between tertials and flank.
    s["fold"].update(tips=(-.102, .077), reach=.129, rise=-.005,
                     layers=[dict(start=(.074, .052), stop=(-.081, .099), rows=8, columns=5,
                                  length=.060, width=.023, cell=part.BODY, spread=1.2, down=-.14, lift=.003, hug=1),
                             dict(start=(.074, .003), stop=(-.137, .046), rows=11, columns=4,
                                  length=.046, width=.020, cell=part.FLANK, down=-.34, lift=.0022, hug=1),
                             dict(start=(-.072, .051), stop=(-.075, .056), rows=1, columns=2,
                                  length=.057, width=.017, cell=part.MIRROR, lift=.002, hug=1),
                             dict(start=(-.034, .060), stop=(-.083, .093), rows=4, columns=4,
                                  length=.089, width=.023, cell=part.TERTIAL, lift=.004, hug=1)])


def chick(s):
    s.update(contour=.007, chick=True, eye=(.062, .052, .0028),
             neck=[(.031, .021, .018, 1.), (.036, .029, .017, 1.),
                   (.042, .038, .016, 1.), (.046, .044, .016, 1.)],
             head=[(.053, .049, .019, .98), (.064, .049, .013, .97), (.071, .046, .007, 1.)])
    s["body"] = [(f, y - .004, r, w) for f, y, r, w in s["body"]]
    s["bill"].update(root=(.066, .046), length=.034, way=(1, -.33), color=rgb("382B20"), rough=.46)
    s["bill"]["shape"] = [(t, w, h * 1.45, g, b * 1.12) for t, w, h, g, b in s["bill"]["shape"]]
    s["tail"].update(rise=.14, length=.013)


def markings(f, y, fluff):
    y = y + (fluff - .5) * .006
    warm, soot = rgb("E9C680"), rgb("211814")
    side = ramp(-.004, .007, y + .004 * np.sin(140 * f))
    shoulder = np.exp(-((f - .007) / .007)**2 - ((y - .014) / .006)**2)
    rump = np.exp(-((f + .028) / .011)**2 - ((y - .022) / .007)**2)
    flank = mix(warm, soot, side * (1 - .87 * (shoulder + rump)))
    crown = ramp(.058, .061, y + .13 * (f - .058))
    stripe = np.exp(-((y - .052 + (f - .061) * .13) / .0034)**2)
    cheek = np.exp(-((y - .046) / .0024)**2 - ((f - .048) / .009)**2)
    face = mix(warm, rgb("211710"), np.maximum.reduce([crown, stripe * ramp(.031, .045, f), .86 * cheek]))
    return mix(flank, face, ramp(.016, .031, f) * ramp(.014, .031, y))
