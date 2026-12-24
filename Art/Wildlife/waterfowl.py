"""Measurements and plumage of the birds that swim, as they look in mid July."""

import numpy as np

import birds as part
import coots
import grebes
import mallards
import swan as mute
from birds import B, Bird
from patterns import cloud, mix, noise, ramp, rgb
from plumage import WHITE, blank, contour, crest, down, painter, plume, web
from surface import side, unit

BLACK = np.array([0.012, 0.011, 0.011])


def along_of(spec, *names):
    """Metres along the spine to the start of the neck and the head."""
    chain = spec["body"] + spec["neck"] + spec["head"]
    run = np.concatenate([[0], np.cumsum([np.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(chain, chain[1:])])])
    return run[len(spec["body"]) - 1], run[len(spec["body"]) + len(spec["neck"]) - 1], run[-1]


def sizes(spec, body, neck, head):
    """Feather pitch along the spine, from large on the body to tiny on the face."""
    n, h, end = along_of(spec)
    return lambda s: np.interp(s, [0, n * 0.8, n + (h - n) * 0.3, h, end], [body, body * 0.85, neck, head, head * 0.8])


def girths(spec):
    chain = spec["body"] + spec["neck"] + spec["head"]
    run = np.concatenate([[0], np.cumsum([np.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(chain, chain[1:])])])
    return lambda s: np.interp(s, run, [c[2] * (1 + c[3]) / 2 for c in chain])


# Mallard

def mallard_skin(spec):
    dark, buff, brown = rgb("2E2219"), rgb("B08E68"), rgb("6B4C33")

    def skin(t):
        n, h, end = along_of(spec)
        tiles = contour(t, sizes(spec, 0.015, 0.0065, 0.0035), girths(spec), 0.9)
        look = blank(t, brown, 0.72)
        s, y, f = t["along"], t["place"][:, 1], -t["place"][:, 2]
        body = ramp(n + 0.055, n + 0.02, s)
        middle = ramp(0.75, 0.40, tiles.rim + (tiles.barbs() - 0.5) * 0.3)
        base = mix(buff, brown, 0.35 + 0.3 * tiles.id)
        c = mix(base, dark, middle * (0.72 + 0.2 * tiles.id))
        # Paler, finer spots on the breast and belly.
        c = mix(c, mix(rgb("765A43"), dark, middle * 0.55), ramp(0.03, 0.10, f) * body * 0.8)
        c = mix(c, c * 1.25 + 0.03, ramp(0.02, -0.03, y) * body)
        # Neck and head: buff with fine dark streaks, dark crown and a line through the eye.
        streak = down(t, 0.0012)
        face = mix(rgb("85694E"), dark, ramp(0.42, 0.66, streak) * 0.75)
        c = mix(face, c, body)
        ef, eu, _ = spec["eye"]
        on_head = ramp(h - 0.02, h + 0.004, s)
        crown = on_head * ramp(eu + 0.006, eu + 0.016, y + (streak - 0.5) * 0.01)
        line = on_head * np.exp(-(((y - eu + 0.10 * (ef - f)) / 0.0045) ** 2)) * ramp(ef + 0.045, ef + 0.02, f)
        c = mix(c, dark * (0.8 + streak[:, None] * 0.6), np.maximum(crown * 0.85, line * 0.9))
        throat = on_head * ramp(eu - 0.018, eu - 0.028, y)
        c = mix(c, rgb("8F7354"), throat * 0.8)
        if "contour" in spec:
            c = c * [.81, .93, 1.14] + (.015 * streak)[:, None]
        c *= (0.84 + 0.32 * tiles.barbs())[:, None]
        look["color"] = c
        look["height"] = tiles.height * np.interp(s, [0, n, h], [0.0012, 0.0005, 0.0002]) + streak * 0.0003 * (1 - body)
        return look

    return skin


DUCK_BILL = [(0, .0100, .0125, -.0055, -.0110), (.22, .0095, .0085, -.0055, -.0102), (.5, .0100, .0042, -.0050, -.0085), (.78, .0118, .0022, -.0042, -.0066),
             (.94, .0105, .0010, -.0044, -.0060), (1, .0050, -.0012, -.0045, -.0052)]


