"""Dress the seated body and write Assets/Models/Paddler.person.

python Art/Paddler/assemble.py FOLDER

Layout: "APER", length of the JSON, JSON, padding to 16, vertices (48 bytes), indices, and how
each expression moves the first vertices and each key pose of the arms the ones after those (10 bytes for each vertex and
shape). Bone matrices are identity in
the file's pose, so the game only needs each joint's place.
"""

import json
import pickle
import struct
import sys
from pathlib import Path

import arms
import fast_simplification
import garment
import legs
import numpy as np
import portrait
import shade
import skeleton as sk
import sleeves
import spraydeck
import tailor
import vest
import watch
from hands import shaft_contact, unit
from correctives import Keys
from scipy.spatial import cKDTree
from shapes import join
from skeleton import step
from tops import JACKET, SHIRT
from trunk import Trunk
from visage import SHAPES

OUT = Path(__file__).resolve().parents[2] / "Assets/Models"
VERTEX = np.dtype(
    [
        ("place", "<f4", 3),
        ("normal", "<i2", 2),
        ("uv", "<f4", 2),
        ("bones", "u1", 8),
        ("weights", "u1", 8),
        ("seam", "<f4"),
        ("open", "u1"),
        ("soft", "u1"),
        ("grip", "u1", 2),
    ]
)
OFFSET = np.dtype([("place", "<i2", 3), ("normal", "i1", 4)])
# The farthest any shape moves a point, in metres.
REACH, FOLD_REACH = 0.05, 0.12
SKINS = ("Face", "Scalp", "Hands", "Arms")


def normals_of(place, triangles):
    a, b, c = (place[triangles[:, k]] for k in range(3))
    face = np.cross(b - a, c - a)
    out = np.zeros_like(place)
    for k in range(3):
        np.add.at(out, triangles[:, k], face)
    return unit(out + 1e-14)


def draped(folder, top):
    """The cloth of a garment as it was cut, and what each simulation got and gave."""
    names = [(folder / f"{top.name}_run{k}.npz", folder / f"{top.name}_draped{k}.npz") for k in range(tailor.RUNS)]
    return np.load(folder / f"{top.name}.npz"), [(np.load(a), np.load(b)["place"]) for a, b in names]


def sewn(folder, keys, top, cloth, runs):
    """Learning the folds takes minutes, so they are kept until the cloth or the way they are learned changes."""
    kept = folder / f"{top.name}_sewn.pickle"
    sources = [Path(garment.__file__), Path(tailor.__file__), *folder.glob(f"{top.name}_draped[0-9].npz")]
    if kept.exists() and kept.stat().st_mtime > max(source.stat().st_mtime for source in sources):
        return pickle.loads(kept.read_bytes())
    piece = garment.build(keys, top, cloth, runs)
    kept.write_bytes(pickle.dumps(piece))
    return piece


def dress(folder):
    seated = np.load(folder / "seated.npz")
    joints, eyes = seated["joints"], seated["eyes"]
    rng = np.random.default_rng(4)
    figure, keys = tailor.load(folder), Keys(joints)
    cloth, runs = draped(folder, SHIRT)
    shirt = sewn(folder, keys, SHIRT, cloth, runs)
    jacket = sewn(folder, keys, JACKET, *draped(folder, JACKET))
    torso = Trunk(figure, runs[0][1][tailor.DRESS + tailor.SIT - 1], cloth["along"])
    foam = vest.build(torso, shirt)
    pieces = [legs.seat(), *foam]
    for worn, top in ((shirt, SHIRT), (jacket, JACKET)):
        garment.tuck(worn, foam, torso)
        parts = garment.cuffed(worn, top)
        for part in parts:
            part.tags["hang"] = garment.hung(part)
        pieces += [*parts, garment.collar_floor(worn, top.look + "Floor")]
    pieces += watch.build(jacket, joints)
    for side in "LR":
        pieces.extend([legs.trousers(joints, side), *legs.shoe(joints, side)])
    deck = spraydeck.build(np.load(folder / "kayak.npz")["Coaming"], torso)
    for piece in deck:
        share = piece.tags["share"][:, None]
        piece.weights = torso.weights(piece.place) * share
        piece.weights[:, sk.HULL] += 1 - share[:, 0]
    spraydeck.loosen(deck[0])
    collar = portrait.Collar(figure, SHIRT.reach(figure))
    head, visage = portrait.build(eyes, collar, rng)
    return [*head, *arms.build(figure, keys, seated), *pieces, *deck], joints, visage, keys


