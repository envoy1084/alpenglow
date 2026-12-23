"""Build a dragonfly and two butterflies: small bodies between thin wings.

The body is bone 0. Wings are bones 1 to 4: fore left, fore right, hind left, hind right.
"""

import sys

import numpy as np

import atlas
from atlas import cell_uv
from patterns import cloud, mix, noise, ramp, rgb
from surface import Mesh, side

BODY, EYE = 0, 1


def wings(mesh, spec):
    for bone, (pair, x) in enumerate([(0, -1), (0, 1), (1, -1), (1, 1)], 1):
        w = spec["wings"][pair]
        t = np.linspace(0, 1, 9)
        lead, trail = np.interp(t, *zip(*w["lead"])), np.interp(t, *zip(*w["trail"]))
        v = np.linspace(0, 1, 5)
        f = lead[:, None] * (1 - v) + trail[:, None] * v
        points = np.stack(np.broadcast_arrays(x * (.0015 + t[:, None] * w["span"]), .002 + .02 * w["span"] * np.sin(np.pi * v)[None], -(w["root"] + f)), -1)
        cell = cell_uv(pair, *np.broadcast_arrays(1 - v[None], t[:, None]))
        mesh.grid(points, bone, BODY, thin=1, cell=cell, normal=np.broadcast_to([0, 1.0, 0], points.shape))


def dragonfly():
    """Emperor dragonfly, a blue male, 7.5 cm."""
    def cell(u, v):
        # A net of veins with strong ribs along the front edge.
        q = np.stack([u * 9, v * 26], -1)
        ribs = np.maximum(ramp(.03, .0, np.abs(u - .93)), np.maximum(ramp(.02, .0, np.abs(u - .82)), ramp(.02, .0, np.abs(u - .60 + v * .15))))
        near = np.min(np.abs(q + noise(q * .8, 4)[..., None] - np.round(q + noise(q * .8, 4)[..., None])), -1)
        vein = np.maximum(ribs, ramp(.12, .04, near) * .8)
        mark = (np.abs(v - .82) < .045) & (u > .85)
        vein = np.maximum(vein, mark)
        return mix(np.array([.5, .47, .38]), rgb("241C12"), vein), .10 + .85 * vein, vein * .01, np.full(u.shape, .15)

    def paint(t):
        f, y = -t["place"][:, 2], t["place"][:, 1]
        thorax = mix(rgb("4E7A2E"), rgb("2E5A24"), cloud(t["place"] * 700))
        tail = mix(rgb("1E6EB8"), (.01, .01, .012), np.maximum(np.exp(-((t["place"][:, 0] / .0008) ** 2)) * (y > 0), ramp(.35, .5, np.cos(f * 2 * np.pi / .0065))))
        c = mix(tail, thorax, ramp(-.004, .0, f))
        eye = t["region"] == EYE
        c[eye] = rgb("3E7A6A") * (.6 + .5 * noise(t["place"][eye] * 6000))[:, None]
        return dict(color=c, height=np.zeros(len(f)), rough=np.where(eye, .12, .35), shine=np.where(eye, .3, 0.0))

    wing = dict(root=.006, span=.050, lead=[(0, .004), (.5, .006), (.9, .004), (1, -.002)], trail=[(0, -.004), (.3, -.008), (.8, -.0075), (1, -.004)])
    hind = dict(root=-.003, span=.047, lead=[(0, .003), (.5, .005), (.9, .002), (1, -.003)], trail=[(0, -.011), (.3, -.013), (.8, -.009), (1, -.005)])
    return dict(wings=[wing, hind], cells=[cell, cell], paint=paint, body=[(.016, .0026), (.010, .0040), (.002, .0044), (-.004, .0028), (-.012, .0019), (-.040, .0020), (-.055, .0016)],
                eyes=(.0185, .0010, .0024, .0029))


def butterfly(tint, tip, eye_spot, veins, size):
    def cell(front):
        def draw(u, v):
            q = np.stack([u * 3, v * 3], -1)
            rib = np.abs(np.sin((np.arctan2(u - .5, v + .15)) * 9))
            c = mix(np.asarray(tint, float) * (.85 + .3 * cloud(q * 6)[..., None]), veins, ramp(.10, .02, rib) * .5)
            c = mix(c, tip, ramp(.74, .86, v + .12 * np.sin(u * 22)))
            if front:
                for a, b in ((.80, .32), (.80, .55), (.72, .74)):
                    c = mix(c, tip, ramp(.09, .06, np.hypot(u - a, v - b)))
            c = mix(c, eye_spot, ramp(.05, .03, np.hypot(u - .5, v - .70)) * (0 if front else 1))
            cover = ramp(1.01, .97, v + .03 * np.sin(u * 17)) * ramp(0, .02, u) * ramp(1, .98, u)
            return c, cover, rib * .003, np.full(u.shape, .8)
        return draw

    def paint(t):
        fur = noise(t["place"] * 3000)
        return dict(color=rgb("2A211A") * (.6 + .9 * fur)[:, None], height=fur * .0002, rough=np.full(len(fur), .8), shine=np.zeros(len(fur)))

    s = size
    fore = dict(root=.004, span=s, lead=[(0, .002), (.5, s * .42), (.9, s * .50), (1, s * .40)], trail=[(0, -.004), (.5, -s * .05), (.85, s * .02), (1, s * .20)])
    hind = dict(root=.000, span=s * .82, lead=[(0, .001), (.5, s * .05), (1, -s * .15)], trail=[(0, -s * .62), (.5, -s * .72), (.85, -s * .50), (1, -s * .28)])
    return dict(wings=[fore, hind], cells=[cell(True), cell(False)], paint=paint, body=[(.010, .0010), (.006, .0020), (.0, .0019), (-.005, .0013), (-.013, .0010), (-.015, .0004)],
                eyes=(.0105, .0004, .0009, .0009))


SPECIES = dict(Dragonfly=dragonfly,
               Tortoiseshell=lambda: butterfly(rgb("C8561E"), rgb("2A1C14"), rgb("4A78B8"), rgb("6A3A1C"), .024),
               White=lambda: butterfly((.72, .73, .66), rgb("3A3836"), (.6, .6, .55), (.5, .52, .45), .028))

if __name__ == "__main__":
    for name in sys.argv[1:] or SPECIES:
        spec, mesh = SPECIES[name](), Mesh()
        f, r = np.array(spec["body"]).T
        f, r = np.concatenate([[f[0] + .0005], f, [f[-1] - .0005]]), np.concatenate([[1e-5], r, [1e-5]])
        mesh.tube([side(a, 0) for a in f], r, 0, BODY, 8)
        ef, eu, ex, er = spec["eyes"]
        for x in (-1, 1):
            mesh.ball(side(ef, eu, x * ex * .8), er, 0, EYE, [x, .4, -.7], 5)
        wings(mesh, spec)
        bones = [("body", -1, [0, 0, 0])] + [(n, 0, side(spec["wings"][k // 2]["root"], .002)) for k, n in enumerate(("foreL", "foreR", "hindL", "hindR"))]
        atlas.build(name, mesh, bones, spec["paint"], spec["cells"], 1024)