def mallard(drake, eclipse=False):
    def bill(along, turn, place):
        if drake:
            c = mix(rgb("9A9430"), rgb("6F7A2C"), cloud(place * 160))
        else:
            c = mix(rgb("C0713A"), rgb("33291E"), ramp(0.42, 0.62, cloud(place * 130)) * ramp(0.95, 0.75, along) * (np.sin(turn) > -0.1))
            if "contour" in spec:
                c = mix(c, rgb("312727"), ramp(.05, .66, np.sin(turn)) * ramp(.96, .56, along))
        return mix(c, rgb("1C1712"), ramp(0.93, 0.96, along))

    spec = dict(
        cell=.0038, soft=.0046, seed=3 + drake, close=mallards.adult,
        body=[(-.185, .052, .016, 1.5), (-.125, .044, .044, 1.38), (-.05, .030, .068, 1.24), (.045, .014, .070, 1.18), (.105, .017, .071, 1.10)],
        neck=[(.129, .066, .035, 1.0), (.132, .092, .024, .94), (.132, .117, .024, .92), (.144, .142, .030, .93)],
        head=[(.165, .162, .035, .88), (.185, .157, .026, .88), (.200, .150, .0135, .96)],
        bulges=[((.143, .143), (.176, .142), .019, .016, 1.05, "head")],
        bill=dict(root=(.193, .152), way=(1, -.29), length=.080, shape=DUCK_BILL, color=(0.4, 0.3, 0.05), paint=bill, rough=.36),
        eye=(.1745, .1625, .0058), iris=(.016, .008, .005), pupil=.62,
        leg=dict(joints=[(-.03, .0, .045), (-.060, -.063, .05), (-.025, -.105, .05)], thick=.0045, thigh=.014, toe=.058, web=1, hind=.2,
                 color=rgb("D06A25")),
        fold=dict(shoulder=(.07, .06), out=.05, drop=-.02, length=.24, width=.09, tips=(-.085, .078), step=.0045, reach=.115, rise=.06,
                  layers=[dict(start=(.07, .044), stop=(-.085, .092), rows=10, columns=6, length=.055, width=.021, cell=part.BODY, down=-.10, spread=1.4, lift=.0005),
                          dict(start=(.070, -.022), stop=(-.14, .052), rows=14, columns=5, length=.042, width=.027, cell=part.FLANK, bone="body", spread=1.2),
                          dict(start=(-.055, .034), stop=(-.075, .052), rows=2, columns=3, length=.050, width=.022, cell=part.MIRROR, lift=.001),
                          dict(start=(-.045, .050), stop=(-.085, .100), rows=3, columns=4, length=.095, width=.030, cell=part.TERTIAL, lift=.004)]),
        tail=dict(root=(-.170, .052), length=.098, width=.022, spread=.42, base=.022, rise=.10, count=14, outer=True, fork=-.2),
        wing=dict(shoulder=(.060, .058, .045), span=.42, chord=.13, bend=.050, thick=1.0, narrow=.19, curl=-.03, tip=[(0, .22), (.8, .36), (1, .36)],
                  above=rgb("5E4A3A"), below=(.45, .43, .40), rim=rgb("A98F70")))
    brown, dark, buff = rgb("6B4F38"), rgb("2B2019"), rgb("BD9C74")
    warm = rgb("9A7350")
    spec["cells"] = [plume(rgb("715238"), dark=dark, mid=warm, band=.90, edge=rgb("99775A")), plume(rgb("84654A"), dark=dark, mid=buff, edge=rgb("AC8D65"), band=.88),
                     plume(rgb("5E4B3C"), edge=rgb("A08667"), band=.86), plume(rgb("56432F"), dark=rgb("3A2C20"), edge=rgb("A78C69"), band=.88),
                     plume(rgb("4A3D31"), half=rgb("5E4E3F"), edge=rgb("7E6B56"), band=.93, vane=.32, point=3), plume(rgb("6A5A4B"), tip=WHITE * .9, tip_at=.92),
                     plume(rgb("8A6C4E"), dark=dark, mid=buff, edge=rgb("D8C3A2"), band=.80), crest(dark, brown), web(rgb("C4642A")),
                     speculum, plume(rgb("D9CCB4"), edge=WHITE, band=.7), plume(rgb("8B745C"))]
    if drake and not eclipse:
        from drake import breeding_drake
        return breeding_drake(spec, speculum)
    return spec, painter(spec, mallard_skin(spec))


