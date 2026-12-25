"""Bring the kayak's gear out of Blender, each piece by itself, with the elastic cords as they lie over and without it.

blender -b --disable-autoexec DeckStates.blend --python Art/Gear/export.py
Bake the textures first: Art/Models/skins.py ~/Projects/kayak-ue5/assets/gear/textures T_Gear_
Needs Assets/Models/Kayak.model, whose deck the pieces lie on.

A part's name says when it is there: "+DeckBag" with the deck bag, "+Bottle-PaddleFloat" with the bottle and without
the float. A part without such a name is always there.
"""

import re
import sys
from itertools import product
from pathlib import Path

import bpy
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent / "Waterfront"), str(HERE.parent / "Models")]
from export_model import SWATCH, linear, read  # noqa: E402
from mesh import Mesh, write_model  # noqa: E402
from mounts import MOUNTS, finer, lanyard, moved, solid  # noqa: E402
from tautness import taut  # noqa: E402

MODELS = HERE.parents[1] / "Assets/Models"
# Source: X bow, Y port, Z up. The bow points down -Z in the game.
AXES = np.array([[0, -1, 0], [0, 0, 1], [-1, 0, 0]], np.float32)
# Swatches in sRGB: what the baked maps hold, then what each variant replaces it with.
BASE = {
    "Gear_Coated": "E8AE14", "Gear_Nylon": "333A43", "Gear_Steel": "C5C6C7", "Gear_Polymer": "20262E",
    "Gear_Clear": "DCEBF0", "Kayak_Cord": "343A40",
}
VARIANT = {
    "Coated_Ink": "242933", "Coated_Lagoon": "147C95", "Coated_Ember": "CC4020", "Nylon_Thread": "AEA58A",
    "Metal_Amber": "D28733", "Polymer_Rescue": "EF5819", "Polymer_Ocean": "173D76", "Clear_Aqua": "8DCADD",
    "Cord_Shock": SWATCH["Cord_Shock"], "Cord_Reflective": SWATCH["Cord_Reflective"],
}
PIECES = "DeckBag|DryBag|MapCase|Bottle|PaddleFloat|BilgePump|SparePaddle"
# The clear window shows the map without glass over it. The pump lies under the cords and needs no clips.
SKIPPED = "MapCase_Window|(Carabiner|Rigging).*BilgePump|BilgePump_Rigging"
# Share of the triangles kept near and far.
SHARES = ((0.20, ""), (0.015, "Far"))
# Strands of each elastic, and what may lie under them.
STRANDS = {
    "Front": [((0, 1, 2, 3, 7), ("MapCase",)), ((4, 5), ("Bottle", "PaddleFloat")), ((6, 8), ())],
    "Rear": [((0, 1, 4), ("SparePaddle", "BilgePump")), ((2, 3, 5), ("DryBag", "SparePaddle"))],
}
# Where two strands cross, the first lies on the second.
CROSSINGS = {"Front": {1: 0, 3: 2, 5: 4}, "Rear": {1: 0, 3: 2}}


def skin(material):
    for node in material.node_tree.nodes:
        if node.type == "TEX_IMAGE" and node.image and re.search(r"_BC\b", node.image.name):
            name = re.sub(r"^T_|_BC|\.png$", "", node.image.name)
            variant = re.sub(r"^MI_(Gear|Kayak)_", "", material.name)
            if name in BASE and variant in VARIANT:
                return name, tuple((linear(VARIANT[variant]) / linear(BASE[name])).round(4).tolist())
            return name, (1.0, 1.0, 1.0)
    return None, None


def gather(groups, part, item, table, faces, slot):
    for index in np.unique(slot):
        name, tint = skin(item.data.materials[min(index, len(item.data.materials) - 1)])
        if name:
            corners = table[faces[slot == index].reshape(-1)].view("V24")
            unique, inverse = np.unique(corners, return_inverse=True)
            groups.setdefault((part, (0.0, 0.0, 0.0), name, tint), []).append((unique, inverse.reshape(-1, 3)))


def thinned(item, share):
    """The mesh as it stands now, with only a share of its triangles."""
    count = sum(len(p.vertices) - 2 for p in item.data.polygons)
    result = read(item, max(24, int(count * share)), AXES, np.zeros(3))
    item.modifiers.remove(item.modifiers["Budget"])
    return result


def lay_chart(item, table, faces, slot):
    """The whole of Art/Gear/chart.py lies flat under the window, its top towards the bow."""
    paper = [k for k, m in enumerate(item.data.materials) if skin(m)[0] == "Gear_Survey"]
    corners = np.unique(faces[np.isin(slot, paper)])
    if len(corners):
        place = table["p"][corners][:, [0, 2]]
        table["t"][corners] = (place - place.min(0)) / (place.max(0) - place.min(0))


