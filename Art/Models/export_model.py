"""Turn a Blender file into a game model.

blender -b --disable-autoexec FILE.blend --python Art/Models/export_model.py -- RECIPE LEVEL OUT.model

Game axes: X right, Y up, Z back. A recipe says how the source axes map onto them and which parts to keep.
Layout: "AMDL", length of the JSON, JSON, padding to 16, vertices (position, octahedral normal, UV; 24 bytes), indices.
"""

import json
import re
import struct
import sys
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kayak_repairs import REPAIRS  # noqa: E402

SEEN_FAR = 0.07
RECIPES = {
    # Source: X bow, Y port, Z up. The bow points down -Z in the game.
    "kayak": {
        "axes": [[0, -1, 0], [0, 0, 1], [-1, 0, 0]],
        # The bungees lie differently over every load: Art/Gear/export.py.
        "keep": lambda o: o.name.startswith("SM_Kayak") and not o.hide_render and "Dome" not in o.name,
        "moving": ["SM_Kayak_Skeg", "SM_Kayak_SkegSlider", "SM_Kayak_CompassCard"],
        "repairs": REPAIRS,
        # What the player can take off, by the name that Art/Gear/export.py explains.
        "loose": {"SM_Kayak_Compass": "+Compass", "SM_Kayak_CompassCard": "+Compass", "SM_Kayak_DeckLines": "+DeckLines"},
        # Lets it down on its base, clear of the shaft that passes over it.
        "lower": {"SM_Kayak_Compass": 0.007, "SM_Kayak_CompassCard": 0.007},
        "budget": {"SM_Kayak_Hull": 190000, "SM_Kayak_DeckLines": 70000, "SM_Kayak_HatchCover_Front": 16000,
                   "SM_Kayak_HatchCover_Rear": 16000, "SM_Kayak_HatchCover_Day": 14000, "SM_Kayak_Seat": 22000,
                   "SM_Kayak_PartingLine": 9000},
        "small": 7000,
    },
    # Source: X right blade, Z up, right power face -Y. The same in the game, so -Y becomes +Z, towards the paddler.
    "paddle": {
        "axes": [[1, 0, 0], [0, 0, 1], [0, -1, 0]],
        "keep": lambda o: o.name.startswith("SM_Paddle") and not o.hide_render,
        "moving": [],
        # Longer and shorter paddles move their blades and stretch the shaft.
        "loose": {"SM_Paddle_Blade_L": "Left+Touring", "SM_Paddle_Blade_R": "Right+Touring"},
        "rest": "Shaft",
        "budget": {"SM_Paddle_Blade_L": 22000, "SM_Paddle_Blade_R": 22000, "SM_Paddle_Shaft_L": 9000,
                   "SM_Paddle_Shaft_R": 9000},
        "small": 5000,
        # The carbon weave is drawn at four times the scale of the rest.
        "repeat": {"Paddle_Carbon": 4},
        "crisp": True,
    },
    # Anything modelled for this game. Blender's Y is the front (-Z in the game), Z up. A material's name is its skin.
    # Custom properties: "moving" on an object keeps it a separate part, "tint" (linear RGB) on a material colours it.
    "built": {
        "axes": [[1, 0, 0], [0, 0, 1], [0, -1, 0]],
        "keep": lambda o: not o.hide_render,
        "moving": [],
        "budget": {},
        "small": 0,
    },
}
# Swatches in sRGB: what the baked map holds, then what each variant replaces it with.
SWATCH = {
    "Plastic_Hard": "24272C", "Fabric_Nylon": "353D47", "Cord_Braided": "343A40", "Rubber_Neoprene": "23262A",
    "Plastic_Bone": "E4DDC9", "Plastic_Signal": "DB3620", "Nylon_Ember": "CE501A", "Nylon_Sand": "969181",
    "Nylon_Slate": "1D2734", "Nylon_Thread": "C7BAA0", "Cord_Shock": "1B2429", "Cord_Reflective": "D3D7BA",
    "Rubber_Lip": "3A3936", "Plastic_Coral": "D94F38", "Plastic_Chalk": "D9D9D2",
}
SOURCE = {"Polymer": "Plastic_Hard", "Nylon": "Fabric_Nylon", "Cord": "Cord_Braided", "Neoprene": "Rubber_Neoprene"}


def linear(hexadecimal):
    return np.array([(int(hexadecimal[i : i + 2], 16) / 255) ** 2.2 for i in (0, 2, 4)])


def skin(material):
    """Name of the texture set and the tint that turns its swatch into this variant's."""
    if sys.argv[sys.argv.index("--") + 1] == "built":
        return re.sub(r"\.\d+$", "", material.name), list(material.get("tint", [1, 1, 1]))
    for node in material.node_tree.nodes:
        if node.type == "TEX_IMAGE" and node.image and re.search(r"_BC\b", node.image.name):
            name = re.sub(r"^T_|_BC|\.png$", "", node.image.name)
            variant = re.sub(r"^MI_(Kayak|Paddle)_", "", material.name)
            source = SOURCE.get(name.split("_")[-1])
            if material.name.startswith("MI_") and source and variant in SWATCH:
                return name, (linear(SWATCH[variant]) / linear(SWATCH[source])).tolist()
            return name, [1, 1, 1]
    raise SystemExit(f"{material.name} has no base colour map")


