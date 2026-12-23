"""Bone heat weights for the sculpted body in its standing pose.

blender -b --python Art/Paddler/heat.py -- FOLDER
"""

import sys
from pathlib import Path

import bpy
import numpy as np

folder = Path(sys.argv[-1])
data = np.load(folder / "standing.npz")
names, tails = [str(n) for n in data["names"]], data["tails"]
joints = data["joints"]
mesh = bpy.data.meshes.new("Body")
# Blender's solver only needs a consistent frame, so the kayak axes are used as they are.
mesh.from_pydata(data["place"].tolist(), [], [list(dict.fromkeys(q)) for q in data["quads"].tolist()])
body = bpy.data.objects.new("Body", mesh)
rig = bpy.data.objects.new("Rig", bpy.data.armatures.new("Rig"))
for item in (body, rig):
    bpy.context.collection.objects.link(item)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
for name, head, tail in zip(names, joints, tails):
    if name != "hull":
        bone = rig.data.edit_bones.new(name)
        bone.head, bone.tail = head, tail
bpy.ops.object.mode_set(mode="OBJECT")
body.select_set(True)
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
weights = np.zeros((len(mesh.vertices), len(names)))
index = {g.index: names.index(g.name) for g in body.vertex_groups}
for vertex in mesh.vertices:
    for group in vertex.groups:
        weights[vertex.index, index[group.group]] = group.weight
print("HEAT unweighted", (weights.sum(1) < 0.5).sum(), "of", len(weights))
np.save(folder / "heat.npy", weights)
