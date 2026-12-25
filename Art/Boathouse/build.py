"""Blender entry point. All files stay in the bake directory until the build succeeds."""

import sys
from pathlib import Path

import bpy

here = Path(__file__).resolve().parent
sys.path[:0] = [str(here), str(here.parent / "Models")]
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.use_simplify = True
scene.cycles.texture_limit_render = "2048"
scene.render.simplify_subdivision_render = 1

# Each step adds to the same Blender scene. The nails follow the boards they pin down.
import house  # noqa: F401, I001
import table  # noqa: F401
import furnish
import exterior
import charts
import export
from sources import BUILD

scene["lamps"] = [list(map(float, lamp)) for lamp in furnish.LAMPS]
furnish.gear(sys.argv[sys.argv.index("--") + 1])
for obj in scene.objects:
    if obj.type == "MESH" and obj.name.startswith("SM_"):
        count = sum(len(p.vertices) - 2 for p in obj.data.polygons)
        mod = obj.modifiers.new("Budget", "DECIMATE")
        mod.ratio = min(1, max(48, min(11000, count * 0.12)) / count)
courses = exterior.distant_roof()
export.write(far=True)
bpy.data.objects.remove(courses, do_unlink=True)
receivers = charts.unwrap()
export.write()
# The bake needs no subdivision or fine surface maps. Retain the silhouettes for contact shadows.
for obj in list(scene.objects):
    if obj.type not in ("MESH", "CURVE") or obj in receivers:
        continue
    if "lamp" in obj or obj.name.startswith("tie"):
        obj.hide_render = True
        continue
    obj.data.materials.clear()
    obj.data.materials.append(bpy.data.materials["beam"])
for mat in list(bpy.data.materials):
    if not mat.users:
        bpy.data.materials.remove(mat)
bpy.ops.wm.save_as_mainfile(filepath=str(BUILD / "room.blend"))
