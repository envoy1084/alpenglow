"""Outlines, fins and colours of the fish that live in Lake Brienz."""

import numpy as np

from fish import ANAL, CAUDAL, DORSAL, PECTORAL, PELVIC, SECOND, membrane
from shallows import bleak, bullhead, chub, dace, roach
from patterns import cloud, lattice, mix, noise, ramp, rgb


def layered(u, back, flank, belly, high=.86, low=.30):
    """Countershading: dark above, pale below."""
    return mix(mix(np.asarray(belly, float), flank, ramp(low - .16, low + .12, u)), back, ramp(high - .20, high + .06, u))


def spots(s, u, across, down, chance, size, salt, squash=1.0):
    """Scattered round spots, one per cell at most. Returns how deep inside a spot each place lies."""
    best = np.zeros_like(s)
    a, b = s * across, u * down
    for i in (-1, 0, 1):
        for j in (-1, 0, 1):
            x, y = np.floor(a) + i, np.floor(b) + j
            seed = lattice(x, y, np.int64(salt))
            # Scatter centres across cell borders without warping the spots themselves.
            cx = x - .14 + 1.28 * lattice(x, y, np.int64(salt + 1))
            cy = y - .14 + 1.28 * lattice(x, y, np.int64(salt + 2))
            r = size * (.6 + .8 * lattice(x, y, np.int64(salt + 3)))
            best = np.maximum(best, np.where(seed < chance, 1.4 - np.hypot(a - cx, (b - cy) * squash) / r, 0))
    return np.clip(best, 0, 1.4)


def whitefish():
    """Felchen, the fish the lake is known for: a small head, silver flanks, a deep fork and an adipose fin."""
    def skin(s, u, q, seed):
        c = layered(u, rgb("3F5B58"), rgb("B5BFBE"), np.array([.78, .79, .77]), .90, .22)
        c = mix(c, rgb("5C7472"), ramp(.13, .02, s) * ramp(.5, .9, u) * .6)
        return dict(color=c, shine=ramp(.98, .74, u) * ramp(.0, .12, u) * (.80 + .2 * seed) * ramp(.01, .09, s))

    clear = np.array([.45, .47, .46])
    dusk = rgb("4A5656")
    return dict(
        length=.36, scales=86, rows=44, gill=.180, eye=(.075, .60, .020), iris=(.72, .70, .60), line=lambda s: .56 - .03 * s, net=.40,
        mouth=[(0, .42), (.045, .30)], skin=skin, flat=.90, wide_at=.54,
        shape=[(0, .004, -.010, .001), (.012, .019, -.026, .013), (.05, .036, -.046, .024), (.11, .056, -.064, .034), (.18, .074, -.081, .041),
               (.30, .098, -.100, .047), (.42, .106, -.106, .047), (.55, .094, -.096, .040), (.68, .066, -.070, .027), (.78, .043, -.045, .016), (.845, .036, -.036, .010), (.872, .038, -.038, .006)],
        fins=[dict(cell=DORSAL, base=(.395, .505), rays=[(0, .115), (.15, .118), (.6, .062), (1, .030)], lean=.62, bow=.25),
              dict(cell=SECOND, base=(.700, .728), rays=[(0, .036), (.5, .040), (1, .026)], lean=1.12),
              dict(cell=CAUDAL, base=None, rays=[(0, .205), (.12, .180), (.5, .065), (.88, .180), (1, .205)], lean=.62, on="tail"),
              dict(cell=ANAL, base=(.665, .760), rays=[(0, .074), (.2, .076), (.7, .034), (1, .018)], lean=.62, bow=.2, on="bottom")],
        pectoral=dict(at=(.195, .24), droop=.12, fan=.42, base=.028, rays=[(0, .115), (.3, .120), (1, .050)]),
        pelvic=dict(at=(.475, .035), droop=.75, fan=.55, base=.022, rays=[(0, .085), (.4, .086), (1, .045)], out=.30),
        cells=[membrane(12, clear, dusk, .42, edge=dusk), membrane(3, dusk, dusk, .8), membrane(18, clear, dusk, .5, edge=rgb("333D3E")), membrane(13, clear, dusk, .40),
               membrane(11, clear * 1.1, dusk * 1.4, .35), membrane(15, clear * 1.1, dusk * 1.4, .32)])


