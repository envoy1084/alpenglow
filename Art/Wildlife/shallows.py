"""Fish of the littoral zone. Measurements are fractions of total length, including the tail."""

import numpy as np

from fish import ANAL, CAUDAL, DORSAL, SECOND, membrane
from patterns import cloud, mix, noise, ramp, rgb


def silver(bleak):
    """Bleak have a blue flash along the side. Roach have a bronze shoulder and dark scale pockets."""
    def skin(s, u, q, seed):
        back = rgb("304B51" if bleak else "3E493C")
        flank = rgb("AABCC2" if bleak else "AAA592")
        colour = mix(rgb("E3E1D7"), flank, ramp(.12, .48, u))
        colour = mix(colour, back, ramp(.57, .89, u))
        cheek = ramp(.22, .14, s) * ramp(.9, .6, u)
        colour = mix(colour, rgb("B69F66"), cheek * (.16 if bleak else .45))
        if bleak:
            stripe = np.exp(-(((u - .59 - .06 * np.sin(5 * s)) / .077) ** 2))
            colour = mix(colour, rgb("485F76"), stripe * ramp(.14, .22, s) * .94)
        shine = ramp(.98, .76, u) * ramp(.02, .24, u) * ramp(.01, .07, s)
        return dict(color=colour, shine=shine * (.65 + .30 * seed) * (1 if bleak else .8))

    return skin


def roach():
    smoke, ray = rgb("937C60"), rgb("594B39")
    red, amber = rgb("B0401B"), rgb("E5873E")
    return dict(
        length=.22, scales=63, rows=36, gill=.202, eye=(.085, .61, .025), iris=rgb("E58026"),
        line=lambda s: .51 - .10 * np.sin((s - .19) * 4.9), net=.50,
        mouth=[(0, .55), (.020, .39), (.053, .33)], skin=silver(False), flat=.92, wide_at=.54,
        shape=[(0, .016, -.003, .004), (.014, .031, -.024, .018), (.06, .053, -.049, .031),
               (.12, .068, -.068, .042), (.20, .098, -.096, .049), (.31, .124, -.118, .055),
               (.43, .130, -.122, .053), (.56, .112, -.103, .044), (.69, .069, -.062, .029),
               (.79, .046, -.039, .016), (.836, .041, -.038, .010), (.855, .043, -.041, .007)],
        fins=[dict(cell=DORSAL, base=(.43, .54), rays=[(0, .097), (.16, .143), (.60, .078), (1, .055)], lean=.61, bow=.2),
              dict(cell=CAUDAL, base=None, rays=[(0, .189), (.17, .150), (.51, .108), (.84, .149), (1, .187)], lean=.55, on="tail"),
              dict(cell=ANAL, base=(.63, .715), rays=[(0, .074), (.18, .082), (.75, .048), (1, .034)], lean=.62, bow=.17, on="bottom")],
        pectoral=dict(at=(.217, .25), droop=.29, fan=.50, base=.029, rays=[(0, .117), (.33, .13), (1, .063)]),
        pelvic=dict(at=(.445, .042), droop=.58, fan=.58, base=.016, rays=[(0, .108), (.37, .11), (1, .048)], out=.24),
        cells=[membrane(11, smoke, ray, .43), membrane(1, smoke, ray), membrane(19, smoke, ray, .53, edge=rgb("834032")),
               membrane(12, red, amber, .48), membrane(9, red, amber, .57), membrane(14, smoke, amber, .35)])


def bleak():
    clear, ray = rgb("849CA3"), rgb("394752")
    return dict(
        length=.145, scales=80, rows=38, gill=.182, eye=(.081, .58, .025), iris=rgb("E3D9B0"),
        line=lambda s: .53 - .18 * np.sin((s - .18) * 4.8), net=.26,
        mouth=[(0, .79), (.029, .42), (.057, .32)], skin=silver(True), flat=.98, wide_at=.58,
        shape=[(0, .024, .009, .002), (.017, .033, -.016, .011), (.052, .046, -.036, .025),
               (.095, .054, -.049, .031), (.182, .071, -.073, .035), (.30, .082, -.090, .036),
               (.41, .083, -.093, .034), (.55, .077, -.080, .026), (.67, .054, -.052, .019),
               (.78, .036, -.024, .011), (.841, .032, -.020, .007), (.853, .034, -.022, .004)],
        fins=[dict(cell=DORSAL, base=(.529, .615), rays=[(0, .095), (.14, .088), (.7, .055), (1, .034)], lean=.55, bow=.3),
              dict(cell=CAUDAL, base=None, rays=[(0, .194), (.14, .15), (.5, .105), (.86, .15), (1, .193)], lean=.60, on="tail"),
              dict(cell=ANAL, base=(.56, .762), rays=[(0, .067), (.11, .079), (.48, .041), (1, .023)], lean=.66, bow=.22, on="bottom")],
        pectoral=dict(at=(.191, .23), droop=.13, fan=.40, base=.018, rays=[(0, .127), (.28, .135), (1, .074)]),
        pelvic=dict(at=(.46, .05), droop=.55, fan=.46, base=.012, rays=[(0, .078), (.23, .083), (1, .048)], out=.34),
        cells=[membrane(n, clear, ray, .31 if i != CAUDAL else .42) for i, n in enumerate([9, 1, 19, 20, 9, 15])])


