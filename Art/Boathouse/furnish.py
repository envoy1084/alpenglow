import math
from pathlib import Path

import bpy
from mathutils import Vector
from sources import PH
from timber import BRASS, FZ, IRON, PLY, ROPE, SL, Y1, Boards, R, W, link

S = bpy.context.scene


def bring(path, want):
    with bpy.data.libraries.load(path) as (a, b):
        b.objects = [x for x in a.objects if want(x)]
    for o in b.objects:
        if o and o.name not in S.collection.all_objects:
            link(o)
    return [o for o in b.objects if o]


def group(name, obs, loc, rot, scale=1):
    e = link(bpy.data.objects.new(name, None))
    for o in obs:
        if o.parent is None:
            o.parent = e
    e.location = loc
    e.rotation_euler = rot
    e.scale = (scale,) * 3
    return e


def gear(source):
    KAY = str(Path(source) / "assets") + "/"
    pd = bring(KAY + "paddle/blender/Paddle.blend", lambda n: n.startswith("SM_Paddle"))
    group("Paddle", pd, (W - 0.14, -1.4, 1.52), (math.radians(4), math.radians(90), 0))
    ge = bring(
        KAY + "gear/blender/DeckGear.blend",
        lambda n: (
            n
            in (
                "SM_Gear_DryBag",
                "SM_Gear_DeckBag",
                "SM_Gear_Bottle",
                "SM_Gear_Bottle_Wall",
                "SM_Gear_PaddleFloat",
                "SM_Gear_BilgePump",
            )
        ),
    )
    pos = {
        "SM_Gear_DryBag": (2.35, -1.3, FZ, 0.5),
        "SM_Gear_DeckBag": (2.6, -3.1, FZ, 1.3),
        "SM_Gear_PaddleFloat": (2.2, -2.1, FZ, 2.2),
        "SM_Gear_BilgePump": (-1.75, -3.6, FZ, 1.75),
        "SM_Gear_Bottle": (-1.9, -4.0, FZ, 0),
        "SM_Gear_Bottle_Wall": (-1.9, -4.0, FZ, 0),
    }
    for o in ge:
        x, y, z, r = pos[o.name.split(".")[0]]
        o.location = (x, y, z)
        o.rotation_euler = (0, 0, r)


# ---- props
def prop(name, loc, rz=0, s=1, rx=0):
    a = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(PH / name / (name + ".gltf")))
    new = [o for o in bpy.data.objects if o not in a]
    for o in [o for o in new if o.name.startswith("Icosphere")]:
        new.remove(o)
        bpy.data.objects.remove(o)
    for o in new:
        if o.type == "MESH":
            o["prop"] = name
        for c in o.users_collection:
            if c != S.collection:
                c.objects.unlink(o)
        if o.name not in S.collection.objects:
            link(o)
    return group("P_" + name, new, loc, (rx, 0, rz), s)


prop("wooden_stool_01", (-1.95, -3.05, FZ), 0.4)
prop("modified_thermos", (-1.92, -3.02, FZ + 0.436), 0.3)
prop("wooden_crate_01", (2.4, 1.15, 0.765), 0.1)
prop("wooden_bucket_01", (-2.2, 0.75, FZ), 1)
prop("wicker_basket_01", (3.15, 1.1, 0.765), 0.6)
prop("Lantern_01", (-1.82, -4.35, FZ), 0.5)
prop("vintage_radio_transceiver", (2.95, 1.2, 1.29), 0.15)
prop("bench_vice_01", (2.2, 1.08, 1.29), 0)
prop("small_oil_can_01", (2.55, 1.2, 1.29), 0.3)
prop("metal_toolbox", (3.05, -3.4, FZ), 1.4)
prop("handsaw_wood", (2.19, 1.547, 2.05), math.pi / 2, 1.0, 0)
prop("wooden_hammer_01", (3.05, 1.54, 2.05), 0, 1, 0)
prop("vintage_oil_lamp", (3.38, 1.25, 1.29))
hooks = Boards("hooks", IRON)
for x in (2.1, 2.62, 3.05):
    hooks.add((x, 1.61, 2.031), (x, 1.509, 2.031), 0.011, 0.011)
hooks.done(0.001)
bn = Boards("bench", PLY)
for i in range(3):
    bn.add((1.9, 1.02 + i * 0.19, 1.27), (3.6, 1.02 + i * 0.19, 1.27), 0.188, 0.045)
for xx in (1.98, 3.5):
    bn.add((xx, 0.97, FZ), (xx, 0.97, 1.25), 0.08, 0.08, (0, 1, 0))
    bn.add((xx, 0.95, 1.18), (xx, 1.5, 1.18), 0.08, 0.1)