def perch():
    """Deep green body with dark bars, a spiny first dorsal with an ink spot, vermilion lower fins."""
    def skin(s, u, q, seed):
        c = layered(u, rgb("39401F"), rgb("B3A95E"), rgb("D6D2B4"), .92, .24)
        c = mix(c, rgb("6F7D38"), ramp(.55, .85, u) * .5)
        bars = 0
        for k, (at, wide) in enumerate([(.270, .024), (.392, .030), (.512, .026), (.624, .027), (.724, .019), (.805, .011)]):
            bend = at + .018 * np.sin(u * 5 + k * 2) + .012 * (cloud(q * [.6, .8, 1], k) - .5)
            low = .18 + .12 * lattice([k], [3])[0]
            bars = np.maximum(bars, ramp(1, .55, np.abs(s - bend) / (wide * (.55 + .55 * u))) * ramp(low, low + .22, u))
        c = mix(c, rgb("20260F"), bars * .88)
        c = mix(c, rgb("5A6230"), ramp(.20, .06, s) * ramp(.35, .7, u) * .7)
        c = mix(c, rgb("B9A35C"), np.exp(-(((s - .19) / .03) ** 2 + ((u - .40) / .14) ** 2)) * .5)
        return dict(color=c, shine=(1 - bars) * ramp(.85, .5, u) * ramp(.02, .15, u) * .50)

    red, ray = rgb("C8401A"), rgb("E0602A")
    olive = rgb("5E6440")

    def ink(u, v, c, cover):
        """The black blotch between the last spines."""
        d = np.exp(-(((u - .86) / .09) ** 2 + ((v - .38) / .22) ** 2) * 1.2)
        c = mix(c, (.012, .012, .010), np.clip(d * 1.5, 0, 1))
        return c, np.clip(cover + d * .7, 0, 1)

    return dict(
        length=.24, scales=62, rows=42, gill=.262, eye=(.104, .66, .029), iris=(.62, .42, .10), line=lambda s: .74 - .22 * ramp(.25, .85, s), net=.34,
        mouth=[(0, .46), (.075, .26)], skin=skin, flat=.94, wide_at=.50,
        shape=[(0, .004, -.012, .001), (.015, .022, -.034, .018), (.06, .046, -.062, .032), (.12, .078, -.086, .043), (.20, .116, -.108, .053),
               (.30, .155, -.130, .058), (.42, .155, -.134, .054), (.55, .132, -.119, .043), (.68, .082, -.074, .029), (.77, .051, -.048, .018), (.84, .038, -.037, .011), (.868, .040, -.039, .007)],
        fins=[dict(cell=DORSAL, base=(.282, .565), rays=[(0, .060), (.10, .112), (.28, .141), (.6, .115), (.9, .045), (1, .022)], lean=.42, bow=.30),
              dict(cell=SECOND, base=(.560, .715), rays=[(0, .092), (.2, .098), (.7, .060), (1, .030)], lean=.50, bow=.35),
              dict(cell=CAUDAL, base=None, rays=[(0, .170), (.12, .156), (.5, .125), (.88, .156), (1, .170)], lean=.52, on="tail"),
              dict(cell=ANAL, base=(.599, .70), rays=[(0, .070), (.25, .098), (.7, .070), (1, .035)], lean=.55, bow=.2, on="bottom")],
        pectoral=dict(at=(.275, .32), droop=.10, fan=.70, base=.030, rays=[(0, .100), (.4, .125), (1, .065)]),
        pelvic=dict(at=(.300, .045), droop=.86, fan=.45, base=.022, rays=[(0, .115), (.4, .118), (1, .060)], out=.25),
        cells=[membrane(14, rgb("706949"), rgb("ACA47A"), .67, spines=True, spots=ink), membrane(15, olive * 1.2, rgb("4C5230"), .38),
               membrane(17, rgb("716542"), rgb("945C34"), .55, edge=rgb("9B4B29")), membrane(9, red, ray, .60), membrane(6, red, ray, .66), membrane(14, rgb("B98A44"), rgb("98652A"), .45)])


