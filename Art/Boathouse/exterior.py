"""Overlapping sawn shingles, bargeboards, strap hinges and blackened nail heads."""

import math

import bpy
from mathutils import Vector
from timber import IRON, OLD, Y0, Y1, Boards, R, W, link, surface

slate = surface("shingle", (0.16, 0.10, 0.07))
shingles = Boards("shingles", slate)
trim = Boards("trim", OLD)
slope = 1.9 / W
for side in (-1, 1):
    for row in range(24):
        x = 4.21 - row * 0.174
        y = Y0 - 0.33
        while y < Y1 + 0.63:
            width = min(R(0.124, 0.192), Y1 + 0.63 - y)
            if width > 0.02:
                depth = R(0.257, 0.266)
                shingles.add(
                    (side * x, y + width / 2, 5.066 - slope * x + R(-0.003, 0.003)),
                    (side * (x - depth), y + width / 2, 5.043 - slope * (x - depth)),
                    width - 0.002,
                    0.018,
                    tone=R(0.65, 1.24),
                )
            y += width
    for y in (Y0 - 0.31, Y1 + 0.61):
        trim.add((side * 4.18, y, 2.87), (0, y, 4.99), 0.062, 0.15)
    trim.add((side * 4.14, Y0 - 0.32, 2.84), (side * 4.14, Y1 + 0.62, 2.84), 0.045, 0.15)
    trim.add((side * 3.73, Y0, 0.32), (side * 3.73, Y1, 0.32), 0.06, 0.13)
    for y in (Y0, Y1):
        trim.add((side * W, y, -0.04), (side * W, y, 3.07), 0.143, 0.13, (0, 1, 0))
for i in range(32):
    y = Y0 - 0.35 + i * 0.335
    for side in (-1, 1):
        shingles.add((side * 0.068, y, 5.06), (side * 0.068, y + 0.36, 5.076), 0.17, 0.03, (side * 0.6, 0, 1))
shingles.done(0).modifiers.clear()
trim.done(0.004)


def distant_roof():
    # A course has the same profile at a distance. The joints along it no longer resolve.
    courses = Boards("courses", slate)
    for side in (-1, 1):
        for row in range(24):
            x = 4.21 - row * 0.174
            courses.add(
                (side * x, -3.15, 5.066 - slope * x),
                (side * (x - 0.26), -3.15, 5.043 - slope * (x - 0.26)),
                10.76,
                0.018,
                tone=R(0.88, 1.04),
            )
        courses.add((side * 0.068, -8.55, 5.07), (side * 0.068, 2.23, 5.07), 0.17, 0.03, (side * 0.6, 0, 1))
    return courses.done(0)


def heads(name, places, n, axis, radius):
    points, faces = [], []
    for pos in places:
        k = len(points)
        for z, r in ((-0.005, radius), (0.001, radius), (0.002, radius * 0.73)):
            for i in range(n):
                angle = i * math.tau / n
                q = Vector((math.cos(angle) * r, math.sin(angle) * r, z))
                points.append(Vector(pos) + Vector((0, 0, 1)).rotation_difference(Vector(axis)) @ q)
        for ring in range(2):
            for i in range(n):
                a = k + ring * n + i
                b = k + ring * n + (i + 1) % n
                faces.append([a, b, b + n, a + n])
        faces.append(list(range(k + 2 * n, k + 3 * n)))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(points, [], faces)
    mesh.materials.append(IRON)
    return link(bpy.data.objects.new(name, mesh))


nails = []
planks = bpy.data.objects["floor"].data
for first in range(0, len(planks.vertices), 8):
    v = [p.co for p in planks.vertices[first : first + 8]]
    for x in (-3.62, -2.64, -1.59, 1.59, 2.64, 3.62):
        if min(a.x for a in v) < x < max(a.x for a in v):
            for y in (v[2].y, v[3].y):
                nails.append((x, y * 0.6 + 0.2 * (v[2].y + v[3].y), v[2].z))
heads("nails", nails, 8, (0, 0, 1), 0.005)
for side, hinge in zip((-1, 1), ("HingeL", "HingeR")):
    strap = Boards("strap", IRON)
    for z in (0.45, 1.65, 2.8):
        strap.add((0, 0.019, z), (-side * 1.05, 0.019, z), 0.009, 0.054)
        strap.add((0, 0.016, z - 0.078), (0, 0.016, z + 0.078), 0.042, 0.04, (0, 1, 0))
    bolts = heads(
        "rivets",
        [(-side * x, 0.024, z) for x in (0.08, 0.27, 0.54, 0.82, 1.0) for z in (0.45, 1.65, 2.8)],
        10,
        (0, 1, 0),
        0.012,
    )
    for item in (strap.done(0.002), bolts):
        item.parent = bpy.data.objects[hinge]
        item["side"] = side