def speculum(u, v):
    """Violet blue mirror between black and white bars."""
    c, cover, height, rough = plume(rgb("2A3A9A"), point=5)(u, v)
    c = mix(c, rgb("4A2F96"), ramp(.3, .7, u) * .5)
    c = mix(c, BLACK, ramp(.74, .77, v))
    c = mix(c, WHITE, ramp(.87, .90, v))
    return c, cover, height, rough * 0 + .34


def duckling():
    yellow, brown = rgb("B0955A"), rgb("3B2C1D")
    spec = dict(
        cell=.0021, soft=.0030, seed=5, close=mallards.chick,
        body=[(-.056, .022, .010, 1.2), (-.035, .018, .024, 1.18), (0, .013, .030, 1.1), (.028, .018, .024, 1.05)],
        neck=[(.036, .036, .0170, 1), (.042, .050, .0132, 1), (.045, .062, .0118, 1), (.048, .073, .0126, .96)],
        head=[(.053, .0870, .0196, .94), (.0645, .0840, .0138, .92), (.071, .0808, .0070, 1)],
        bill=dict(root=(.0715, .0805), way=(1, -.14), length=.022, shape=[(a, b * .58, c * .50, d * .50, e * .50) for a, b, c, d, e in DUCK_BILL], color=rgb("6A5A4C")),
        eye=(.0640, .0905, .0038), pupil=.8,
        leg=dict(joints=[(-.01, 0, .016), (-.02, -.02, .018), (-.006, -.034, .018)], thick=.002, thigh=.006, toe=.022, web=1, hind=.2, color=rgb("55503C")),
        fold=dict(shoulder=(.02, .03), out=.018, drop=-.1, length=.03, width=.014, tips=(0, .02), step=.002, reach=.018, rise=-.1, count=0, layers=[]),
        tail=dict(root=(-.055, .023), length=.018, width=.010, spread=.3, base=.005, rise=.3, count=5),
        wing=dict(shoulder=(.012, .02, .012), span=.03, chord=.014, bend=.004, thick=1, narrow=.3, tip=[(0, .3), (1, .3)], above=brown, below=yellow, primaries=2, secondaries=2))

    def skin(t):
        n, h, end = along_of(spec)
        fluff = cloud(t["place"] * [500, 500, 160], 4)
        s, y, f = t["along"], t["place"][:, 1], -t["place"][:, 2]
        back = ramp(1.5, .9, np.abs(t["round"]) + (fluff - .5) * .9)
        # Two pale spots each side of a brown back.
        spots = np.exp(-(((np.abs(t["round"]) - .8) / .3) ** 2)) * (np.exp(-(((f + .038) / .006) ** 2)) + np.exp(-(((f - .008) / .007) ** 2)))
        c = mix(yellow, brown, back * (1 - np.clip(spots, 0, 1) * .85) * ramp(h + .02, h - .01, s - back * .04))
        # A clean yellow face, a dark stripe from bill to nape through the eye and a dark cap.
        face = ramp(h - .012, h, s)
        c = mix(c, rgb("D2B25C"), face * .8)
        line = np.exp(-(((y - .0893 - (f - .06) * .05) / .0021) ** 2))
        c = mix(c, brown * .7, np.maximum(line, ramp(.0968, .0995, y)) * face * .95)
        if "contour" in spec:
            c = mallards.markings(f, y, fluff)
        look = blank(t, yellow, .9)
        look["color"] = c * (.6 + .8 * fluff)[:, None]
        look["height"] = fluff * .0009
        return look

    tuft = plume(brown, edge=yellow, split=1.0)
    spec["cells"] = [tuft] * 8 + [web(rgb("55503C"))] + [tuft] * 3
    return spec, painter(spec, skin)


