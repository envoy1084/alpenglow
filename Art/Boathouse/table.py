import math

import bpy
import numpy as np
from relief import CENTRE, PINS, pin
from relief import LENGTH as TL
from relief import WIDTH as TW
from sources import BUILD
from timber import BRASS, FZ, PLY, Boards, link

TX, TY, TZ = CENTRE
carving = np.load(BUILD / "carving.npz")
me = bpy.data.meshes.new("carving")
me.from_pydata(carving["vertices"].tolist(), [], carving["faces"].tolist())
me.materials.append(bpy.data.materials.new("relief"))
rel = link(bpy.data.objects.new("relief", me))
tb = Boards("table", PLY)
T = link(bpy.data.objects.new("Table", None))
T.location = (TX, TY, TZ)
T.rotation_euler = (math.radians(17), 0, 0)
rel.parent = T
rel.location = (0, 0, 0.0)
for a_, b_ in (
    ((-TL / 2 - 0.03, -TW / 2 - 0.02, -0.02), (TL / 2 + 0.03, -TW / 2 - 0.02, -0.02)),
    ((-TL / 2 - 0.03, TW / 2 + 0.02, -0.02), (TL / 2 + 0.03, TW / 2 + 0.02, -0.02)),
):
    tb.add(a_, b_, 0.04, 0.09)
for sx in (-1, 1):
    tb.add((sx * (TL / 2 + 0.02), -TW / 2, -0.02), (sx * (TL / 2 + 0.02), TW / 2, -0.02), 0.04, 0.09)
for i in range(5):
    tb.add(
        (-TL / 2, -TW / 2 + TW * (i + 0.5) / 5, -0.04),
        (TL / 2, -TW / 2 + TW * (i + 0.5) / 5, -0.04),
        TW / 5 - 0.002,
        0.03,
    )
lg = Boards("legs", PLY)
for sx in (-1, 1):
    for sy in (-1, 1):
        lg.add(
            (sx * (TL / 2 - 0.08), sy * (TW / 2 - 0.06), -(TZ - FZ)),
            (sx * (TL / 2 - 0.08), sy * (TW / 2 - 0.06), -0.06 + sy * 0.13),
            0.075,
            0.075,
            (0, 1, 0),
        )
    lg.add((sx * (TL / 2 - 0.08), -TW / 2 + 0.06, -0.5), (sx * (TL / 2 - 0.08), TW / 2 - 0.06, -0.5), 0.05, 0.07)
lg.add((-TL / 2 + 0.08, 0, -0.5), (TL / 2 - 0.08, 0, -0.5), 0.05, 0.07)
tb.done(0.004).parent = T
lg.done(0.004).location = (TX, TY, TZ)
for x, z in PINS:
    px, py = pin(x, z)
    bpy.ops.mesh.primitive_cylinder_add(radius=0.0022, depth=0.11, location=(0, 0, 0))
    c = bpy.context.object
    c.parent = T
    c.location = (px, py, 0.05)
    c.data.materials.append(BRASS)
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.013, segments=32, ring_count=16)
    c = bpy.context.object
    c.name = "pin"
    c.parent = T
    c.location = (px, py, 0.112)
    c.data.materials.append(BRASS)
    bpy.ops.object.shade_smooth()
