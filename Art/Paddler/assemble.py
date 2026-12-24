"""Dress the seated body and write Assets/Models/Paddler.person.

python Art/Paddler/assemble.py FOLDER

Layout: "APER", length of the JSON, JSON, padding to 16, vertices (48 bytes), indices. Bone matrices are identity in
the file's pose, so the game only needs each joint's place.
"""

import json
import struct
import sys
from pathlib import Path

import face as fc
import fast_simplification
import head as hd
import jacket
import legs
import numpy as np
import shade
import skeleton as sk
import spraydeck
import vest
from body import tiles
from hands import shaft_contact, unit
from scipy.spatial import cKDTree
from shapes import Piece, join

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
        ("correction", "u1", 2),
    ]
)
SKIN_ATLAS = {(0, 0): (0, 0), (0, 2): (1, 0), (2, 0): (0, 1), (2, 2): (1, 1)}


def normals_of(place, triangles):
    a, b, c = (place[triangles[:, k]] for k in range(3))
    face = np.cross(b - a, c - a)
    out = np.zeros_like(place)
    for k in range(3):
        np.add.at(out, triangles[:, k], face)
    return unit(out + 1e-14)


def skin_piece(seated):
    """Head and hands only. Everything else is under cloth."""
    place, quads, uv, tile = seated["place"], seated["quads"], seated["uv"], tiles(seated["uv"])
    pieces = []
    for look, columns in (("Face", (0,)), ("Hands", (2,))):
        mine = np.isin(tile[:, 0], columns) & np.isin(tile[:, 1], (0, 2))
        middle = place[quads].mean(1)
        if look == "Face":
            # The mouth is lined, so parted lips show dark. The hidden scalp stays out.
            mine |= (tile[:, 0] == 1) & np.isin(tile[:, 1], (0, 2))
            mine &= (middle[:, 1] < hd.cap_line(middle[:, 2]) + 0.03) & (middle[:, 1] > 0.63)
        q, t = quads[mine], uv[mine]
        corner = tile[mine]
        spot = np.zeros_like(t)
        for key, cell in SKIN_ATLAS.items():
            at = (corner == key).all(1)
            spot[at] = ((t[at] - key) * 0.98 + 0.01 + cell) / 2
        inside = corner[:, 0] == 1
        spot[inside] = [0.002, 0.998]
        keys = np.concatenate([q.reshape(-1, 1), np.round(spot.reshape(-1, 2) * 65535)], 1).astype(int)
        unique, first, inverse = np.unique(keys, axis=0, return_index=True, return_inverse=True)
        f = inverse.reshape(-1, 4)
        ids = unique[:, 0]
        coords = spot.reshape(-1, 2)[first]
        piece = Piece(
            look,
            place[ids],
            np.vstack([f[:, [0, 1, 2]], f[:, [0, 2, 3]]]),
            np.stack([coords[:, 0], 1 - coords[:, 1]], 1),
            weights=seated["weights"][ids],
        )
        piece.tags["normals"] = normals_of(place, np.vstack([quads[:, [0, 1, 2]], quads[:, [0, 2, 3]]]))[ids]
        pieces.append(piece)
    return pieces