def trout():
    """Lake trout: silver bronze with black crosses and spots, a square tail."""
    def skin(s, u, q, seed):
        c = layered(u, rgb("3B4230"), rgb("BAA476"), rgb("D9D6C6"), .90, .25)
        dark = spots(s, u, 58, 11, .81, .29, 21, .8) * ramp(.30, .48, u)
        red = spots(s, u, 31, 7, .43, .25, 57, .8) * ramp(.25, .4, u) * ramp(.68, .55, u) * ramp(.2, .3, s)
        ring = ramp(.05, .35, red)
        c = mix(c, rgb("C9C2A6"), ring * .5)
        c = mix(c, rgb("A83A20"), ramp(.45, .7, red) * .85)
        c = mix(c, rgb("17160F"), ramp(.35, .65, dark) * .92)
        return dict(color=c, shine=ramp(.9, .6, u) * ramp(.02, .15, u) * .62 * (1 - ramp(.3, .6, dark)))

    brown, ray = rgb("77704E"), rgb("4B4732")

    def speckled(u, v, c, cover):
        d = ramp(.4, .7, spots(u, v, 9, 6, .5, .26, 5))
        return mix(c, rgb("1B190F"), d), np.clip(cover + d * .5, 0, 1)

    return dict(
        length=.52, scales=118, rows=70, gill=.205, eye=(.091, .68, .016), iris=(.55, .47, .25), line=lambda s: .56 - .05 * s, net=.18,
        mouth=[(0, .45), (.137, .25)], skin=skin, flat=.95, wide_at=.52,
        shape=[(0, .004, -.014, .001), (.014, .022, -.030, .016), (.06, .044, -.050, .030), (.12, .064, -.068, .040), (.20, .086, -.088, .048),
               (.32, .125, -.118, .057), (.45, .126, -.120, .056), (.58, .104, -.106, .047), (.70, .066, -.066, .028), (.79, .050, -.050, .019), (.86, .046, -.046, .012), (.885, .050, -.050, .008)],
        fins=[dict(cell=DORSAL, base=(.400, .530), rays=[(0, .078), (.2, .094), (.7, .066), (1, .040)], lean=.50, bow=.25),
              dict(cell=SECOND, base=(.728, .752), rays=[(0, .038), (.5, .044), (1, .026)], lean=1.05),
              dict(cell=CAUDAL, base=None, rays=[(0, .150), (.15, .131), (.5, .126), (.85, .131), (1, .150)], lean=.60, on="tail"),
              dict(cell=ANAL, base=(.680, .760), rays=[(0, .070), (.25, .084), (.7, .056), (1, .028)], lean=.58, bow=.2, on="bottom")],
        pectoral=dict(at=(.215, .20), droop=.16, fan=.55, base=.030, rays=[(0, .115), (.35, .125), (1, .060)]),
        pelvic=dict(at=(.500, .035), droop=.60, fan=.50, base=.022, rays=[(0, .078), (.4, .082), (1, .046)], out=.28),
        cells=[membrane(13, brown, ray, .55, spots=speckled), membrane(3, brown, rgb("9A4A2A"), .9), membrane(19, brown, ray, .62), membrane(11, brown, ray, .5),
               membrane(9, brown * 1.2, ray, .45), membrane(13, brown * 1.2, ray, .42)])