# Great crested grebe

def grebe(winter=False):
    spec = dict(
        cell=.0037, soft=.004, seed=8, close=grebes.profile, iris=rgb("B0200E"), pupil=.36,
        body=[(-.200, .014, .017, 1.5), (-.135, .013, .041, 1.45), (-.04, .010, .064, 1.36), (.045, .003, .059, 1.25), (.095, .012, .042, 1.10)],
        neck=[(.110, .045, .0265, .98), (.109, .085, .0185, .92), (.096, .116, .016, .9), (.084, .148, .019, .9), (.086, .178, .023, .9)],
        head=[(.108, .201, .028, .84), (.132, .201, .020, .78), (.149, .197, .011, .85)],
        bill=dict(root=(.148, .197), way=(1, -.18), length=.078, color=rgb("8C4A3E"), rough=.4,
                  shape=[(0, .0052, .0062, -.0008, -.0060), (.3, .0036, .0044, -.0008, -.0048), (.7, .0020, .0020, -.0008, -.0030), (1, .0004, -.0002, -.0006, -.0010)],
                  paint=lambda a, r, p: mix(rgb("A8705E"), rgb("3B2A26"), np.maximum(ramp(.6, 1.6, r) * ramp(2.6, 1.6, r) * .8, ramp(1, .4, a) * .2))),
        eye=(.128, .204, .0051),
        leg=dict(joints=[(-.10, -.01, .03), (-.135, -.05, .04), (-.13, -.105, .05)], thick=.005, thigh=.013, toe=.062, web=2, hind=.15, color=rgb("5C6650")),
        fold=dict(shoulder=(.05, .035), out=.045, drop=-.01, length=.20, width=.075, tips=(-.085, .048), step=.003, reach=.06, rise=.04, count=4,
                  layers=[dict(start=(.068, .008), stop=(-.105, .060), rows=15, columns=8, length=.034, width=.021, cell=part.BODY, spread=1.4, lift=.001),
                          dict(start=(.066, -.022), stop=(-.135, .014), rows=15, columns=5, length=.038, width=.015, cell=part.FLANK, bone="body")]),
        tail=dict(root=(-.19, .018), length=.031, width=.016, spread=.7, base=.012, rise=.35, count=8),
        wing=dict(shoulder=(.050, .032, .040), span=.384, chord=.095, bend=.045, thick=1.0, narrow=.19, tip=[(0, .20), (.8, .32), (1, .32)],
                  above=rgb("4A3E36"), below=(.66, .64, .60), paint=lambda c, r, a, top: mix(c, WHITE, top * np.maximum(ramp(.85, .95, a), ramp(.25, .15, a)))))
    rust, dark = rgb("A35A2B"), rgb("2A231F")
    if winter:
        rust, dark = rgb("99918D"), rgb("35373A")

    def skin(t):
        n, h, end = along_of(spec)
        s, y, f, turn = t["along"], t["place"][:, 1], -t["place"][:, 2], np.abs(t["round"])
        tiles = contour(t, sizes(spec, .012, .0045, .003), girths(spec), .8)
        silk = down(t, .001)
        look = blank(t, WHITE, .62)
        body = ramp(n + .045, n + .01, s)
        back = mix(rgb("4D4038"), dark, ramp(.8, .4, tiles.rim)) * (0.8 + .4 * tiles.id)[:, None]
        flank = mix(rust, rgb("B98F68"), ramp(.35, .75, cloud(np.stack([s * 60, turn * 5], -1), 2)))
        if "contour" in spec:
            flank = mix(flank, rgb("9C9B97") if winter else rgb("402F28"), .76)
        c = mix(back, flank, ramp(.028, .012, y + (tiles.id - .5) * .012))
        c = mix(c, WHITE, ramp(.0, -.02, y))
        c = mix(c, WHITE * .97, ramp(.075, .10, f + (1.7 - turn) * -.03) * ramp(1.0, 1.5, turn))
        # White fore-neck and cheeks, dark hind-neck.
        neck = mix(dark * 1.3, WHITE, ramp(.55, 1.15, turn + (silk - .5) * .4 - .9 * ramp(h - .07, h - .02, s)))
        c = mix(neck, c, body)
        ef, eu, _ = spec["eye"]
        on_head = ramp(h - .012, h + .004, s)
        face = mix(WHITE, BLACK, ramp(eu + .003, eu + .008, y + (silk - .5) * .003))
        c = mix(c, face, on_head)
        lore = np.hypot((f - ef - .010) / .013, (y - eu + .0015) / .0030)
        c = mix(c, rgb("6A3324"), on_head * ramp(1.2, .7, lore))
        # The ruff: chestnut that darkens to a black rim behind the cheek.
        away = np.hypot(f - (ef - .012), (y - (eu - .006)) * .9)
        ruff = ramp(.012, .020, away) * ramp(h - .055, h - .025, s) * ramp(ef - .004, ef - .012, f)
        c = mix(c, mix(rgb("723716"), BLACK, ramp(.022, .038, away)), ruff * ramp(.35, .7, turn))
        if winter:
            cap = ramp(.207, .214, y + silk * .004) * ramp(.157, .135, f)
            pale = mix(WHITE, dark, np.maximum(cap, ramp(.105, .077, f) * ramp(1.4, .55, turn)))
            c = mix(c, pale, ramp(.074, .103, y))
        look["color"] = c * (.86 + .28 * silk)[:, None]
        look["height"] = tiles.height * np.interp(s, [0, n, h], [.0009, .0003, .0001]) + silk * .0004
        return look

    def extras(bird):
        """Two black horns on the crown and the chestnut ruff that stands off the cheeks."""
        for x in (-1, 1):
            for i in range(7):
                f = .132 - .0038 * i
                p = bird.skin.settle(side(f, .226 - i * .0004, x * (.007 + .0004 * i))[None])[0]
                bird.card(p, side(-.85 - .10 * i, .17 - .039 * i) + [x * .30, 0, 0], [x, .3, -.3], .06 - .0015 * i, .017, part.CREST, B["head"], .12)
            for ring, (cell, size) in enumerate([(part.SOFT, .035), (part.OUTER, .030)]):
                for i in range(10):
                    a = -2.4 + i * .30
                    f, u = .111 - .004 * ring + .010 * np.cos(a) * -1, .194 + .018 * np.sin(a)
                    p = bird.skin.settle(side(min(f, .124), u, x * .016)[None])[0]
                    way = side(-.75 + .1 * np.cos(a), np.sin(a) * .75 - .25) + [x * .42, 0, 0]
                    bird.card(p, way, [x, .1, -.45], size, .017, cell, B["head"], .10)

    if not winter:
        spec["extras"] = extras
    grey = rgb("453832")
    spec["cells"] = [plume(grey, dark=dark, edge=rgb("55463A"), band=.88), plume(rust, dark=rgb("6B4630"), edge=rgb("B98C66"), band=.8, split=.8),
                     plume(rgb("302D2B"), edge=grey), plume(rgb("40362F")), plume(rgb("3E342E"), vane=.33, point=3), plume(WHITE * .95),
                     plume(rgb("4A3F37"), split=.9), crest(BLACK, dark * .6), web(rgb("6D7852")), plume(WHITE), crest(rgb("4A2214"), BLACK), crest(rgb("723716"), rgb("8E3F16"))]
    if winter:
        spec["cells"][part.FLANK] = plume(rust, edge=WHITE * .7, dark=dark, band=.86)
    return spec, painter(spec, skin)