def bullhead():
    """Cottus gobio has naked skin, a flattened chin and large, rounded pectoral fans."""
    def skin(s, u, q, seed):
        coarse = cloud(q * [.31, .5, 1], 34, 3)
        saddle = np.cos(s * 32 - u * 2 + coarse * 3) * ramp(.20, .36, s) * u
        mottling = coarse + .13 * saddle + .40 * (noise(q * 2, 73) - .5)
        colour = mix(rgb("C1A979"), rgb("645136"), ramp(.25, .47, mottling))
        colour = mix(colour, rgb("241E16"), ramp(.48, .68, mottling))
        colour = mix(rgb("D3C6A4"), colour, ramp(.02, .27, u))
        return dict(color=colour, shine=np.zeros_like(s))

    def bands(u, v, c, cover):
        bars = ramp(.03, .47, np.cos(23 * v + 3 * u + 6 * noise(np.stack([u * 11, v * 6], -1))))
        return mix(c, rgb("322516"), bars * .84), cover * (.54 + .29 * bars)

    return dict(
        length=.11, scales=0, gill=.297, eye=(.120, .85, .029), eye_uv=.021, iris=rgb("B39553"),
        mouth=[(0, .5), (.044, .36), (.13, .23)], skin=skin, flat=.64, wide_at=.40,
        shape=[(0, -.006, -.048, .016), (.017, .018, -.069, .051), (.065, .047, -.082, .090),
               (.123, .084, -.083, .108), (.20, .092, -.084, .115), (.273, .085, -.080, .10),
               (.35, .088, -.078, .074), (.465, .083, -.065, .048), (.58, .072, -.053, .035),
               (.73, .050, -.036, .020), (.821, .037, -.026, .011), (.854, .039, -.028, .007)],
        fins=[dict(cell=DORSAL, base=(.292, .46), rays=[(0, .037), (.30, .091), (.72, .059), (1, .009)], lean=.43, bow=.30),
              dict(cell=SECOND, base=(.46, .789), rays=[(0, .058), (.33, .109), (.71, .091), (1, .029)], lean=.53, bow=.47),
              dict(cell=CAUDAL, base=None, rays=[(0, .09), (.16, .149), (.5, .175), (.84, .149), (1, .09)], lean=.62, on="tail"),
              dict(cell=ANAL, base=(.516, .768), rays=[(0, .043), (.34, .064), (.76, .054), (1, .019)], lean=.65, bow=.31, on="bottom")],
        pectoral=dict(at=(.293, .42), droop=.12, fan=1.14, base=.064, rays=[(0, .123), (.23, .225), (.53, .251), (.83, .218), (1, .115)], out=.62),
        pelvic=dict(at=(.25, .056), droop=.16, fan=.26, base=.016, rays=[(0, .133), (.37, .146), (1, .11)], out=.23),
        cells=[membrane(n, rgb("9F885C"), rgb("E9CF95"), .60, spots=bands) for n in [8, 17, 13, 13, 4, 15]])


def dace():
    """Common dace. A small mouth under the snout and a concave anal fin."""
    spec = roach()
    spec.update(
        length=.18, scales=75, rows=38, eye=(.084, .613, .024), iris=rgb("C7BF96"),
        mouth=[(0, .34), (.019, .29), (.056, .30)], gill=.211, net=.31, flat=.98,
        shape=[(0, .014, -.008, .004), (.014, .028, -.020, .017), (.07, .049, -.046, .038),
               (.138, .068, -.069, .046), (.213, .082, -.083, .050), (.36, .102, -.093, .052),
               (.47, .098, -.088, .049), (.57, .081, -.071, .040), (.735, .048, -.041, .021),
               (.821, .041, -.035, .012), (.856, .044, -.038, .006)])
    spec["fins"][0].update(base=(.454, .553), rays=[(0, .112), (.08, .124), (.44, .074), (1, .036)])
    spec["fins"][2].update(base=(.645, .724), rays=[(0, .080), (.16, .086), (.61, .040), (1, .033)])
    spec["pectoral"].update(at=(.222, .28), droop=.31, fan=.43)
    spec["pelvic"].update(at=(.455, .046))
    clear, smoke = rgb("868982"), rgb("4C5754")
    spec["cells"] = [membrane(n, clear if k < ANAL else rgb("9E825E"), smoke, .40)
                     for k, n in enumerate([10, 1, 19, 11, 9, 14])]
    return spec


def chub():
    """European chub. Broad head, dark scale pockets and a rounded red anal fin."""
    spec = roach()
    spec.update(
        length=.36, scales=61, rows=33, gill=.212, eye=(.097, .63, .021), iris=rgb("BA9F5C"),
        mouth=[(0, .49), (.037, .28), (.096, .25)], net=.58, flat=.81,
        shape=[(0, .014, -.016, .014), (.02, .036, -.038, .029), (.072, .061, -.060, .046),
               (.135, .078, -.075, .054), (.216, .095, -.094, .060), (.349, .113, -.110, .063),
               (.483, .112, -.104, .059), (.60, .084, -.078, .044), (.71, .056, -.051, .030),
               (.819, .048, -.044, .018), (.866, .049, -.046, .007)])
    spec["fins"][0].update(base=(.462, .565), rays=[(0, .117), (.17, .121), (.6, .072), (1, .037)])
    spec["fins"][1].update(rays=[(0, .187), (.15, .169), (.5, .125), (.85, .169), (1, .187)])
    spec["fins"][2].update(base=(.635, .709), rays=[(0, .075), (.28, .087), (.74, .076), (1, .038)])
    spec["pectoral"].update(at=(.225, .243), droop=.29, fan=.56)
    spec["pelvic"].update(at=(.469, .04))
    grey, ray = rgb("5D625C"), rgb("373F3E")
    spec["cells"][CAUDAL] = membrane(19, grey, ray, .56)
    spec["cells"][ANAL] = membrane(11, rgb("AC3411"), rgb("98361A"), .69, edge=ray)
    return spec
