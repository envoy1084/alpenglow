"""Sew a paddling jacket over the standing body and let it settle while the body sits down and takes the paddle.

blender -b --python Art/Paddler/drape.py -- FOLDER

The cloth solver makes the folds. Output: jacket.npz with the garment seated and standing.
"""

import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils.kdtree import KDTree

HERE = Path(__file__).resolve().parent
folder = Path(sys.argv[-1])
stages = np.load(folder / "stages.npz")
bodies, quads = stages["bodies"], stages["quads"]
MOVE, REST = 48, 34


def mesh_object(name, place, faces):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(place.tolist(), [], [list(dict.fromkeys(q)) for q in faces.tolist()])
    item = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(item)
    return item


def animate(item, shapes):
    item.shape_key_add(name="Basis")
    item.data.shape_keys.use_relative = False
    for place in shapes[1:]:
        item.shape_key_add(name="Stage").data.foreach_set("co", np.asarray(place, np.float32).ravel())
    keys = item.data.shape_keys
    for k, block in enumerate(keys.key_blocks):
        block.interpolation = "KEY_LINEAR"
    first, last = keys.key_blocks[0].frame, keys.key_blocks[-1].frame
    keys.eval_time = first
    keys.keyframe_insert("eval_time", frame=1)
    keys.eval_time = last
    keys.keyframe_insert("eval_time", frame=MOVE)


def coordinates(mesh):
    out = np.empty(len(mesh.vertices) * 3)
    mesh.vertices.foreach_get("co", out)
    return out.reshape(-1, 3)


def pattern():
    """The body blown up a little, evenly meshed and cut open at the neck, wrists and hips."""
    item = mesh_object("Jacket", bodies[0], quads)
    bpy.context.view_layer.objects.active = item
    swell = item.modifiers.new("Ease", "DISPLACE")
    swell.strength, swell.mid_level = 0.020, 0
    even = item.modifiers.new("Even", "REMESH")
    even.mode, even.voxel_size = "VOXEL", 0.0115
    calm = item.modifiers.new("Calm", "LAPLACIANSMOOTH")
    calm.iterations, calm.lambda_factor = 6, 0.8
    for modifier in list(item.modifiers):
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    b = bmesh.new()
    b.from_mesh(item.data)
    joints = stages["rest"]

    def cut(point, away, near):
        """Trim a clean edge, and only where `near` holds."""
        piece = [v for v in b.verts if near(v.co)]
        piece += {e for v in piece for e in v.link_edges} | {f for v in piece for f in v.link_faces}
        bmesh.ops.bisect_plane(b, geom=list(piece), plane_co=point, plane_no=away, clear_outer=True)

    cut((0, 0.985, 0), (0, -1, 0), lambda p: abs(p[0]) < 0.24)
    cut((0, 1.497, 0), (0, 1, -0.24), lambda p: p[1] > 1.4 and abs(p[0]) < 0.15)
    for elbow, wrist in ((joints[10], joints[12]), (joints[16], joints[18])):
        along = (wrist - elbow) / np.linalg.norm(wrist - elbow)
        cut(wrist + along * 0.004, along, lambda p: p[0] * wrist[0] > 0.09 and p[1] < 1.0)
    # Cutting away the hands and legs can leave crumbs. The jacket is the largest piece.
    left, pieces = set(b.verts), []
    while left:
        stack, piece = [left.pop()], []
        while stack:
            v = stack.pop()
            piece.append(v)
            for e in v.link_edges:
                w = e.other_vert(v)
                if w in left:
                    left.remove(w)
                    stack.append(w)
        pieces.append(piece)
    pieces.sort(key=len)
    bmesh.ops.delete(b, geom=[v for piece in pieces[:-1] for v in piece], context="VERTS")
    bmesh.ops.remove_doubles(b, verts=b.verts, dist=0.002)
    b.to_mesh(item.data)
    b.free()
    return item


jacket = pattern()
start = coordinates(jacket.data)
tree = KDTree(len(bodies[0]))
for i, p in enumerate(bodies[0]):
    tree.insert(p, i)
tree.balance()
near = [tree.find_n(p, 4) for p in start]
index = np.array([[h[1] for h in hits] for hits in near])
share = np.array([[1 / (h[2] + 1e-4) for h in hits] for hits in near])
share /= share.sum(1, keepdims=True)
weights = (stages["weights"][index] * share[..., None]).sum(1)
link = [[] for _ in start]
for e in jacket.data.edges:
    a, c = e.vertices
    link[a].append(c)
    link[c].append(a)
for _ in range(6):
    weights = np.array([0.5 * weights[i] + 0.5 * weights[n].mean(0) if n else weights[i] for i, n in enumerate(link)])
weights /= weights.sum(1, keepdims=True)


def skin(turns, places):
    out = np.zeros_like(start)
    for bone in range(weights.shape[1]):
        out += weights[:, bone, None] * ((start - stages["rest"][bone]) @ turns[bone].T + places[bone])
    return out


edge = np.zeros(len(start))
count = {}
for q in jacket.data.polygons:
    for pair in q.edge_keys:
        count[pair] = count.get(pair, 0) + 1
rim = {i for pair, n in count.items() if n == 1 for i in pair}
reach = {i: 0 for i in rim}
for step in range(1, 3):
    for i in list(reach):
        for n in link[i]:
            reach.setdefault(n, step)
held = jacket.vertex_groups.new(name="Held")
for i in reach:
    held.add([i], 1.0, "REPLACE")
animate(jacket, [skin(t, p) for t, p in zip(stages["turns"], stages["places"])])

body = mesh_object("Body", bodies[0], quads)
animate(body, bodies)
hit = body.modifiers.new("Collision", "COLLISION")
body.collision.thickness_outer = 0.003
body.collision.cloth_friction = 6

cloth = jacket.modifiers.new("Cloth", "CLOTH")
s = cloth.settings
s.quality = 9
s.mass = 0.3
s.air_damping = 2
s.tension_stiffness = s.compression_stiffness = 45
s.shear_stiffness = 12
s.bending_stiffness = 9
s.tension_damping = s.compression_damping = 8
s.vertex_group_mass = "Held"
s.pin_stiffness = 2
s.bending_damping = 2
s.shrink_min = -0.03
s.effector_weights.gravity = 0.8
c = cloth.collision_settings
c.collision_quality = 4
c.distance_min = 0.0025
c.use_self_collision = True
c.self_distance_min = 0.002
scene = bpy.context.scene
scene.gravity = (0, -9.81, 0)
scene.frame_start, scene.frame_end = 1, MOVE + REST
cloth.point_cache.frame_end = MOVE + REST
for frame in range(1, MOVE + REST + 1):
    scene.frame_set(frame)
fine = jacket.modifiers.new("Fine", "SUBSURF")
fine.render_levels = fine.levels = 1
done = jacket.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
np.savez(folder / "jacket.npz", place=coordinates(done), quads=[list(p.vertices) for p in done.polygons],
         weights=weights, coarse=len(start))
print("DRAPE", len(start), "vertices", len(done.polygons), "faces")