# Coot

def coot():
    ivory = np.array([.78, .74, .68])
    spec = dict(
        cell=.0036, soft=.007, seed=12, close=coots.profile, iris=rgb("8E1210"), pupil=.55,
        body=[(-.150, .040, .012, 1.3), (-.105, .042, .038, 1.3), (-.035, .032, .062, 1.2), (.040, .020, .060, 1.12), (.080, .030, .042, 1.05)],
        neck=[(.100, .062, .0285, 1), (.107, .092, .0215, .95), (.109, .116, .0205, .92)],
        head=[(.118, .138, .0215, .88), (.133, .137, .0165, .84), (.140, .134, .0110, .9)],
        bill=dict(root=(.145, .1350), way=(1, -.42), length=.038, color=ivory, rough=.38,
                  shape=[(0, .0066, .0135, -.0010, -.0072), (.3, .0056, .0086, -.0010, -.0072), (.7, .0034, .0042, -.0010, -.0050), (1, .0008, -.0002, -.0008, -.0014)],
                  paint=lambda a, r, p: mix(ivory, rgb("E0B8A8"), ramp(.5, 0, a) * .5)),
        eye=(.1290, .1425, .0042),
        leg=dict(joints=[(-.03, -.01, .035), (-.06, -.055, .04), (-.03, -.10, .04)], thick=.0045, thigh=.012, toe=.075, web=2, hind=.35, color=rgb("77825C")),
        fold=dict(shoulder=(.045, .05), out=.05, drop=-.03, length=.17, width=.08, tips=(-.080, .066), step=.004, reach=.070, rise=.02, count=5,
                  layers=[dict(start=(.062, .008), stop=(-.095, .092), rows=12, columns=9, length=.036, width=.025, cell=part.BODY, spread=1.4, lift=.001),
                          dict(start=(.055, -.020), stop=(-.12, .020), rows=12, columns=5, length=.036, width=.024, cell=part.FLANK, bone="body")]),
        tail=dict(root=(-.142, .040), length=.045, width=.018, spread=.4, base=.014, rise=-.05, count=12),
        wing=dict(shoulder=(.045, .045, .040), span=.33, chord=.11, bend=.035, thick=1.0, narrow=.20, tip=[(0, .24), (.8, .34), (1, .32)],
                  above=rgb("2A2B2E"), below=(.10, .10, .11)))
    slate, coal = rgb("33353A"), np.array([.010, .010, .012])

    def skin(t):
        n, h, end = along_of(spec)
        s, y, f, turn = t["along"], t["place"][:, 1], -t["place"][:, 2], np.abs(t["round"])
        tiles, silk = contour(t, sizes(spec, .013, .006, .003), girths(spec), .9), down(t, .0012)
        look = blank(t, slate, .60)
        c = mix(slate * (.75 + .5 * tiles.id)[:, None], slate * 1.7, ramp(.8, 1, tiles.rim) * .35)
        c = mix(c, coal * (.7 + .8 * silk[:, None]), ramp(n - .01, n + .04, s))
        # Shield: bare white skin from the bill up over the forehead.
        shield = np.hypot(t["place"][:, 0] / .0085, (y - .1470) / .0135)
        white = ramp(1.05, .93, shield) * (f > .128)
        c = mix(c * (.8 + .4 * silk[:, None]), ivory, white)
        look["color"], look["rough"] = c, mix(look["rough"], .38, white)
        look["height"] = tiles.height * .0009 * ramp(n + .05, n, s) + silk * .0003 * (1 - white) + white * .0012
        return look

    sooty = plume(slate, edge=slate * 1.5, band=.88)
    spec["cells"] = [sooty, plume(slate * .8, edge=slate * 1.3), sooty, sooty, plume(slate * .8, vane=.33, point=3), plume(slate, tip=(.6, .6, .6), tip_at=.94),
                     sooty, sooty, web(rgb("7C8A6C")), sooty, sooty, sooty]
    return spec, painter(spec, skin)


