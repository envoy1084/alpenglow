"""The Strandhotel's lake terrace: a stone base in the water, a glazed dining room, and tables under parasols on its roof."""

import numpy as np
import shapely

import garden
import ornament
from mesh import Mesh, unit
from spot import Spot
from surveyed import UP

# Outline in world X and Z, read off SWISSIMAGE, clockwise seen from above.
OUTLINE = [(-926.3, 549.5), (-926.0, 536.0), (-918.5, 530.0), (-906.5, 528.2), (-895.0, 529.8), (-889.5, 534.5), (-889.0, 543.0), (-909.0, 545.0), (-917.0, 550.5)]
CENTRE = np.array([-907.5, 0, 538.0])
# The rubble wall that holds the bank before and beside it, down to the boathouse.
GARDEN = [(-903.6, 529.6), (-902.6, 526.9), (-893.4, 526.9), (-888.8, 531.6), (-884.0, 533.6), (-879.0, 535.0), (-873.2, 537.4), (-869.4, 541.0)]
BANK = 2.15
DECK, SILL, BED = 4.45, 1.75, -6.0
# Where the tables stand, in world X and Z.
TABLES = [(-923, 546), (-923, 541), (-922, 536.5), (-918.5, 533.2), (-914, 532.2), (-917.5, 538.5), (-912.5, 537.5), (-909, 531.6), (-904, 531.5), (-899, 533),
          (-894, 534.5), (-893.5, 539.5), (-899.5, 538.5), (-905.5, 537.5)]
YELLOW, WOOD = (1.2, 0.78, 0.08), (0.42, 0.33, 0.28)


def build(near):
    mesh = Mesh(61)
    ring = np.array(OUTLINE) - CENTRE[[0, 2]]
    flat = shapely.Polygon(ring * [1, -1])
    level = dict(u=[1, 0, 0], v=[0, 0, -1])
    mesh.prism("Built_Limestone", flat.buffer(0.18, join_style="mitre"), [0, DECK - 0.32, 0], **level, depth=0.3, spacing=2.5, tint=(1.0, 0.98, 0.94), grime=0.5)
    # The dining room keeps off the stone base's edge.
    for (x0, z0), (x1, z1) in zip(ring[:7], ring[1:8]):
        p, q = np.array([x0, 0, z0]), np.array([x1, 0, z1])
        way = unit(q - p)
        out = np.cross(way, UP) * -1
        long = np.linalg.norm(q - p)
        axes = np.stack([way, UP, np.cross(way, UP)])
        inward = -np.sign(axes[2] @ out)
        mesh.box("Built_Rubble", p, axes, (0, BED, 0), (long, SILL, inward * 0.6), tint=(1.05, 1.03, 1.0), grime=0.7, moss=0.35)
        mesh.box("Built_Limestone", p, axes, (0, SILL, -inward * 0.08), (long, SILL + 0.12, inward * 0.62), tint=(1.1, 1.1, 1.08), moss=0.2)
        mesh.box("Built_NewBoard", p, axes, (0, DECK - 0.85, inward * 0.3), (long, DECK - 0.3, inward * 0.42), tint=WOOD)
        mesh.box("Built_NewBoard", p, axes, (0, SILL + 0.1, inward * 0.3), (long, SILL + 0.45, inward * 0.42), tint=WOOD)
        bays = max(1, round(long / 1.5))
        for k in range(bays + 1):
            x = long * k / bays
            mesh.box("Built_NewBoard", p, axes, (x - 0.09, SILL + 0.4, inward * 0.28), (x + 0.09, DECK - 0.8, inward * 0.44), tint=WOOD)
        for k in range(bays):
            a, b = p + way * long * k / bays, p + way * long * (k + 1) / bays
            back = axes[2] * inward * 0.4
            pane = [a + back + UP * (SILL + 0.45), b + back + UP * (SILL + 0.45), b + back + UP * (DECK - 0.85), a + back + UP * (DECK - 0.85)]
            if np.cross(pane[1] - pane[0], pane[3] - pane[0]) @ out < 0:
                pane = [pane[1], pane[0], pane[3], pane[2]]
            mesh.quads("Built_Window", [pane], [[[0, 0], [1, 0], [1, 1], [0, 1]]])
        ornament.railing(mesh, [p + UP * DECK, q + UP * DECK], 1.0, 0.12, near=near)
    line = np.array(GARDEN) - CENTRE[[0, 2]]
    for (x0, z0), (x1, z1) in zip(line, line[1:]):
        p, q = np.array([x0, 0, z0]), np.array([x1, 0, z1])
        way, long = unit(q - p), np.linalg.norm(q - p)
        axes = np.stack([way, UP, np.cross(way, UP)])
        mesh.box("Built_Rubble", p, axes, (-0.15, -2, 0), (long + 0.15, BANK, 0.6), tint=(1.0, 0.98, 0.94), grime=0.7, moss=0.45)
        mesh.box("Built_Limestone", p, axes, (-0.18, BANK, -0.06), (long + 0.18, BANK + 0.1, 0.66), tint=(1.0, 1.0, 0.96), moss=0.35)
    for k, (x, z) in enumerate(TABLES):
        spot = Spot(mesh, np.array([x, DECK, z]) - CENTRE * [1, 0, 1], 25 * k, near)
        garden.table(spot, 4, 0.5)
        if k % 3 != 2:
            garden.parasol(spot, YELLOW if k % 2 else (1.0, 0.97, 0.9), 1.5)
    mesh.shade(-1.0)
    return mesh


def solids():
    ring = np.array(OUTLINE) - CENTRE[[0, 2]]
    boxes = []
    for a, b in zip(ring[:7], ring[1:8]):
        (x, z), (dx, dz) = (a + b) / 2, b - a
        boxes.append([x, 0, z, np.hypot(dx, dz) / 2, 5, 0.3, -np.degrees(np.arctan2(dz, dx))])
    line = np.array(GARDEN) - CENTRE[[0, 2]]
    for a, b in zip(line, line[1:]):
        (x, z), (dx, dz) = (a + b) / 2, b - a
        boxes.append([x, 0, z, np.hypot(dx, dz) / 2, BANK, 0.3, -np.degrees(np.arctan2(dz, dx))])
    return [[round(float(k), 3) for k in box] for box in boxes]