def pack(piece, open_, thin):
    normal = piece.tags.get("normals")
    if normal is None:
        normal = normals_of(piece.place, piece.triangles)
    n = normal / np.maximum(np.abs(normal).sum(1, keepdims=True), 1e-9)
    flat = np.where(n[:, 2:3] >= 0, n[:, :2], (1 - np.abs(n[:, 1::-1])) * np.where(n[:, :2] >= 0, 1, -1))
    order = np.argsort(-piece.weights, 1)[:, :8]
    share = np.take_along_axis(piece.weights, order, 1)
    share /= share.sum(1, keepdims=True)
    whole = np.floor(share * 255 + 0.5).astype(int)
    whole[:, 0] += 255 - whole.sum(1)
    table = np.zeros(len(piece.place), VERTEX)
    table["place"], table["normal"], table["uv"] = piece.place, np.round(flat * 32767), piece.uv
    table["bones"], table["weights"], table["seam"] = order, whole, piece.seam
    table["open"] = np.round(np.clip(open_, 0, 1) * 255)
    table["soft"] = np.round(np.clip(thin, 0, 1) * 255)
    table["grip"] = np.round(np.clip(piece.tags.get("grip", 0), 0, 1) * 255)
    return table


def nose(place):
    x, y, z = np.abs(place[:, 0]), place[:, 1] - sk.LIFT[1], place[:, 2]
    return step(0.024, 0.017, x) * step(0.728, 0.734, y) * step(0.758, 0.750, y) * step(-0.040, -0.050, z)


def settled(values, piece, rounds):
    """Values evened out over neighbours, also across the cuts of the atlas."""
    _, spot = np.unique(np.round(piece.place, 5), axis=0, return_inverse=True)
    spot = spot.ravel()
    ends = spot[piece.triangles[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)]
    ends = np.vstack([ends, ends[:, ::-1]])
    count = np.bincount(ends[:, 0], minlength=spot.max() + 1)
    whole = np.bincount(spot, values) / np.bincount(spot)
    for _ in range(rounds):
        whole = 0.5 * whole + 0.5 * np.bincount(ends[:, 0], whole[ends[:, 1]], len(whole)) / np.maximum(count, 1)
    return whole[spot]


# Parts the chase camera sees in full.
WHOLE = ("Webbing", "Peak", "Reflector", "Shirt", "Jacket", "Cuff", "Arms", "Cap")


def sparser(piece, table, every=8, wider=6.0):
    """Hair seen from a few metres: fewer and broader cards. A hair has three pairs of points, side by side."""
    keep = np.arange(len(table)).reshape(-1, 3, 2)[::every]
    place = piece.place[keep]
    middle = place.mean(2, keepdims=True)
    selected = table[keep.ravel()].copy()
    selected["place"] = (middle + (place - middle) * wider).reshape(-1, 3)
    one = np.array([[0, 1, 3], [0, 3, 2], [2, 3, 5], [2, 5, 4]])
    triangles = (one[None] + 6 * np.arange(len(keep))[:, None, None]).reshape(-1, 3)
    return selected, triangles, keep.ravel()


def reduced(look, piece, table, level):
    if level == 0:
        return table, piece.triangles, np.arange(len(table))
    if look == "Hair" and level == 1:
        return sparser(piece, table)
    if look in ("Beard", "Down", "ArmHair", "Tear", "Teeth", "Gums", "Brows", "Lashes", "Hair", "Shoe", "Trousers", "Lume"):
        return None
    if level == 2 and look in ("Frame", "Piping", "Steel", "Plastic", "Zip", "Loop", "Reflector", "Dial", "Bezel"):
        return None
    share = (0.19, 0.029)[level - 1]
    if level == 1 and look in ("Neoprene", "Vest", "VestSide", "Face"):
        share = 0.45
    if look in ("Cap", "Peak", "Eye", "Lens", "Frame"):
        share = max(share, 0.11)
    place, triangles = fast_simplification.simplify(
        piece.place.astype(np.float32), piece.triangles.astype(np.int32), target_reduction=1 - share, agg=6
    )
    if len(triangles) == 0:
        return None
    # Buckles, webbing and the folded hem have both sides within a millimetre of each other.
    # Penalise sampling the wrong side when transferring the normal, the shadow and the cut.
    if look in (*SKINS, "Eye"):
        nearest = cKDTree(piece.place).query(place)[1]
    else:
        distance, near = cKDTree(piece.place).query(place, k=12)
        alignment = (normals_of(place, triangles)[:, None] * piece.tags["normals"][near]).sum(2)
        match = np.argmin(distance + 0.005 * (1 - alignment), 1)
        nearest = near[np.arange(len(place)), match]
    selected = table[nearest]
    if look == "Hands":
        previous = place.copy()
        shaft_contact(place, triangles, sk.SHAFT_BIND)
        if np.max(np.linalg.norm(place - previous, axis=1)) > 0.003:
            raise ValueError("Hand simplification cut through the grip")
    selected["place"] = place
    return selected, triangles, nearest