def pieces(share):
    """Every piece at its place on the deck, and the triangles of each for the cords to lie on."""
    shapes = {}
    for item in bpy.context.scene.objects:
        if item.type != "MESH" or item.hide_render or "Gear_" not in item.name or re.search(SKIPPED, item.name):
            continue
        piece = re.search(PIECES, item.name)[0]
        table, faces, slot = thinned(item, share * (0.35 if "Carabiner" in item.name else 1))
        if piece == "MapCase":
            table, faces, slot = finer(table, faces, slot, 0.015 if share > 0.1 else 0.05)
        shapes.setdefault(piece, []).append((item, table, faces, slot))
    parts = {}
    for piece, items in shapes.items():
        if piece in MOUNTS:
            mount = MOUNTS[piece](np.concatenate([table["p"] for _, table, _, _ in items]))
            for item, table, faces, slot in items:
                moved(table, mount)
                if piece == "MapCase":
                    lay_chart(item, table, faces, slot)
        for shape in items:
            gather(parts, f"+{piece}", *shape)
    line = Mesh()
    lanyard(line, np.concatenate([table["p"] for _, table, _, _ in shapes["BilgePump"]]))
    tint = tuple((linear(SWATCH["Cord_Shock"]) / linear(BASE["Kayak_Cord"])).round(4).tolist())
    parts[("+BilgePump", (0.0, 0.0, 0.0), "Kayak_Cord", tint)] = [g for made in line.groups.values() for g in made]
    return parts, {piece: solid([shape[1:3] for shape in items]) for piece, items in shapes.items()}


def relaxed(source):
    """A copy of the elastic at rest, free of its rig, with the joints, strands and weights of its vertices."""
    item = source.copy()
    item.data = source.data.copy()
    item.modifiers.clear()
    item.parent = None
    bpy.context.collection.objects.link(item)
    rest = np.empty(len(item.data.vertices) * 3)
    item.data.vertices.foreach_get("co", rest)
    joints = {b.name: np.array(b.head_local) for b in source.parent.data.bones}
    order = [g.name for g in item.vertex_groups]
    holds = np.zeros((len(item.data.vertices), 2), int)
    weights = np.zeros((len(item.data.vertices), 2))
    for vertex in item.data.vertices:
        for k, g in enumerate(vertex.groups):
            holds[vertex.index, k], weights[vertex.index, k] = g.group, g.weight
    weights /= weights.sum(1, keepdims=True)
    return item, rest.reshape(-1, 3), joints, order, holds, weights


def strand_of(item):
    """Number of the strand each triangle belongs to. Strands do not touch, so one corner speaks for the triangle."""
    mesh = item.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    mesh.calc_loop_triangles()
    names = [int(g.name[1:3]) for g in item.vertex_groups]
    return np.array([names[mesh.vertices[t.vertices[0]].groups[0].group] for t in mesh.loop_triangles])


def turning(a, b):
    """Rotations that turn each unit vector of `a` into that of `b` the short way."""
    v, c = np.cross(a, b), (a * b).sum(1)
    k = np.zeros((len(a), 3, 3))
    k[:, 0, 1], k[:, 0, 2], k[:, 1, 2] = -v[:, 2], v[:, 1], -v[:, 0]
    k -= k.transpose(0, 2, 1)
    return np.eye(3) + k + k @ k / (1 + c)[:, None, None]


def along(points):
    step = np.gradient(points, axis=0)
    return step / np.linalg.norm(step, axis=1, keepdims=True)


def cords(solids):
    """The elastics for every load that changes them."""
    models = {suffix: {} for _, suffix in SHARES}
    deck = solids[""]
    for end, kinds in STRANDS.items():
        source = next(o for o in bpy.context.scene.objects if o.name.startswith(f"SK_Kayak_Bungee_{end}"))
        item, rest, joints, order, holds, weights = relaxed(source)
        for state in range(max(2 ** len(loads) for _, loads in kinds)):
            place, turns, shown = np.zeros((len(order), 3)), np.tile(np.eye(3), (len(order), 1, 1)), {}
            for number, name in enumerate(order):
                place[number] = joints[name]
            for strands, loads in kinds:
                states = list(product((False, True), repeat=len(loads)))
                if state >= len(states):
                    continue
                part = "".join(("-", "+")[on] + load for on, load in zip(states[state], loads))
                shown.update({strand: part for strand in strands})
                under = [solids[load] for on, load in zip(states[state], loads) if on]
                lines = {}
                for strand in strands if under else ():
                    mine = [i for i, name in enumerate(order) if name.startswith(f"S{strand:02d}_")]
                    before = np.array([joints[order[i]] for i in mine])
                    below = lines.get(CROSSINGS[end].get(strand))
                    after = taut(before @ AXES.T, [deck, *under], below) @ AXES
                    lines[strand] = after @ AXES.T
                    place[mine], turns[mine] = after, turning(along(before), along(after))
            start = np.array([joints[name] for name in order])
            bent = sum(
                weights[:, [k]] * (np.einsum("nij,nj->ni", turns[holds[:, k]], rest - start[holds[:, k]])
                                   + place[holds[:, k]]) for k in range(2))
            item.data.vertices.foreach_set("co", bent.reshape(-1))
            item.data.update()
            for share, suffix in SHARES:
                count = sum(len(p.vertices) - 2 for p in item.data.polygons)
                table, faces, slot = read(item, int(count * share), AXES, np.zeros(3))
                strand = strand_of(item)
                item.modifiers.remove(item.modifiers["Budget"])
                for number, part in shown.items():
                    kept = strand == number
                    gather(models[suffix], part, item, table, faces[kept], slot[kept])
    return models


def main():
    bpy.context.window.scene = bpy.data.scenes["Attached"]
    lying = None
    for share, suffix in SHARES:
        parts, solids = pieces(share)
        lying = lying or solids
        print("MODEL DeckGear" + suffix, *write_model(MODELS / f"DeckGear{suffix}.model", parts), flush=True)
    for suffix, parts in cords(lying | {"": MOUNTS.deck}).items():
        print("MODEL DeckCords" + suffix, *write_model(MODELS / f"DeckCords{suffix}.model", parts), flush=True)


main()