def char():
    """Lake char in summer. Pale spots on a dark back, a forked tail and white leading edges."""
    spec = trout()

    def skin(s, u, q, seed):
        c = layered(u, rgb("253D40"), rgb("667575"), rgb("D26A39"), .8, .31)
        marks = spots(s, u, 55, 10, .59, .19, 77) * ramp(.14, .24, s) * ramp(.17, .36, u)
        c = mix(c, rgb("D7BE8C"), ramp(.20, .65, marks) * .64)
        return dict(color=c, shine=ramp(.98, .75, u) * ramp(.27, .48, u) * .4)

    def white(u, v, c, cover):
        edge = ramp(.16, .10, u)
        return mix(c, rgb("EEE9D1"), edge), np.maximum(cover, edge)

    spec.update(
        length=.32, scales=136, rows=72, gill=.201, eye=(.09, .661, .020), iris=rgb("B0A161"),
        mouth=[(0, .43), (.056, .26), (.122, .27)], skin=skin, net=.12,
        shape=[(0, .005, -.013, .002), (.021, .021, -.032, .016), (.065, .042, -.052, .030),
               (.128, .062, -.069, .039), (.201, .078, -.081, .047), (.351, .092, -.096, .049),
               (.46, .091, -.088, .047), (.585, .079, -.076, .038), (.718, .048, -.050, .024),
               (.821, .037, -.037, .012), (.87, .041, -.036, .006)])
    spec["fins"][0].update(base=(.418, .511))
    spec["fins"][2].update(rays=[(0, .169), (.12, .149), (.5, .096), (.88, .149), (1, .169)])
    slate, ray = rgb("5A6259"), rgb("41483F")
    spec["cells"] = [membrane(12, slate, ray, .58), membrane(3, slate, ray, .85),
                     membrane(19, slate, ray, .54, edge=ray)] + [
        membrane(n, rgb("B54B25"), rgb("873E26"), .66, spots=white) for n in (11, 9, 13)]
    return spec


def pike():
    """An ambush hunter: duck-billed snout, one dorsal far back, pale bars broken into beans on moss green."""
    def skin(s, u, q, seed):
        c = layered(u, rgb("2C3318"), rgb("5E6630"), rgb("D2CDB0"), .88, .20)
        beans = spots(s, u, 39, 10, .86, .29, 31, .75) * ramp(.10, .22, u) * ramp(.97, .85, u) * ramp(.22, .30, s)
        bands = ramp(.35, .7, cloud(q * [.55, .35, 1], 6)) * .3
        c = mix(c, rgb("C9BF78"), ramp(.35, .7, beans) * (.85 - .3 * bands))
        stripe = np.exp(-(((u - .52 + (s - .125) * 1.6) / .05) ** 2)) * ramp(.20, .13, s) * ramp(.03, .06, s)
        c = mix(c, rgb("1C200E"), stripe * .7)
        vermic = ramp(.52, .62, noise(np.stack([s * 95, u * 20], -1), 12)) * ramp(.24, .18, s) * ramp(.25, .4, u)
        c = mix(c, rgb("A39C5C"), vermic * .5)
        return dict(color=c, shine=.14 * ramp(.8, .4, u))

    rust, ray = rgb("8C6234"), rgb("4E4424")

    def blotched(u, v, c, cover):
        d = ramp(.45, .65, noise(np.stack([u * 5, v * 6], -1), 8))
        return mix(c, rgb("2A2212"), d * .8), np.clip(cover + d * .25, 0, 1)

    return dict(
        length=.78, scales=125, rows=64, gill=.268, eye=(.148, .77, .0145), iris=(.75, .58, .18), line=lambda s: .60 - .04 * s, net=.22,
        mouth=[(0, .52), (.147, .29)], skin=skin, flat=.96, wide_at=.52,
        shape=[(0, .002, -.012, .010), (.012, .008, -.018, .022), (.05, .011, -.029, .028), (.10, .021, -.036, .028), (.14, .045, -.058, .034), (.20, .054, -.060, .042),
               (.30, .066, -.072, .047), (.45, .070, -.075, .048), (.60, .068, -.070, .044), (.70, .060, -.060, .036), (.79, .040, -.040, .022), (.86, .030, -.030, .013), (.885, .033, -.033, .008)],
        fins=[dict(cell=DORSAL, base=(.700, .805), rays=[(0, .055), (.35, .082), (.75, .075), (1, .050)], lean=.50, bow=.35),
              dict(cell=CAUDAL, base=None, rays=[(0, .150), (.12, .140), (.5, .085), (.88, .140), (1, .150)], lean=.60, on="tail"),
              dict(cell=ANAL, base=(.715, .800), rays=[(0, .050), (.35, .088), (.75, .078), (1, .044)], lean=.52, bow=.3, on="bottom")],
        pectoral=dict(at=(.278, .16), droop=.35, fan=.55, base=.022, rays=[(0, .078), (.4, .088), (1, .050)]),
        pelvic=dict(at=(.520, .045), droop=.60, fan=.55, base=.020, rays=[(0, .070), (.4, .076), (1, .045)], out=.35),
        cells=[membrane(17, rust, ray, .60, spots=blotched), membrane(3, rust, ray), membrane(19, rust, ray, .62, spots=blotched), membrane(16, rust, ray, .60, spots=blotched),
               membrane(10, rust * 1.2, ray, .5), membrane(14, rust * 1.2, ray, .48)])


