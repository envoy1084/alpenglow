"""Unit responses. Recolour in linear light, with the live sky and the four lamp dimmers."""

import math
import sys
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from charts import SIZE
from sources import BUILD

scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.render.use_simplify = True
scene.cycles.texture_limit_render = "2048"
scene.cycles.samples = int(sys.argv[-1])
scene.cycles.max_bounces = 3
scene.cycles.diffuse_bounces = 3
scene.cycles.sample_clamp_indirect = 3
scene.cycles.use_adaptive_sampling = False
prefs = bpy.context.preferences.addons["cycles"].preferences
prefs.compute_device_type = "METAL"
prefs.get_devices()
for device in prefs.devices:
    device.use = device.type == "METAL"
scene.cycles.device = "GPU"
scene.world = bpy.data.worlds.new("sky")

background = scene.world.node_tree.nodes["Background"]
background.inputs[0].default_value = (1, 1, 1, 1)
bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, -0.05))
water = bpy.context.object
water.data.materials.append(bpy.data.materials["beam"])
bpy.ops.object.select_all(action="DESELECT")
image = bpy.data.images.new("Light", SIZE, SIZE, float_buffer=True)
image.colorspace_settings.name = "Non-Color"
# Freeze decimation once, otherwise Blender evaluates the whole gear library for each pass.
for item in scene.objects:
    if item.name.startswith("SM_") and item.type == "MESH":
        item.select_set(True)
        bpy.context.view_layer.objects.active = item
bpy.ops.object.convert(target="MESH")
bpy.ops.object.select_all(action="DESELECT")
seen = set()
for item in scene.objects:
    if item.type != "MESH" or "Light" not in item.data.uv_layers:
        continue
    item.data.uv_layers.active = item.data.uv_layers["Light"]
    item.data.uv_layers.active.active_render = True
    item.select_set(True)
    bpy.context.view_layer.objects.active = item
    for mat in item.data.materials:
        if mat in seen:
            continue
        seen.add(mat)
        nodes = mat.node_tree.nodes
        nodes["Principled BSDF"].inputs["Base Color"].default_value = mat.diffuse_color
        dest = nodes.new("ShaderNodeTexImage")
        dest.image = image
        nodes.active = dest

    # A single Cycles bake per layer. Keep each leaf's vertex range for the last, closed pass.
    if item.get("side"):
        group = item.vertex_groups.new(name=f"door{item['side']}")
        group.add(list(range(len(item.data.vertices))), 1, "REPLACE")
bpy.context.view_layer.objects.active = bpy.data.objects["floor"]
bpy.ops.object.join()
receiver = bpy.context.object
mesh = receiver.data
rest = np.empty((len(mesh.vertices), 3), "f4")
mesh.vertices.foreach_get("co", rest.ravel())
leaves = {}
for side in (-1, 1):
    group = receiver.vertex_groups[f"door{side}"]
    leaves[side] = [v.index for v in mesh.vertices if any(g.group == group.index for g in v.groups)]
print("Received", len(mesh.polygons), "faces", len(seen), "materials", flush=True)

lamp = bpy.data.lights.new("Pool", "SPOT")
lamp.spot_size = math.radians(140)
lamp.spot_blend = 0.55
lamp.shadow_soft_size = 0.05
fixture = bpy.data.objects.new("Pool", lamp)
scene.collection.objects.link(fixture)
lamps = scene["lamps"]
for index, name in enumerate(["table", "boat", "wall", "bench", "open", "shut"]):
    sky = index >= 4
    background.inputs[1].default_value = float(sky)
    x, y, z, power = lamps[min(index, 3)]
    lamp.energy = 0 if sky else power
    fixture.location = (x, y, z + 0.03)
    swing = 0 if name == "shut" else math.radians(92)
    moved = rest.copy()
    for side, indices in leaves.items():
        pivot = np.array([side * 1.53, 1.63])
        co, si = math.cos(swing), math.sin(-side * swing)
        moved[indices, :2] = (rest[indices, :2] - pivot) @ np.array([[co, si], [-si, co]]) + pivot
    mesh.vertices.foreach_set("co", moved.ravel())
    mesh.update()
    bpy.context.view_layer.update()
    bpy.ops.object.bake(
        type="DIFFUSE",
        pass_filter={"DIRECT", "INDIRECT"},
        uv_layer="Light",
        use_clear=True,
        margin=2,
        margin_type="EXTEND",
    )
    values = np.empty((SIZE, SIZE, 4), "f4")
    image.pixels.foreach_get(values.ravel())
    level = values[:, :, :3] @ [0.45, 0.45, 0.1]
    print(name, np.percentile(level, [50, 90, 95, 99, 100]), flush=True)
    if not np.isfinite(level).all() or level.max() < 0.002:
        raise ValueError(name + " bake failed")
    np.save(BUILD / (name + ".npy"), level.astype("f4"))
