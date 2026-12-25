"""Frame and leaves. Pile depths include half a metre below the deepest corner of the surveyed site."""

import bpy
from timber import (
    BEAM,
    DH,
    DOOR,
    EZ,
    FLOOR,
    FZ,
    OLD,
    ROOF,
    RZ,
    SE,
    SL,
    Y0,
    Y1,
    Boards,
    R,
    W,
    link,
)

fl = Boards("floor", FLOOR)
y = Y0
while y < Y1:
    w = min(R(0.13, 0.2), Y1 - y)
    if w < 0.015:
        break
    if y < SE < y + w:
        w = SE - y
    if y + w <= SE:
        c = R(-1.5, 1.5)
        fl.add((-W, y + w / 2, FZ - 0.02), (c - 0.002, y + w / 2, FZ - 0.02), w - 0.007, 0.04, jit=0.002)
        fl.add((c + 0.002, y + w / 2, FZ - 0.02), (W, y + w / 2, FZ - 0.02), w - 0.007, 0.04, jit=0.002)
    else:
        fl.add(
            (-W, y + w / 2, FZ - 0.02),
            (-SL + 0.06 + R(-0.01, 0.012), y + w / 2, FZ - 0.02),
            w - 0.007,
            0.04,
            jit=0.002,
        )
        fl.add(
            (SL - 0.06 + R(-0.01, 0.012), y + w / 2, FZ - 0.02),
            (W, y + w / 2, FZ - 0.02),
            w - 0.007,
            0.04,
            jit=0.002,
        )
    y += w
fl.done()
be = Boards("beams", BEAM)
for sx in (-1, 1):
    be.add((sx * (SL + 0.05), SE, FZ - 0.14), (sx * (SL + 0.05), Y1, FZ - 0.14), 0.14, 0.2)
    for yy in (SE + 0.1, -2.6, -0.5, Y1 - 0.1):
        be.add((sx * (SL + 0.02), yy, -10.5), (sx * (SL + 0.02), yy, FZ - 0.04), 0.17, 0.17, (0, 1, 0))
be.add((-SL - 0.1, SE, FZ - 0.14), (SL + 0.1, SE, FZ - 0.14), 0.14, 0.2)
wall = Boards("walls", OLD)
for sx in (-1, 1):
    y = Y0
    while y < Y1:
        w = min(R(0.15, 0.24), Y1 - y)
        wall.add(
            (sx * (W + 0.02), y + w / 2, -0.1),
            (sx * (W + 0.02), y + w / 2, EZ + 0.12),
            w - R(0.001, 0.006),
            0.026,
            (1, 0, 0),
            jit=0.003,
        )
        y += w
    for yy in (Y0 + 0.1, -5.7, -3.2, -0.8, Y1 - 0.08):
        be.add((sx * (W - 0.08), yy, FZ - 0.1), (sx * (W - 0.08), yy, EZ), 0.15, 0.15, (0, 1, 0))
    be.add((sx * (W - 0.08), Y0, EZ + 0.06), (sx * (W - 0.08), Y1, EZ + 0.06), 0.15, 0.17)
    be.add((sx * (W - 0.06), Y0, 1.55), (sx * (W - 0.06), Y1, 1.55), 0.07, 0.1)


def roofz(x):
    return RZ - (RZ - EZ - 0.15) * abs(x) / W


for yf, dr in ((Y1, 1), (Y0, 0)):
    x = -W
    while x < W:
        w = min(R(0.15, 0.23), W - x)
        xm = x + w / 2
        lo = DH if dr and abs(xm) < SL + 0.02 else -0.1
        if dr and x < -SL - 0.02 < x + w:
            w = -SL - 0.02 - x
            xm = x + w / 2
            lo = -0.1
        if dr and x < SL + 0.02 < x + w:
            w = SL + 0.02 - x
            xm = x + w / 2
            lo = DH
        if w > 0.01:
            wall.add((xm, yf, lo), (xm, yf, roofz(xm) + 0.055), w - R(0.0, 0.005), 0.026, (0, 1, 0), jit=0.003)
        x += w