# Mute swan

def swan():
    cream = np.array([.65, .62, .57])
    spec = dict(
        cell=.009, soft=.013, seed=21, pupil=.95, close=mute.profile,
        body=[(-.430, .135, .035, 1.4), (-.320, .115, .110, 1.32), (-.120, .085, .180, 1.18), (.120, .060, .180, 1.12), (.260, .080, .125, 1.05)],
        neck=[(.34, .175, .072, .98), (.325, .285, .050, .94), (.318, .390, .038, .92), (.303, .490, .034, .92), (.278, .590, .033, .92), (.305, .660, .039, .92)],
        head=[(.350, .688, .0435, .86), (.392, .670, .028, .82), (.410, .660, .020, .9)],
        bill=dict(root=(.408, .660), way=(.84, -.54), length=.136, color=rgb("D9591E"), rough=.38,
                  shape=[(0, .0175, .024, -.009, -.022), (.3, .0160, .0165, -.008, -.019), (.7, .0155, .007, -.007, -.013), (.93, .0135, 0, -.006, -.009), (1, .006, -.003, -.006, -.007)],
                  paint=lambda a, r, p: mix(mix(rgb("D9591E"), BLACK, ramp(.94, .96, a)), BLACK,
                                            np.maximum(ramp(.10, .04, a), ramp(-.05, -.25, np.sin(r)) * .9))),
        eye=(.382, .685, .0082), lid=BLACK,
        leg=dict(joints=[(-.10, 0, .10), (-.19, -.12, .12), (-.12, -.24, .12)], thick=.0115, thigh=.035, toe=.145, web=1, hind=.15, color=rgb("2B2B29")),
        fold=dict(shoulder=(.18, .16), out=.14, drop=.05, length=.62, width=.26, tips=(-.26, .215), step=.010, reach=.22, rise=.14, count=6,
                  layers=[dict(start=(.19, .02), stop=(-.16, .25), rows=11, columns=10, length=.100, width=.066, cell=part.BODY, spread=1.6, lift=.006),
                          dict(start=(.12, -.03), stop=(-.33, .07), rows=10, columns=4, length=.12, width=.075, cell=part.FLANK, bone="body"),
                          dict(start=(-.10, .13), stop=(-.24, .26), rows=4, columns=6, length=.25, width=.075, cell=part.TERTIAL, lift=.016)]),
        tail=dict(root=(-.42, .140), length=.185, width=.045, spread=.4, base=.045, rise=.32, count=14, fork=-.5),
        wing=dict(shoulder=(.18, .16, .11), span=.927, chord=.30, bend=.10, thick=1.0, narrow=.17, tip=[(0, .24), (.75, .38), (1, .35)], above=cream, below=cream))

    def skin(t):
        n, h, end = along_of(spec)
        s, y, f = t["along"], t["place"][:, 1], -t["place"][:, 2]
        tiles, silk = contour(t, sizes(spec, .034, .014, .008), girths(spec), .9), down(t, .003)
        look = blank(t, cream, .66)
        c = cream * (.90 + .12 * tiles.rim + .06 * (silk - .5))[:, None]
        # Lake water stains the head and neck a little rusty.
        c = mix(c, rgb("D8B98A"), ramp(h - .20, h + .02, s) * .66 * silk)
        ef, eu, _ = spec["eye"]
        lore = ramp(.030, .024, np.abs(y - (.672 + (f - .40) * -.70)) + np.maximum(0, (ef - .002) - f) * 2.5) * ramp(h, h + .02, s)
        if "contour" in spec:
            bridge = np.abs(y - (.576 - (f - ef) * .83))
            lore = ramp(.016, .003, bridge - (f - ef) * .39) * ramp(ef - .009, ef, f)
        c = mix(c, BLACK, lore)
        look["color"] = c
        look["height"] = tiles.height * np.interp(s, [0, n, h], [.0022, .0010, .0004]) + silk * .0008
        return look

    def extras(bird):
        # The knob on the bill.
        bird.mesh.ball(side(.434, .674), .0165, B["head"], part.LEG, side(.6, 1), 4 if bird.level else 9)

    spec["extras"] = extras
    white = plume(cream, edge=cream * .96, dark=cream * .80, fine=.09)
    spec["cells"] = [white, white, white, white, plume(cream, vane=.35, point=3, fine=.05), white, white, white, web(rgb("2B2B29")), white, white, white]
    return spec, painter(spec, skin)


SPECIES = dict(MallardHen=lambda: mallard(False), MallardDrake=lambda: mallard(True), MallardEclipse=lambda: mallard(True, eclipse=True),
                Duckling=duckling, Grebe=grebe, GrebeWinter=lambda: grebe(winter=True), Coot=coot, Swan=swan)
