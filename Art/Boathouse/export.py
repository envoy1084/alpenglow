"""Room vertices keep material and irradiance coordinates separate. See Boathouse.metal."""

import json
import re
import struct

import bpy
import numpy as np
from export_model import octahedral
from sources import BUILD

VERTEX = np.dtype(
    [("place", "<f4", 3), ("normal", "<i2", 2), ("uv", "<f4", 2), ("chart", "<u2", 2), ("tone", "u1", 4)]
)
TIMBER = {
    "floor": (0.60, [1.35, 1.16, 1]),
    "old": (0.55, [1.25, 1.02, 0.82]),
    "beam": (0.50, [0.98, 0.76, 0.58]),
    "roof": (0.50, [1.05, 0.84, 0.65]),
    "door": (0.50, [1.1, 0.92, 0.77]),
    "ply": (0.8, [1.8, 1.44, 1.2]),
    "shingle": (0.73, [0.70, 0.60, 0.54]),
}
# Surface numbers in the fragment shader. Flat colours are linear.
PLAIN = {
    "iron": (4, [0.04, 0.037, 0.031]),
    "brass": (5, [0.75, 0.46, 0.17]),
    "hemp": (6, [0.42, 0.31, 0.19]),
    "paper": (7, [0.78, 0.75, 0.68]),
    "photo": (8, [1, 1, 1]),
    "relief": (9, [1, 1, 1]),
    "bulb": (10, [1, 0.9, 0.7]),
}


def finish(item, mat):
    name = re.sub(r"\.\d+$", "", mat.name)
    if name in TIMBER:
        rate, tint = TIMBER[name]
        return (
            "fine_grained_wood" if name == "ply" else "rough_wood",
            {"floor": 1, "shingle": 2, "door": 3}.get(name, 0),
            tint,
            rate,
        )
    if name in PLAIN:
        kind, tint = PLAIN[name]
        return {"photo": "Journal", "relief": "plywood"}.get(name, ""), kind, tint, 1
    if name.endswith("_flame"):
        return "", 5, [0.4, 0.22, 0.09], 1
    if name.endswith("_glass"):
        return "", 11, [0.44, 0.50, 0.51], 1
    if item.get("prop"):
        return name, 12, [1, 1, 1], 1
    # Loose gear uses the material library already resident for the player's kayak.
    for n in mat.node_tree.nodes:
        if n.type == "TEX_IMAGE" and n.image and "_BC" in n.image.name:
            key = n.image.name.split("_BC")[0].removeprefix("T_")
            variant = name.split("_", 2)[-1]
            tint = {
                "Coated_Lagoon": [0.025, 0.45, 3.5],
                "Coated_Ink": [0.08, 0.09, 0.15],
                "Polymer_Rescue": [6, 1.2, 0.4],
                "Polymer_Ocean": [0.3, 1.5, 4],
                "Clear_Aqua": [0.5, 0.85, 1],
            }.get(variant, [1, 1, 1])
            return "@" + key, 12, tint, 1
    raise ValueError((item.name, name))


def read(collection, field, channels, dtype="f4"):
    array = np.empty((len(collection), channels), dtype)
    collection.foreach_get(field, array.ravel())
    return array


def pieces(item, mesh, far):
    vertices = read(mesh.vertices, "co", 3)
    corners = read(mesh.loops, "vertex_index", 1, "i4").ravel()
    triangles = read(mesh.loop_triangles, "loops", 3, "i4")
    slots = read(mesh.loop_triangles, "material_index", 1, "i4").ravel()
    world = np.array(item.matrix_world)
    points = np.zeros(len(corners), VERTEX)
    points["place"] = vertices[corners] @ world[:3, :3].T + world[:3, 3]
    if far and "lamp" in item:
        # At this distance the glowing glass and the bulb cover the same few pixels.
        points["place"] = vertices[corners] * [4, 4, 2] + world[:3, 3]
    points["normal"] = octahedral(read(mesh.corner_normals, "vector", 3) @ np.linalg.inv(world[:3, :3]))
    points["tone"] = np.array([128, 128, 128, 255])
    if item.get("timber"):
        tone = read(mesh.color_attributes["tone"].data, "color", 4)
        points["tone"] = np.clip(tone * [128, 128, 128, 255], 0, 255)
    if mesh.uv_layers:
        uv = read(mesh.uv_layers[0].data, "uv", 2)
        points["uv"] = uv * [1, -1] + [0, 1]
    if "Light" in mesh.uv_layers:
        light = read(mesh.uv_layers["Light"].data, "uv", 2)
        assert np.all((light > 0) & (light < 1))
        points["chart"] = np.rint(light * 65535)
    if item.name == "relief":
        # Geometric face normals come from the pixel derivatives. Keep only one vertex at each point.
        points["normal"] = 0
        points["uv"] = vertices[corners, :2] * [1 / 1.95, -1 / (1.95 * 86 / 166)] + 0.5
    for index in np.unique(slots):
        mat = mesh.materials[index]
        texture, kind, tint, scale = finish(item, mat)
        if far:
            texture = ""
            tint = (np.array(tint) * [0.20, 0.145, 0.091]).tolist()
        part = (
            texture,
            kind,
            tuple(tint),
            scale,
            item.get("side", 0),
            item.get("lamp", -1),
            item.name.startswith("tie"),
        )
        yield part, points[triangles[slots == index].ravel()]


def write(far=False):
    groups = {}
    shell = {"walls", "floor", "beams", "courses", "leaf-1", "leaf1", "trim", "table", "legs", "bench"}
    bpy.context.view_layer.update()
    deps = bpy.context.evaluated_depsgraph_get()
    for item in bpy.context.scene.objects:
        if item.type not in ("MESH", "CURVE") or item.hide_render:
            continue
        bulb = "lamp" in item and not item.get("prop")
        if far and item.name not in shell and not bulb:
            continue
        node = item if far else item.evaluated_get(deps)
        mesh = node.to_mesh()
        mesh.calc_loop_triangles()
        for key, chunk in pieces(item, mesh, far):
            groups.setdefault(key, []).append(chunk)
        node.to_mesh_clear()
    points, indices, parts = [], [], []
    start = base = 0
    for (skin, kind, tint, scale, side, lamp, tie), chunks in groups.items():
        raw = np.concatenate(chunks)
        unique, ids = np.unique(raw.view("V32"), return_inverse=True)
        parts.append(
            {
                "skin": skin,
                "kind": kind,
                "tint": tint,
                "scale": scale,
                "side": side,
                "lamp": lamp,
                "tie": tie,
                "start": start,
                "count": raw.size,
            }
        )
        points.append(unique)
        indices.append((ids.ravel() + base).astype("<u4"))
        base += unique.size
        start += raw.size
    head = json.dumps({"vertices": base, "indices": start, "parts": parts}).encode()
    head += b" " * (-len(head) % 4)
    path = BUILD / ("BoathouseFar.room" if far else "Boathouse.room")
    with path.open("wb") as out:
        out.write(struct.pack("<4sI", b"ABH1", len(head)))
        out.write(head)
        np.concatenate(points).tofile(out)
        np.concatenate(indices).tofile(out)
    print(path.name, base, "vertices", start // 3, "triangles", path.stat().st_size, "bytes", flush=True)
    print("SKINS", sorted({k[0] for k in groups}), flush=True)
