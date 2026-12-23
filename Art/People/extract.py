"""Read both sculpted bodies out of the CC0 human base mesh file.

blender -b --disable-autoexec human_base_meshes_bundle.blend --python Art/People/extract.py -- FOLDER

Writes man.npz and woman.npz: X right, Y up, -Z ahead, metres, standing on Y 0.
"""

import sys
from pathlib import Path

import bpy
import numpy as np

TURN = np.array([[-1, 0, 0], [0, 0, 1], [0, 1, 0]], float)
folder = Path(sys.argv[-1])
folder.mkdir(parents=True, exist_ok=True)
for name, source, height in (("man", "GEO-body_male_realistic", 1.78), ("woman", "GEO-body_female_realistic", 1.66)):
    item = bpy.data.objects[source]
    if item.name not in bpy.context.scene.collection.all_objects:
        bpy.context.scene.collection.objects.link(item)
    detail = next(m for m in item.modifiers if m.type == "MULTIRES")
    detail.levels = detail.render_levels = 1
    bpy.context.view_layer.update()
    mesh = item.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    place = np.empty(len(mesh.vertices) * 3)
    mesh.vertices.foreach_get("co", place)
    place = place.reshape(-1, 3)
    scale = height / np.ptp(place[:, 2])
    ground = place[:, 2].min()
    quads, uv = np.empty(len(mesh.loops), int), np.empty(len(mesh.loops) * 2)
    mesh.loops.foreach_get("vertex_index", quads)
    mesh.uv_layers[0].data.foreach_get("uv", uv)
    home = item.matrix_world.inverted()
    eyes = [np.array((home @ bpy.data.objects[f"{source}.eye.{s}"].matrix_world).translation) for s in "RL"]
    shift = np.array([0, 0, ground])
    np.savez(folder / f"{name}.npz", place=(place - shift) @ TURN.T * scale, quads=quads.reshape(-1, 4),
             uv=uv.reshape(-1, 4, 2), eyes=(np.array(eyes) - shift) @ TURN.T * scale)
    print("BODY", name, len(place), "vertices")