bn.add((1.95, 1.2, 0.75), (3.55, 1.2, 0.75), 0.4, 0.03)
bn.done()
# ---- prints on the front wall, from the game itself
pics = ["p1", "p2", "p3", "p8", "p5", "p6", "p7", "p9", "p4"]
i = 0
for r_ in range(3):
    for c_ in range(3):
        nme = pics[i % len(pics)]
        i += 1
        im = int(nme[1:]) - 1
        a = 1.5
        hgt = 0.24
        wid = min(0.40, hgt * a)
        x = -3.33 + c_ * 0.56 + R(-0.03, 0.03)
        z_ = 2.42 - r_ * 0.38 + R(-0.02, 0.02)
        t = R(-0.05, 0.05)
        for bw, off, mat in ((0.012, 0, None), (0, -0.0015, im)):
            me = bpy.data.meshes.new("print")
            a_, b_ = wid / 2 + bw, hgt / 2 + bw
            me.from_pydata([(-a_, 0, -b_), (a_, 0, -b_), (a_, 0, b_), (-a_, 0, b_)], [], [(0, 1, 2, 3)])
            uvl = me.uv_layers.new(name="UV")
            cw = min(1, wid / hgt / a)
            uvl.data.foreach_set("uv", [0.5 - cw / 2, 0, 0.5 + cw / 2, 0, 0.5 + cw / 2, 1, 0.5 - cw / 2, 1])
            o = link(bpy.data.objects.new("print", me))
            o.location = (x, Y1 - 0.03 + off, z_)
            o.rotation_euler = (math.radians(2), t, 0)
            if mat is None:
                me.materials.append(bpy.data.materials.get("paper") or bpy.data.materials.new("paper"))
            else:
                me.materials.append(bpy.data.materials.get("photo") or bpy.data.materials.new("photo"))
                for corner in uvl.data:
                    corner.uv.x = (corner.uv.x + im % 3) / 3
                    corner.uv.y = (corner.uv.y + 2 - im // 3) / 3
        bpy.ops.mesh.primitive_uv_sphere_add(
            radius=0.006, segments=12, ring_count=6, location=(x, Y1 - 0.036, z_ + hgt / 2)
        )
        bpy.context.object.data.materials.append(BRASS)


# ---- ropes
def rope(pts, r=0.007, cyc=False, name="rope"):
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = r
    cu.bevel_resolution = 1
    cu.resolution_u = 3
    s = cu.splines.new("NURBS")
    s.points.add(len(pts) - 1)
    s.use_endpoint_u = True
    s.order_u = 4
    for a, b in zip(s.points, pts):
        a.co = (*b, 1)
    s.use_cyclic_u = cyc
    cu.materials.append(ROPE)
    return link(bpy.data.objects.new(name, cu))


def coil(x, y, z, nx, ny, r=0.15, turns=9):
    pts = []
    for i in range(turns * 16 + 1):
        a = 2 * math.pi * i / 16
        k = r + 0.012 * math.sin(i * 0.37)
        s = 0.05 * math.sin(i * 0.21)
        pts.append(
            (
                x + ny * k * 0.62 * math.sin(a) + nx * (0.03 + 0.02 * math.sin(i * 0.5)),
                y - nx * k * 0.62 * math.sin(a) + ny * (0.03 + 0.02 * math.sin(i * 0.5)),
                z - k * 1.45 + k * 1.5 * math.cos(a) + s * 0.2,
            )
        )
    rope(pts, 0.0075)
    peg = Boards("peg", IRON)
    peg.add((x - nx * 0.22, y - ny * 0.22, z - 0.012), (x + nx * 0.08, y + ny * 0.08, z - 0.012), 0.016, 0.02)
    peg.done(0.002)


coil(W - 0.18, -0.8, 2.2, -1, 0)
coil(-SL - 0.12, Y1 - 0.17, 2.35, 0, -1, 0.13, 7)
coil(W - 0.18, -5.65, 2.3, -1, 0, 0.17)
rope(
    [(-1.62, -0.1, 0.43), (-1.3, -0.05, 0.30), (-0.8, 0.05, 0.14), (-0.35, 0.18, 0.18), (0.16, 0.25, 0.17)],
    0.006,
    name="tie",
)
rope(
    [(1.62, -3.7, 0.43), (1.3, -3.58, 0.25), (0.8, -3.4, 0.12), (0.4, -3.18, 0.18), (0.27, -3.02, 0.14)],
    0.006,
    name="tie",
)

LAMPS = [(-2.52, -1.85, 2.25, 330), (0.15, -1.75, 2.72, 950), (-2.55, 0.75, 2.62, 260), (2.6, 0.72, 2.5, 330)]


def hang(index, x, y, z):
    a = prop("hanging_industrial_lamp", (0, 0, 0))
    bpy.context.view_layer.update()

    corners = [o.matrix_world @ Vector(c) for o in a.children_recursive if o.type == "MESH" for c in o.bound_box]
    scale = 0.42 / (max(p.x for p in corners) - min(p.x for p in corners))
    a.scale = (scale,) * 3
    a.location = (x, y, z - min(p.z for p in corners) * scale)
    base = a.location.z + max(p.z for p in corners) * scale - 0.01
    top = 5.015 - 0.51 * abs(x)
    rope([(x, y, base), (x, y, (base + top) / 2), (x, y, top)], 0.005).data.materials[0] = IRON
    for o in a.children_recursive:
        o["lamp"] = index
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.034, segments=18, ring_count=10, location=(x, y, z + 0.05))
    bulb = bpy.context.object
    bulb["lamp"] = index
    bulb.data.materials.append(bpy.data.materials.new("bulb"))


for i, (x, y, z, _) in enumerate(LAMPS):
    hang(i, x, y, z)
