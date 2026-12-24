"""Bring the rowing boats and the deck gear out of Blender.

blender -b --disable-autoexec RowingBoats.blend --python Art/Waterfront/export_craft.py -- boats
blender -b --disable-autoexec DeckStates.blend --python Art/Waterfront/export_craft.py -- gear
Bake their textures first: Art/Models/skins.py ~/Projects/kayak-ue5/assets/boats/textures T_Boats_ 2048, and T_Gear_.
"""

import re
import sys
from pathlib import Path

import bpy
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent / "Models")]
from export_model import SWATCH, linear, read  # noqa: E402

MODELS = HERE.parents[1] / "Assets/Models"
# Source: X bow, Y port, Z up. The bow points down -Z in the game.
AXES = np.array([[0, -1, 0], [0, 0, 1], [-1, 0, 0]], np.float32)
# Swatches in sRGB: what the baked maps hold, then what each variant replaces it with.
BASE = {
    "Boats_Coated": "205BA4", "Boats_Foam": "EBAD42", "Boats_Webbing": "16325B", "Boats_Zinc": "9FADB1",
    "Boats_Enamel": "A02C24", "Boats_Timber": "914B2D", "Boats_Steel": "BB8346", "Boats_Cord": "BB9B6A",
    "Boats_Polymer": "ECDDBB", "Gear_Coated": "E8AE14", "Gear_Nylon": "333A43", "Gear_Steel": "C5C6C7",
    "Gear_Polymer": "20262E", "Gear_Clear": "DCEBF0", "Kayak_Cord": "343A40", "Kayak_Polymer": "24272C",
}
VARIANT = {
    "Porcelain": "E6E4D4", "Antifouling": "25352F", "Raw": "998270", "Ash": "AB855C", "Mahogany": "742C17",
    "Walnut": "693019", "Hide": "703820", "Copper": "C4794C", "Ink": "14181D", "Plate": "F5F2E4", "Tyre": "282928",
    "Scoop": "287FA1", "Navy": "173446", "Coated_Ink": "242933", "Coated_Lagoon": "147C95", "Coated_Ember": "CC4020",
    "Nylon_Thread": "AEA58A", "Metal_Amber": "D28733", "Polymer_Rescue": "EF5819", "Polymer_Ocean": "173D76",
    "Clear_Aqua": "8DCADD", "Cord_Shock": SWATCH["Cord_Shock"], "Cord_Reflective": SWATCH["Cord_Reflective"],
}
MOORED = r"SM_RowingBoat_{}_(?!QuayRing|MooringLine)"
# Model, scene, what to keep, share of the triangles kept near and far.
JOBS = {
    "boats": [
        ("RowLake", "Lake_Moored", MOORED.format("Lake"), 0.9, 0.022),
        ("RowClassic", "Classic_Moored", MOORED.format("Classic"), 0.9, 0.022),
        ("RowLakeCovered", "Lake_Covered",
         r"Lake_(Keel|Transom|Strake|Rail|Cove|Brass|BowEye|SternEye|Rivets|Decks|Tarp|Ties|Fender)", 0.9, 0.03),
    ],
    # The bungees come along because they stretch over what they hold.
    "gear": [("DeckGear", "Attached", r"Gear_(?!MapCase_Window)|SK_Kayak_Bungee", 0.20, 0.015)],
}


def skin(material):
    for node in material.node_tree.nodes:
        if node.type == "TEX_IMAGE" and node.image and re.search(r"_BC\b", node.image.name):
            name = re.sub(r"^T_|_BC|\.png$", "", node.image.name)
            variant = re.sub(r"^MI_(Rowboat|Gear|Kayak)_|_Hull$", "", material.name)
            if name in BASE and variant in VARIANT:
                return name, (linear(VARIANT[variant]) / linear(BASE[name])).round(4).tolist()
            return name, [1.0, 1.0, 1.0]
    return None, None


def main(job):
    from chandlery import row_fittings
    from mesh import write_model

    for model, scene, keep, near, far in JOBS[job]:
        bpy.context.window.scene = bpy.data.scenes[scene]
        for share, suffix in ((near, ""), (far, "Far")):
            groups = {}
            for item in bpy.context.scene.objects:
                if item.type != "MESH" or item.hide_render or not re.search(keep, item.name):
                    continue
                count = sum(len(p.vertices) - 2 for p in item.data.polygons)
                small = 0.35 if "Rivets" in item.name or "Carabiner" in item.name else 1
                table, faces, slot = read(item, max(24, int(count * share * small)), AXES, np.zeros(3))
                item.modifiers.remove(item.modifiers["Budget"])
                for index in np.unique(slot):
                    name, tint = skin(item.data.materials[min(index, len(item.data.materials) - 1)])
                    # The fitted cover shares the runabout's woven canvas. The coated gear map
                    # washes out the folds in direct sunlight.
                    if model == "RowLakeCovered" and name == "Boats_Coated":
                        name, tint = "Shore_Canvas", (.041, .19, .64)
                    if name:
                        unique, inverse = np.unique(table[faces[slot == index].reshape(-1)].view("V24"), return_inverse=True)
                        groups.setdefault(("", (0.0, 0.0, 0.0), name, tuple(tint)), []).append(
                            (unique, inverse.reshape(-1, 3)))
            if job == "boats" and not suffix:
                row_fittings(model, groups)
            print("MODEL", model + suffix, *write_model(MODELS / f"{model}{suffix}.model", groups), flush=True)


main(sys.argv[-1])