for sx in (-1, 1):
    be.add((sx * (SL + 0.07), Y1 - 0.06, -10.5), (sx * (SL + 0.07), Y1 - 0.06, DH + 0.1), 0.16, 0.16, (0, 1, 0))
be.add((-SL - 0.25, Y1 - 0.06, DH + 0.08), (SL + 0.25, Y1 - 0.06, DH + 0.08), 0.16, 0.18)
for yy in (-5.7, -3.2, -0.8):
    be.add((-W, yy, EZ + 0.1), (W, yy, EZ + 0.1), 0.15, 0.2)
    be.add((0, yy, EZ + 0.1), (0, yy, RZ - 0.1), 0.13, 0.13, (0, 1, 0))
    for sx in (-1, 1):
        be.add((sx * (W + 0.1), yy, EZ + 0.08), (0, yy, RZ - 0.12), 0.13, 0.16, (0, 1, 0))
        be.add((0, yy, EZ + 0.35), (sx * 1.55, yy, EZ + 1.0), 0.1, 0.1, (0, 1, 0))
yy = Y0 + 0.5
while yy < Y1:
    for sx in (-1, 1):
        be.add((sx * (W + 0.1), yy, EZ + 0.12), (0, yy, RZ - 0.08), 0.07, 0.12, (0, 1, 0))
    yy += 0.62
be.add((0, Y0, RZ - 0.12), (0, Y1, RZ - 0.12), 0.12, 0.16)
for side in [-1, 1]:
    for y in (Y0 + 0.1, -5.7, -3.2, -0.8, Y1 - 0.08):
        be.add((side * 3.62, y, -10.5), (side * 3.62, y, FZ - 0.04), 0.20, 0.20, (0, 1, 0))
    be.add((side * 3.62, Y0, FZ - 0.14), (side * 3.62, Y1, FZ - 0.14), 0.18, 0.2)
    be.add((side * 2.64, Y0, FZ - 0.14), (side * 2.64, Y1, FZ - 0.14), 0.12, 0.2)
be.done(0.008)
wall.done(0.003)
ro = Boards("roof", ROOF)
for sx in (-1, 1):
    n = 17
    for i in range(n):
        t = (i + 0.5) / n
        x = sx * (W + 0.45) * t
        z = RZ + 0.02 - (RZ - EZ - 0.15) * abs(x) / W
        ro.add(
            (x, Y0 - 0.3, z),
            (x, Y1 + 0.6, z),
            (W + 0.45) / n * 1.14 - 0.006,
            0.024,
            (sx * (RZ - EZ - 0.15) / W, 0, 1),
            jit=0.002,
        )
ro.done(0.002)
# ---- doors

for sx in (-1, 1):
    e = link(bpy.data.objects.new("Hinge" + ("L" if sx < 0 else "R"), None))
    e.location = (sx * (SL - 0.02), Y1 + 0.03, 0)
    d = Boards("leaf" + str(sx), DOOR)
    x = 0.01
    while x < SL - 0.05:
        w = min(R(0.15, 0.22), SL - 0.04 - x)
        if w > 0.03:
            d.add(
                (-sx * (x + w / 2), 0, 0.1),
                (-sx * (x + w / 2), 0, DH - 0.02),
                w - R(0.004, 0.009),
                0.03,
                (0, 1, 0),
                jit=0.002,
            )
        x += w
    for z in (0.45, 1.65, 2.8):
        d.add((-sx * 0.03, -0.03, z), (-sx * (SL - 0.06), -0.03, z), 0.03, 0.13, (0, 0, 1))
    d.add((-sx * 0.06, -0.03, 0.52), (-sx * (SL - 0.1), -0.03, 1.58), 0.03, 0.12, (0, 0, 1))
    d.add((-sx * 0.06, -0.03, 1.72), (-sx * (SL - 0.1), -0.03, 2.74), 0.03, 0.12, (0, 0, 1))
    o = d.done(0.003)
    o.parent = e
    o["side"] = sx
