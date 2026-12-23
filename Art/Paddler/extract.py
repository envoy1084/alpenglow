"""Read the sculpted body and the kayak's cockpit out of their Blender files.

blender -b --disable-autoexec human_base_meshes_bundle.blend --python Art/Paddler/extract.py -- body OUT
blender -b --disable-autoexec Kayak.blend --python Art/Paddler/extract.py -- kayak OUT

Everything is written in the game's kayak axes: X right, Y up, -Z ahead, metres.
"""

import sys
from pathlib import Path

import bpy
import numpy as np

BODY = "GEO-body_male_realistic"
HEIGHT = 1.75


def corners(polygon):
    ids = list(polygon.vertices)
    return ids + [ids[-1]] * (4 - len(ids))


def body(out):
    item = bpy.data.objects[BODY]
    if item.name not in bpy.context.scene.collection.all_objects:
        bpy.context.scene.collection.objects.link(item)
    detail = next(m for m in item.modifiers if m.type == "MULTIRES")
    scale = None
    # The sculpt faces -Y with its left hand at +X.
    turn = np.array([[-1, 0, 0], [0, 0, 1], [0, 1, 0]], float)
    for level in (1, 2):
        detail.levels = detail.render_levels = level
        bpy.context.view_layer.update()
        mesh = item.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
        place = np.empty(len(mesh.vertices) * 3)
        mesh.vertices.foreach_get("co", place)
        place = place.reshape(-1, 3)
        scale = scale or HEIGHT / np.ptp(place[:, 2])
        faces = np.empty(len(mesh.loops), int)
        mesh.loops.foreach_get("vertex_index", faces)
        uv = np.empty(len(mesh.loops) * 2)
        mesh.uv_layers[0].data.foreach_get("uv", uv)
        np.savez(out / f"body{level}.npz", place=place @ turn.T * scale, quads=faces.reshape(-1, 4),
                 uv=uv.reshape(-1, 4, 2))
    centre = item.matrix_world.inverted()
    eyes = {}
    for side in "LR":
        eye = bpy.data.objects[f"{BODY}.eye.{side}"]
        eyes[side] = np.array((centre @ eye.matrix_world).translation) @ turn.T * scale
    np.savez(out / "eyes.npz", **eyes)


def kayak(out):
    turn = np.array([[0, -1, 0], [0, 0, 1], [-1, 0, 0]], float)
    parts = {}
    for name in ("Coaming", "Hull"):
        item = bpy.data.objects["SM_Kayak_" + name]
        item.data.calc_loop_triangles()
        parts[name] = np.array([item.matrix_world @ v.co for v in item.data.vertices]) @ turn.T
        parts[name + "_faces"] = np.array([t.vertices for t in item.data.loop_triangles])
    np.savez(out / "kayak.npz", **parts)


kind, folder = sys.argv[sys.argv.index("--") + 1 :]
Path(folder).mkdir(parents=True, exist_ok=True)
{"body": body, "kayak": kayak}[kind](Path(folder))
