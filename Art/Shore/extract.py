"""Read scanned rocks, dead wood and plants, and leave each as plain arrays at three levels of detail.

KAYAK_ASSETS=... blender -b --disable-autoexec --python Art/Shore/extract.py [-- NAME ...]

Writes NAME.npz and its maps to research/scratchpad/shore. Axes there are the game's: X right, Y up, Z back.
"""

import json
import os
import re
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np

HERE = Path(__file__).resolve().parent
LIBRARY = Path(os.environ.get("KAYAK_ASSETS", Path.home() / "Projects/kayak-assets"))
OUT = HERE.parents[1] / "research/scratchpad/shore"
AXES = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], np.float32)


def arrays(item, budget, shell):
    """Welded vertices, one per place, normal and UV."""
    if budget:
        # Files split the mesh along the seams of its map. Joined first, it does not crack there when thinned.
        item.modifiers.new("Join", "WELD").merge_threshold = 1e-5
        count = sum(len(p.vertices) - 2 for p in item.data.polygons)
        if budget < count:
            modifier = item.modifiers.new("Budget", "DECIMATE")
            modifier.ratio = budget / count
    if shell:
        # The root scan ends at the lip of a cut bank. Give the exposed rim a bark-covered underside.
        modifier = item.modifiers.new("Back", "SOLIDIFY")
        modifier.solidify_mode = "NON_MANIFOLD"
        modifier.nonmanifold_thickness_mode = "FIXED"
        modifier.thickness = shell
    mesh = item.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    mesh.calc_loop_triangles()
    count, loops = len(mesh.loop_triangles), len(mesh.loops)
    corners, vertex = np.empty(count * 3, np.int32), np.empty(loops, np.int32)
    mesh.loop_triangles.foreach_get("loops", corners)
    mesh.loops.foreach_get("vertex_index", vertex)
    place, normal = np.empty(len(mesh.vertices) * 3, np.float32), np.empty(loops * 3, np.float32)
    mesh.vertices.foreach_get("co", place)
    mesh.corner_normals.foreach_get("vector", normal)
    uv = np.zeros(loops * 2, np.float32)
    mesh.uv_layers.active.data.foreach_get("uv", uv)
    world = np.array(item.matrix_world)[:3, :3]
    place = (place.reshape(-1, 3) @ world.T @ AXES.T)[vertex]
    normal = normal.reshape(-1, 3) @ np.linalg.inv(world) @ AXES.T
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
    flat = np.concatenate([place, normal, np.stack([uv[::2], 1 - uv[1::2]], 1)], 1)[corners]
    points, faces = np.unique(np.round(flat, 5), axis=0, return_inverse=True)
    item.modifiers.clear()
    return points.astype(np.float32), faces.reshape(-1, 3).astype(np.uint32)


def role(image):
    name = image.name.lower()
    for kind, pattern in [("normal", r"nor|normal"), ("rough", r"rough"), ("alpha", r"alpha"),
                          ("color", r"diff|base|color|3dmodel_custom$|red flat stone")]:
        if re.search(pattern, name):
            return kind
    return None


def save_maps(item, name, side):
    """The material's own images, shrunk to `side`."""
    links = item.data.materials[0].node_tree
    for node in links.nodes:
        if node.type != "TEX_IMAGE" or not node.image or not node.image.size[0]:
            continue
        kind = role(node.image)
        if not kind or "dry_diff" in node.image.name:
            continue
        image = node.image.copy()
        wide = min(side, image.size[0])
        image.scale(wide, wide)
        pixels = np.empty(wide * wide * 4, np.float32)
        image.pixels.foreach_get(pixels)
        pixels = pixels.reshape(wide, wide, 4)[::-1]
        np.save(OUT / f"{name}.{kind}.npy", np.round(np.clip(pixels[..., :3], 0, 1) * 255).astype(np.uint8))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    stock = json.loads((HERE / "stock.json").read_text())["scans"]
    wanted = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else stock
    done = set()
    for name in wanted:
        scan = stock[name]
        bpy.ops.wm.read_factory_settings(use_empty=True)
        file = str(LIBRARY / scan["file"])
        if file.endswith(".glb"):
            bpy.ops.import_scene.gltf(filepath=file)
        else:
            bpy.ops.wm.open_mainfile(filepath=file, load_ui=False, use_scripts=False)
        meshes = [o for o in bpy.data.objects if o.type == "MESH" and
                  ("objects" not in scan or o.name in scan["objects"])]
        item = max(meshes, key=lambda o: len(o.data.polygons))
        for layer in bpy.context.view_layer.layer_collection.children:
            layer.exclude = layer.hide_viewport = False
        item.hide_viewport = False
        if name == "Branch":
            # A one-triangle hole in the fork of the scan lets sunlight through.
            branch = bmesh.new()
            branch.from_mesh(item.data)
            bmesh.ops.holes_fill(branch, edges=[e for e in branch.edges if e.is_boundary], sides=3)
            branch.to_mesh(item.data)
            branch.free()
        skin = scan.get("skin", name)
        if skin not in done:
            save_maps(item, skin, scan.get("side", 1024))
            done.add(skin)
        levels = [arrays(item, budget, scan.get("shell")) for budget in scan["budget"]]
        points = levels[0][0]
        # Stand it on its lowest point, middle over the origin.
        shift = np.array([*(points[:, :3].min(0) + points[:, :3].max(0)) / 2])
        shift[1] = points[:, 1].min()
        packed = {}
        for k, (p, f) in enumerate(levels):
            p[:, :3] = (p[:, :3] - shift) * scan.get("scale", 1.0)
            packed[f"points{k}"], packed[f"faces{k}"] = p, f
        np.savez(OUT / f"{name}.npz", **packed)
        print("TAKEN", name, [len(f) for _, f in levels], (np.ptp(levels[0][0][:, :3], axis=0)).round(2), flush=True)


main()