def dress(folder):
    seated = np.load(folder / "seated.npz")
    joints, eyes = seated["joints"], seated["eyes"]
    rng = np.random.default_rng(4)
    torso = jacket.Torso()
    shell = jacket.raglan(joints, torso)
    pieces = [shell, legs.seat(), *jacket.neck_seal(), fc.collar_floor(joints), *vest.build(torso, shell)]
    for side in "LR":
        pieces.extend([*jacket.wrist_seal(side, joints), legs.trousers(joints, side), *legs.shoe(joints, side)])
    deck = spraydeck.build(np.load(folder / "kayak.npz")["Coaming"], torso)
    for piece in deck:
        share = piece.tags["share"][:, None]
        piece.weights = sk.trunk_weights(piece.place) * share
        piece.weights[:, sk.HULL] += 1 - share[:, 0]
    fc.rig_deck(deck[0])
    face, hands = skin_piece(seated)
    fc.rig_skin(face, eyes)
    normals = face.tags["normals"]
    skull = hd.Skull(face.place)
    lashes, tears = hd.lashes(face.place, eyes, rng)
    for i, piece in enumerate(lashes):
        piece.look = "Brows"
        fc.rig_lash(piece, eyes[i // 2], i // 2, upper=i % 2 == 0)
    for i, piece in enumerate(tears):
        fc.rig_lash(piece, eyes[i], i, False)
    balls = [sk.rigid(p, sk.EYE + i) for i, p in enumerate(hd.eyeballs(eyes))]
    brow = hd.brows(face.place, normals, face.triangles, rng)
    brow.look = "Brows"
    brow.weights = sk.weights(len(brow.place))
    for i, side in enumerate("LR"):
        brow.weights[(brow.place[:, 0] > 0) == i, sk.extra(side, "brow")] = 1
    beard = hd.beard(face.place, normals, face.triangles, rng)
    beard.look = "Beard"
    beard.weights = face.weights[cKDTree(face.place).query(beard.place)[1]]
    hair = hd.hair(face.place, normals, face.triangles, rng)
    tops = [sk.rigid(p, sk.HEAD) for p in [*hd.cap(skull), hair]]
    head = [face, brow, beard, *tears, *balls, *lashes, *tops, *fc.teeth()]
    for part in head:
        part.place += sk.LIFT
    return [hands, *head, *pieces, *deck], joints, eyes.mean(0) + sk.LIFT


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
    return table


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


def reduced(look, piece, table, level):
    if level == 0:
        return table, piece.triangles
    if look in ("Beard", "Tear", "Teeth", "Brows", "Hair", "Shoe", "Trousers"):
        return None
    if level == 2 and look in ("Piping", "Steel", "Plastic", "Zip", "Loop", "Reflector"):
        return None
    share = (0.19, 0.029)[level - 1]
    if look in ("Cap", "Peak", "Eye"):
        share = max(share, 0.11)
    place, triangles = fast_simplification.simplify(
        piece.place.astype(np.float32), piece.triangles.astype(np.int32), target_reduction=1 - share, agg=6
    )
    if len(triangles) == 0:
        return None
    # Buckles, webbing and the folded hem have both sides within a millimetre of each other.
    # Penalise sampling the wrong side when transferring the normal, the shadow and the cut.
    if look in ("Face", "Hands", "Eye"):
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
    return selected, triangles


def corrections(place, joints):
    """In the order of Body.sleeveCorrection, one scalar displacement per joint."""
    masks = []
    for sign, side in zip((-1, 1), "LR"):
        for bone in (sk.SHOULDER, sk.ELBOW):
            d = np.linalg.norm(place - joints[sk.arm(side, bone)], axis=1)
            mask = sk.step(0.138, 0.060, d)
            if bone == sk.SHOULDER:
                mask *= sk.step(0.118, 0.185, sign * place[:, 0])
            masks.append(mask)
    return np.stack([np.argmax(masks, axis=0), np.round(255 * np.max(masks, axis=0))], 1)


def main(folder):
    pieces, joints, eyes = dress(folder)
    groups = {}
    for piece in pieces:
        if "normals" not in piece.tags:
            piece.tags["normals"] = normals_of(piece.place, piece.triangles)
        groups.setdefault(piece.look, []).append(piece)
    looks = {look: join(group) for look, group in groups.items()}
    shade.bake(looks)
    vertices, indices, parts, start, base = [], [], [], 0, 0
    for look, piece in looks.items():
        assert np.isfinite(piece.place).all() and np.isfinite(piece.tags["normals"]).all(), look
        assert np.allclose(piece.weights.sum(1), 1), look
        light = piece.tags["open"]
        if look in ("Face", "Hands"):
            light = settled(light, piece, 5)
        table = pack(piece, light, piece.tags.get("thin", 0))
        if look == "Jacket":
            table["correction"] = corrections(piece.place, joints)
        for level in range(3):
            # Reuse the finer indices where chords would cut through the shaft, cap or foam.
            if (look == "Hands" and level == 2) or (level == 1 and look in ("Webbing", "Peak", "Reflector")):
                parts.append(dict(parts[-1], level=level))
                continue
            mesh = reduced(look, piece, table, level)
            if mesh is None:
                continue
            points, triangles = mesh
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
            "eyes": eyes.round(6).tolist(),
        }
    ).encode()
    header += b" " * (-(8 + len(header)) % 16)
    OUT.mkdir(parents=True, exist_ok=True)
    with open(OUT / "Paddler.person", "wb") as sink:
        sink.write(b"APER" + struct.pack("<I", len(header)) + header)
        sink.writelines(block.tobytes() for block in vertices + indices)
    for level in range(3):
        print("Level", level, sum(p["count"] // 3 for p in parts if p["level"] == level), "triangles")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
