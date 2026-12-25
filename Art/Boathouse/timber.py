import random

import bpy
import numpy as np
from mathutils import Vector

random.seed(7)
R = random.uniform


def link(o):
    bpy.context.scene.collection.objects.link(o)
    return o


def surface(name, colour):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*colour, 1)
    return m


OLD = surface("old", (0.22, 0.14, 0.08))
BEAM = surface("beam", (0.17, 0.10, 0.05))
FLOOR = surface("floor", (0.24, 0.15, 0.09))
ROOF = surface("roof", (0.15, 0.10, 0.07))
DOOR = surface("door", (0.18, 0.12, 0.07))
PLY = surface("ply", (0.36, 0.26, 0.16))
IRON = surface("iron", (0.03, 0.028, 0.026))
BRASS = surface("brass", (0.75, 0.46, 0.17))
ROPE = surface("hemp", (0.42, 0.31, 0.19))


# ---- boards: every one its own box, with grain along its length
class Boards:
    def __init__(s, name, mat):
        s.v = []
        s.f = []
        s.uv = []
        s.c = []
        s.name = name
        s.mat = mat

    def add(s, a, b, w, t, up=(0, 0, 1), tone=None, jit=0.0):
        a, b = Vector(a), Vector(b)
        d = b - a
        L = d.length
        d.normalize()
        side = d.cross(Vector(up)).normalized()
        u = side.cross(d).normalized()
        a = a + side * R(-jit, jit) + u * R(-jit, jit)
        b = b + side * R(-jit, jit) + u * R(-jit, jit)
        k = len(s.v)
        tone = tone or R(0.62, 1.12)
        col = (tone, tone * R(0.95, 1.03), tone * R(0.88, 1.04), 1)
        ou, ov = R(0, 9), R(0, 9)
        for e, q in ((0, a), (1, b)):
            for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                s.v.append(q + side * x * w / 2 + u * y * t / 2)
        for f, wd in (((0, 1, 5, 4), w), ((1, 2, 6, 5), t), ((2, 3, 7, 6), w), ((3, 0, 4, 7), t)):
            o2 = R(0, 1)
            s.f.append([k + i for i in f])
            s.uv += [(ou + o2, ov), (ou + o2 + wd, ov), (ou + o2 + wd, ov + L), (ou + o2, ov + L)]
            s.c += [col] * 4
        for f in ((3, 2, 1, 0), (4, 5, 6, 7)):
            s.f.append([k + i for i in f])
            s.uv += [(ou, ov), (ou + w, ov), (ou + w, ov + t), (ou, ov + t)]
            s.c += [tuple(c * 0.8 for c in col[:3]) + (0,)] * 4

    def done(s, bevel=0.004):
        me = bpy.data.meshes.new(s.name)
        me.from_pydata(s.v, [], [f[::-1] for f in s.f])
        u = me.uv_layers.new(name="UV")
        u.data.foreach_set("uv", np.array(s.uv, "f4").reshape(-1, 4, 2)[:, ::-1].copy().ravel())
        c = me.color_attributes.new("tone", "FLOAT_COLOR", "CORNER")
        c.data.foreach_set("color", np.array(s.c, "f4").ravel())
        me.materials.append(s.mat)
        o = link(bpy.data.objects.new(s.name, me))
        m = o.modifiers.new("b", "BEVEL")
        m.width = bevel
        m.segments = 1
        m.limit_method = "ANGLE"
        m.harden_normals = False
        o["timber"] = True
        for p in me.polygons:
            p.use_smooth = False
        return o


W = 3.7
SL = 1.55
Y0, Y1 = -8.2, 1.6
FZ = 0.42
EZ = 2.95
RZ = 5.0
SE = -4.7
DH = 3.15