def burbot():
    """The lake's only cod: flat head, one chin barbel, long low fins, marbled skin."""
    def skin(s, u, q, seed):
        c = layered(u, rgb("4A3E22"), rgb("8A7740"), rgb("CFC6A4"), .92, .16)
        marble = cloud(np.stack([s * 51, u * 6.8, np.sign(q[:, 2])], -1), 14, 4)
        c = mix(c, rgb("1D190E"), ramp(.44, .55, marble) * ramp(.08, .28, u) * .85)
        c = mix(c, rgb("B7A260"), ramp(.40, .32, marble) * ramp(.1, .3, u) * .5)
        return dict(color=c, shine=np.full(len(s), .05))

    brown, ray = rgb("7C6A3C"), rgb("4A4024")

    def marbled(u, v, c, cover):
        d = ramp(.48, .58, noise(np.stack([u * 22, v * 3], -1), 3))
        return mix(c, rgb("1D190E"), d * .8), np.clip(cover + .2, 0, 1)

    return dict(
        length=.45, scales=220, rows=120, gill=.205, eye=(.077, .80, .013), iris=(.42, .36, .16), line=lambda s: .62 - .1 * s, net=.05,
        mouth=[(0, .40), (.080, .20)], skin=skin, flat=1.0, wide_at=.45, barbels=[(.02, .045, .06, .030)],
        shape=[(0, .004, -.010, .004), (.014, .021, -.030, .032), (.05, .042, -.050, .052), (.11, .066, -.069, .064), (.19, .080, -.081, .064),
               (.30, .082, -.084, .055), (.42, .071, -.073, .044), (.56, .058, -.058, .033), (.70, .048, -.046, .023), (.82, .034, -.032, .013), (.90, .020, -.019, .006), (.925, .014, -.014, .004)],
        fins=[dict(cell=DORSAL, base=(.335, .425), rays=[(0, .030), (.35, .055), (.8, .042), (1, .020)], lean=.60, bow=.3),
              dict(cell=SECOND, base=(.440, .905), rays=[(0, .030), (.08, .050), (.6, .056), (.92, .050), (1, .030)], lean=.70, bow=.2),
              dict(cell=CAUDAL, base=None, rays=[(0, .066), (.2, .082), (.5, .088), (.8, .082), (1, .066)], lean=1.0, on="tail"),
              dict(cell=ANAL, base=(.520, .905), rays=[(0, .026), (.1, .042), (.6, .048), (.92, .044), (1, .026)], lean=.70, bow=.2, on="bottom")],
        pectoral=dict(at=(.225, .42), droop=.12, fan=1.0, base=.036, rays=[(0, .085), (.4, .115), (1, .070)], out=.35),
        pelvic=dict(at=(.170, .06), droop=.40, fan=.35, base=.016, rays=[(0, .075), (.3, .095), (1, .035)], out=.35),
        cells=[membrane(12, brown, ray, .7, spots=marbled), membrane(74, brown, ray, .7, spots=marbled), membrane(34, brown, ray, .75, spots=marbled), membrane(66, brown, ray, .7, spots=marbled),
               membrane(6, brown * 1.3, ray, .7), membrane(20, brown, ray, .6, spots=marbled)])