def offsets(piece, source, moves="shapes", turns="turns", reach=REACH):
    """How far each shape moves each point and turns its normal."""
    moves, turns = piece.tags[moves][source], piece.tags[turns][source]
    table = np.zeros(moves.shape[:2], OFFSET)
    table["place"] = np.round(np.clip(moves / reach, -1, 1) * 32767)
    table["normal"][..., :3] = np.round(np.clip(turns / 2, -1, 1) * 127)
    return table


def main(folder):
    pieces, joints, visage, keys = dress(folder)
    groups = {}
    for piece in pieces:
        if "normals" not in piece.tags:
            piece.tags["normals"] = normals_of(piece.place, piece.triangles)
        groups.setdefault(piece.look, []).append(piece)
    looks = {look: join(group) for look, group in groups.items()}
    looks = dict(sorted(looks.items(), key=lambda item: 0 if "shapes" in item[1].tags else 1 if "poses" in item[1].tags else 2))
    shade.bake(looks)
    vertices, indices, shapes, folds, parts, start, base = [], [], [], [], [], 0, 0
    for look, piece in looks.items():
        assert np.isfinite(piece.place).all() and np.isfinite(piece.tags["normals"]).all(), look
        assert np.allclose(piece.weights.sum(1), 1), look
        light = piece.tags["open"]
        if look in SKINS:
            light = settled(light, piece, 5)
        if look == "Face":
            # Light that gets into a nostril comes back dark and red.
            piece.tags["grip"] = np.outer(step(0.50, 0.22, light) * nose(piece.place), [1, 0])
        if look == "Arms":
            # The sleeve that shades the skin here may slide up.
            light = np.maximum(light, 0.55)
        if look in ("Shirt", "Jacket", "Cuff"):
            # The same holds for a sleeve that lies against the vest here and swings clear in a stroke.
            light = settled(np.maximum(light, 0.62 * piece.tags["grip"][:, 0]), piece, 3)
        if look in ("Jacket", "Cuff"):
            piece.tags["grip"] = piece.tags["hang"]
        table = pack(piece, light, piece.tags.get("thin", 0))
        for level in range(3):
            # Reuse the finer indices where chords would cut through the shaft, cap or foam, or let skin through a sleeve.
            if (look == "Hands" and level == 2) or (level == 1 and look in WHOLE):
                parts.append(dict(parts[-1], level=level))
                continue
            mesh = reduced(look, piece, table, level)
            if mesh is None:
                continue
            points, triangles, source = mesh
            if "shapes" in piece.tags:
                assert base == sum(map(len, shapes)), "Pieces with shapes come first"
                shapes.append(offsets(piece, source))
            if "poses" in piece.tags:
                assert base == sum(map(len, shapes + folds)), "Pieces with folds come next"
                folds.append(offsets(piece, source, "poses", "pose_turns", FOLD_REACH))
            vertices.append(points)
            indices.append((triangles + base).astype("<u4"))
            parts.append({"look": look, "start": start, "count": triangles.size, "level": level})
            start += triangles.size
            base += len(points)
    header = json.dumps(
        {
            "vertices": base,
            "indices": start,
            "parts": parts,
            "bones": sk.NAMES,
            "joints": joints.round(6).tolist(),
            "eyes": joints[sk.EYE : sk.EYE + 2].mean(0).round(6).tolist(),
            "shapes": {"names": list(SHAPES), "vertices": sum(map(len, shapes)), "reach": REACH},
            "poses": {
                "start": sum(map(len, shapes)),
                "vertices": sum(map(len, folds)),
                "reach": FOLD_REACH,
                "drivers": keys.header(),
            },
            "sleeves": sleeves.reach(looks["Arms"], joints),
            "globes": [[*(middle + sk.LIFT).round(6).tolist(), round(radius, 6)] for middle, radius in visage.balls],
        }
    ).encode()
    header += b" " * (-(8 + len(header)) % 16)
    OUT.mkdir(parents=True, exist_ok=True)
    with open(OUT / "Paddler.person", "wb") as sink:
        sink.write(b"APER" + struct.pack("<I", len(header)) + header)
        sink.writelines(block.tobytes() for block in vertices + indices + shapes + folds)
    for level in range(3):
        print("Level", level, sum(p["count"] // 3 for p in parts if p["level"] == level), "triangles")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
