"""Long-distance bird silhouettes, using the same joints as the detailed models.

The body has depth so it stays visible head-on. The neck follows the four neck bones and each
wing follows the wrist as well as the arm. No new textures are needed at this distance.
"""

import numpy as np

import atlas
from build_birds import SPECIES
from birds import B
from surface import Mesh, side, unit


def build(name, spec):
    mesh = Mesh()

    def patch(points, bones, faces):
        indices = np.zeros((len(points), 4))
        indices[:, 0] = bones
        weights = np.zeros_like(indices)
        weights[:, 0] = 1
        mesh.add(np.array(points), np.tile([0, 1, 0], (len(points), 1)), faces, bones=indices, weights=weights)

    body = spec["body"]
    tail = spec["tail"]
    f, u, r, width = max(body, key=lambda p: p[2])
    rear = side(*tail["root"]) + side(-tail["length"] * .80, tail.get("rise", 0) * tail["length"])
    front = side(body[-1][0] + body[-1][2], body[-1][1])
    patch([front, rear, side(f, u + r), side(f, u, r * width), side(f, u - r), side(f, u, -r * width)],
          [0, B["tail"], 0, 0, 0, 0],
          [(end, 2 + i, 2 + (i + 1) % 4) for end in (0, 1) for i in range(4)])

    # A side ribbon for the neck, widening towards the forehead.
    chain = [body[-1], *spec["neck"]]
    neck = []
    for k in range(5):
        f, u, r, _ = chain[round(k * (len(chain) - 1) / 4)]
        neck.extend([side(f - r, u), side(f + r, u)])
    patch(neck, np.repeat(np.arange(1, 6), 2), [(i, i + 1, i + 2) for i in range(8)])
    bill = spec["bill"]
    tip = side(*bill["root"]) + side(*unit(bill["way"])) * bill["length"]
    f, u, r, wide = spec["head"][0]
    patch([neck[-2], side(f, u + r), tip, side(f, u - r), side(f, u, -r * wide), side(f, u, r * wide)],
          B["head"], [(0, 1, 2), (0, 2, 3), (0, 4, 5), (2, 4, 5)])
    wing = spec["wing"]
    span, chord = wing["span"], wing["chord"]
    f, u, out = wing["shoulder"]
    for x, tag in [(-1, "L"), (1, "R")]:
        arm, hand = B["arm" + tag], B["hand" + tag]
        root = side(f, u, x * out)
        wrist = side(f + wing["bend"], u, x * (out + .46 * span))
        end = side(f - .18 * chord, u, x * (out + span * 1.05))
        patch([root, root + side(-chord, 0), wrist, wrist + side(-chord, 0), end],
              [arm, arm, hand, hand, hand], [(0, 1, 2), (1, 2, 3), (2, 3, 4)])
    table, faces = mesh.merged()
    atlas.write(name + "Outline", table, faces, np.zeros((mesh.count, 2)), [], {})


if __name__ == "__main__":
    for name, make in SPECIES.items():
        build(name, make()[0])