def minnow():
    """Eurasian minnow: olive back, a row of dark saddles that runs into a stripe, a glint of gold above it."""
    def skin(s, u, q, seed):
        c = layered(u, rgb("5B5632"), rgb("B7AE84"), rgb("DDD9C8"), .84, .30)
        saddles = ramp(.1, .6, np.cos(s * 14 * 2 * np.pi)) * np.exp(-(((u - .56) / .14) ** 2)) * ramp(.2, .26, s)
        stripe = np.exp(-(((u - .54) / .06) ** 2)) * ramp(.45, .65, s)
        gold = np.exp(-(((u - .73) / .045) ** 2)) * ramp(.18, .25, s)
        c = mix(c, rgb("D2B45C"), gold * .6)
        c = mix(c, rgb("26261A"), np.maximum(saddles * .75, stripe * .7))
        return dict(color=c, shine=ramp(.6, .35, u) * .65 * ramp(.02, .15, u))

    clear, ray = np.array([.50, .47, .38]), rgb("7A7354")
    return dict(
        length=.085, scales=84, rows=40, gill=.215, eye=(.088, .64, .0260), iris=(.70, .62, .40), line=lambda s: .55, net=.10, texels=1024,
        mouth=[(0, .40), (.045, .24)], skin=skin, flat=.96, wide_at=.52,
        shape=[(0, .006, -.012, .002), (.02, .028, -.034, .022), (.07, .050, -.054, .038), (.14, .070, -.074, .048), (.25, .086, -.090, .052),
               (.38, .088, -.092, .050), (.52, .076, -.078, .041), (.66, .056, -.056, .028), (.77, .040, -.040, .018), (.84, .036, -.036, .011), (.865, .038, -.038, .007)],
        fins=[dict(cell=DORSAL, base=(.470, .555), rays=[(0, .090), (.2, .105), (.7, .075), (1, .040)], lean=.60, bow=.25),
              dict(cell=CAUDAL, base=None, rays=[(0, .165), (.12, .155), (.5, .085), (.88, .155), (1, .165)], lean=.52, on="tail"),
              dict(cell=ANAL, base=(.600, .680), rays=[(0, .080), (.2, .092), (.7, .062), (1, .034)], lean=.60, bow=.2, on="bottom")],
        pectoral=dict(at=(.230, .24), droop=.10, fan=.65, base=.026, rays=[(0, .095), (.4, .110), (1, .055)]),
        pelvic=dict(at=(.440, .04), droop=.60, fan=.45, base=.018, rays=[(0, .075), (.4, .080), (1, .045)], out=.28),
        cells=[membrane(9, clear, ray, .28), membrane(3, clear, ray), membrane(18, clear, ray, .34), membrane(9, clear, ray, .28), membrane(8, clear, ray, .28), membrane(13, clear, ray, .26)])


SPECIES = dict(Whitefish=whitefish, Perch=perch, Trout=trout, Pike=pike, Burbot=burbot, Minnow=minnow,
               Roach=roach, Bleak=bleak, Bullhead=bullhead, Dace=dace, Chub=chub, Char=char)
