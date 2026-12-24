"""Late spring drake. The green head and pale flanks give way to mottled eclipse plumage in summer."""

import numpy as np

import birds as part
from birds import B
from landbirds import coat
from patterns import mix, ramp, rgb
from plumage import WHITE, painter, plume, web
from surface import side
from waterfowl import BLACK


def breeding_drake(spec, speculum):
    silver, slate = rgb("AAA598"), rgb("655F5A")
    ink = rgb("181819")

    def color(tiles, silk, m):
        stripe = np.sin((m["f"] + m["y"] * .7) * 1650 + silk * 8)
        body = silver * (.91 + .10 * stripe + .12 * tiles.id)[:, None]
        body = mix(body, slate, ramp(.068, .09, m["y"]))
        body = mix(body, ink, ramp(-.112, -.16, m["f"]))
        breast = ramp(.055, .114, m["f"] + .34 * m["y"] + .008 * (silk - .5))
        body = mix(body, rgb("41241D") * (.65 + .7 * tiles.id)[:, None], breast)
        line = m["y"] + .10 * (m["f"] - .14) + .002 * (silk - .5)
        body = mix(body, WHITE, ramp(.099, .101, line) * ramp(.105, .124, m["f"]))
        head = mix(rgb("0D221F"), rgb("10181B"), ramp(.16, .20, m["y"]))
        return mix(body, head, ramp(.105, .108, line))

    def curls(bird):
        for x in (-1, 1):
            for i in range(2):
                a = np.linspace(-1.3, 3.15, 6 if bird.level else 15)
                radius = .020 - .004 * i
                curve = np.array([side(-.198 - .018 * i + radius * np.cos(t), .084 + radius * np.sin(t), x * (.005 + .006 * i)) for t in a])
                if "contour" in spec:
                    curve[:, 1] = .072 + (.014 - .003 * i) * np.sin(a)
                    curve[:, 2] = .199 + .014 * i - (.014 - .003 * i) * np.cos(a)
                curve[0] = side(-.150, .052, x * .006)
                width = np.stack([np.full_like(a, .005), .002 * np.sin(a), -.002 * np.cos(a)], -1)
                edges = np.stack([curve - width, curve + width], 1)
                uv = part.cell_uv(part.PRIMARY, *np.broadcast_arrays([.29, .71], np.linspace(.21, .8, len(a))[:, None]))
                bird.mesh.grid(edges, B["tail"], part.SKIN, thin=1, cell=uv)

    spec["wing"].update(above=slate, below=WHITE)
    back = plume(slate, edge=rgb("716862"), band=.94, fine=.14)
    spec["cells"] = [plume(rgb("655E5B"), dark=slate, edge=rgb("746C65"), band=.96),
                     plume(silver, bars=10, bar=silver * .72, fine=.05), back, back, plume(ink, vane=.32),
                     plume(slate, tip=WHITE), plume(BLACK, edge=WHITE, band=.90), back,
                     web(rgb("C4642A")), speculum, plume(WHITE), back]
    spec["extras"] = curls
    return spec, painter(spec, coat(spec, (.012, .005, .002), .0007, color, .58,
                                    shine=lambda m: ramp(.108, .12, m["y"]) * .66))