def octahedral(n):
    n = n / np.maximum(np.abs(n).sum(1, keepdims=True), 1e-9)
    flat = np.where(n[:, 2:3] >= 0, n[:, :2], (1 - np.abs(n[:, 1::-1])) * np.where(n[:, :2] >= 0, 1, -1))
    return np.round(flat * 32767).astype("<i2")


def read(item, limit, axes, origin, crisp=False):
    if limit:
        modifier = item.modifiers.new("Budget", "DECIMATE")
        count = sum(len(p.vertices) - 2 for p in item.data.polygons)
        modifier.ratio = min(1, limit / max(1, count))
    mesh = item.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    mesh.calc_loop_triangles()
    count = len(mesh.loop_triangles)
    corners = np.empty(count * 3, np.int32)
    mesh.loop_triangles.foreach_get("loops", corners)
    slot = np.empty(count, np.int32)
    mesh.loop_triangles.foreach_get("material_index", slot)
    vertex = np.empty(len(mesh.loops), np.int32)
    mesh.loops.foreach_get("vertex_index", vertex)
    place = np.empty(len(mesh.vertices) * 3, np.float32)
    mesh.vertices.foreach_get("co", place)
    normal = np.empty(len(mesh.loops) * 3, np.float32)
    mesh.corner_normals.foreach_get("vector", normal)
    uv = np.zeros(len(mesh.loops) * 2, np.float32)
    if mesh.uv_layers:
        mesh.uv_layers.active.data.foreach_get("uv", uv)
    world = np.array(item.matrix_world)
    place = place.reshape(-1, 3) @ world[:3, :3].T + world[:3, 3]
    turn = np.linalg.inv(world[:3, :3])
    normal = normal.reshape(-1, 3) @ turn
    if crisp:
        # Along a tube one long triangle would carry the soft edge of its end all the way to the middle.
        flat = np.empty(count * 3, np.float32)
        mesh.loop_triangles.foreach_get("normal", flat)
        flat = np.repeat(flat.reshape(-1, 3) @ turn, 3, 0)
        hard = (flat * normal[corners]).sum(1) < 0.86
        normal[corners[hard]] = flat[hard]
    table = np.empty(len(vertex), [("p", "<f4", 3), ("n", "<i2", 2), ("t", "<f4", 2)])
    table["p"] = place[vertex] @ axes.T - origin
    table["n"] = octahedral(normal @ axes.T)
    table["t"] = np.stack([uv[::2], 1 - uv[1::2]], 1)
    return table, corners.reshape(-1, 3), slot


def main():
    name, level, out = sys.argv[sys.argv.index("--") + 1 :]
    recipe, level = RECIPES[name], int(level)
    axes = np.array(recipe["axes"], np.float32)
    groups = {}
    for item in [o for o in bpy.data.objects if o.type == "MESH" and recipe["keep"](o)]:
        limit = recipe["budget"].get(item.name, recipe["small"])
        if level:
            size = limit or sum(len(p.vertices) - 2 for p in item.evaluated_get(
                bpy.context.evaluated_depsgraph_get()).data.polygons)
            limit = max(60, int(size * SEEN_FAR))
        if item.name in recipe.get("repairs", {}):
            recipe["repairs"][item.name](item)
        moving = item.name in recipe["moving"] or "moving" in item
        origin = axes @ np.array(item.matrix_world.translation) if moving else np.zeros(3)
        table, faces, slot = read(item, limit, axes, origin, recipe.get("crisp", False))
        lower = recipe.get("lower", {}).get(item.name, 0)
        if moving:
            origin[1] -= lower
        else:
            table["p"][:, 1] -= lower
        for index in np.unique(slot):
            set_, tint = skin(item.data.materials[min(index, len(item.data.materials) - 1)])
            part = recipe.get("loose", {}).get(item.name, recipe.get("rest", ""))
            part = item.name + (part if part.startswith("+") else "") if moving else part
            key = (part, set_, tuple(round(t, 4) for t in tint), tuple(np.round(origin, 5).tolist()))
            corner = faces[slot == index].reshape(-1)
            chunk = table[corner]
            chunk["t"] *= recipe.get("repeat", {}).get(set_, 1)
            groups.setdefault(key, []).append(chunk)
    parts, vertices, indices, base, start = [], [], [], 0, 0
    for (part, set_, tint, origin), chunks in sorted(groups.items()):
        merged = np.concatenate(chunks)
        unique, inverse = np.unique(merged.view("V24"), return_inverse=True)
        vertices.append(unique)
        indices.append((inverse.reshape(-1) + base).astype("<u4"))
        parts.append(dict(name=part, skin=set_, tint=tint, origin=origin, start=start, count=len(merged)))
        base += len(unique)
        start += len(merged)
    head = json.dumps(dict(vertices=base, indices=start, parts=parts)).encode()
    head += b" " * (-(8 + len(head)) % 16)
    with open(out, "wb") as sink:
        sink.write(b"AMDL" + struct.pack("<I", len(head)) + head)
        for block in vertices + indices:
            sink.write(block.tobytes())
    print("MODEL", out, start // 3, "triangles", base, "vertices", len(parts), "parts")


if __name__ == "__main__":
    main()
