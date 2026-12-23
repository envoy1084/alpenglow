"""Dress the seated body and write Assets/Models/Paddler.person.

python Art/Paddler/assemble.py FOLDER

Layout: "APER", length of the JSON, JSON, padding to 16, vertices (40 bytes), indices. Bone matrices are identity in
the file's pose, so the game only needs each joint's place.
"""

import json
import struct
import sys
from pathlib import Path

import face as fc
import head as hd
import numpy as np
import skeleton as sk
import spraydeck
import vest
from body import tiles
from hands import unit
from scipy.spatial import cKDTree
from shapes import Piece, grid, join, soften

OUT = Path(__file__).resolve().parents[2] / "Assets/Models"
VERTEX = np.dtype([("place", "<f4", 3), ("normal", "<i2", 2), ("uv", "<f4", 2), ("bones", "u1", 4),
                   ("weights", "u1", 4), ("seam", "<f4"), ("open", "u1"), ("soft", "u1"), ("spare", "u1", 2)])
SKIN_ATLAS = {(0, 0): (0, 0), (0, 2): (1, 0), (2, 0): (0, 1), (2, 2): (1, 1)}


def normals_of(place, triangles):
    a, b, c = (place[triangles[:, k]] for k in range(3))
    face = np.cross(b - a, c - a)
    out = np.zeros_like(place)
    for k in range(3):
        np.add.at(out, triangles[:, k], face)
    return unit(out + 1e-14)


def nearest_weights(points, source, weights, k=6):
    away, near = cKDTree(source).query(points, k=k)
    share = 1 / (away + 1e-3) ** 2
    return (weights[near] * (share / share.sum(1, keepdims=True))[..., None]).sum(1)


def trunk_weights(place):
    """Foam moves as one with the ribs, and turns a little with the waist."""
    y = place[:, 1]
    out = np.zeros((len(place), len(sk.NAMES)))

    def step(a, b):
        t = np.clip((y - a) / (b - a), 0, 1)
        return t * t * (3 - 2 * t)

    spine, ribs, chest = step(0.14, 0.26), step(0.24, 0.36), step(0.34, 0.52)
    out[:, sk.PELVIS] = 1 - spine
    out[:, sk.SPINE] = spine * (1 - ribs)
    out[:, sk.RIBS] = ribs * (1 - chest)
    out[:, sk.CHEST] = ribs * chest
    return out


def spread(weights, quads, count):
    """Fill in weights of the points a subdivision added, from their neighbours."""
    full = np.zeros((count, weights.shape[1]))
    known = np.zeros(count, bool)
    full[: len(weights)], known[: len(weights)] = weights, True
    pairs = np.concatenate([quads[:, [k, (k + 1) % 4]] for k in range(4)])
    pairs = np.concatenate([pairs, pairs[:, ::-1]])
    while not known.all():
        good = known[pairs[:, 1]] & ~known[pairs[:, 0]]
        total = np.zeros(count)
        np.add.at(full, pairs[good, 0], full[pairs[good, 1]])
        np.add.at(total, pairs[good, 0], 1)
        new = total > 0
        full[new] /= total[new, None]
        known |= new
    return full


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
            mine &= middle[:, 1] < hd.cap_line(middle[:, 2]) + 0.03
        q, t = quads[mine], uv[mine]
        corner = tile[mine]
        spot = np.zeros_like(t)
        for key, cell in SKIN_ATLAS.items():
            at = (corner == key).all(1)
            spot[at] = ((t[at] - key) * 0.98 + 0.01 + cell) / 2
        inside = corner[:, 0] == 1
        spot[inside] = 0.002
        keys = np.concatenate([q.reshape(-1, 1), np.round(spot.reshape(-1, 2) * 65535)], 1).astype(int)
        unique, first, inverse = np.unique(keys, axis=0, return_index=True, return_inverse=True)
        f = inverse.reshape(-1, 4)
        ids = unique[:, 0]
        coords = spot.reshape(-1, 2)[first]
        piece = Piece(look, place[ids], np.vstack([f[:, [0, 1, 2]], f[:, [0, 2, 3]]]),
                      np.stack([coords[:, 0], 1 - coords[:, 1]], 1), weights=seated["weights"][ids])
        piece.tags["normals"] = normals_of(place, np.vstack([quads[:, [0, 1, 2]], quads[:, [0, 2, 3]]]))[ids]
        pieces.append(piece)
    return pieces


def jacket_piece(raw, trunk, body, joints):
    quads = raw["quads"]
    place = raw["place"]
    weights = spread(raw["weights"], quads, len(place))
    arms = weights[:, [i for i in range(7, 19)]].sum(1)
    limbs = weights[:, [i for i in range(8, 19) if i != 13]].sum(1)
    # The front panels reach up to the shoulders, where the cloth comes free again. Under them it stays with the trunk.
    pressed = np.clip((0.580 - place[:, 1]) / 0.040, 0, 1) * np.clip((0.45 - limbs) / 0.15, 0, 1)
    ease = np.maximum(np.clip(1 - arms * 2.5, 0, 1), pressed)[:, None]
    weights = weights * (1 - ease) + trunk_weights(place) * ease
    # Foam presses the jacket flat, so nothing shows through it.
    x, z = place[:, 0], place[:, 2] - np.polyval(trunk.line, place[:, 1])
    away, angle = np.hypot(x, z), np.arctan2(x, -z)
    limit = trunk.radius(angle, place[:, 1]) - 0.004 - 0.008 * np.clip((place[:, 1] - 0.46) / 0.03, 0, 1)
    squeeze = 1 - pressed * (1 - np.minimum(limit / away, 1))
    place = np.stack([x * squeeze, place[:, 1], np.polyval(trunk.line, place[:, 1]) + z * squeeze], 1)
    # Panels: a dark yoke and dark forearms, cut in the standing pose so the seams run level.
    flat = spread(raw["standing"], quads, len(place))
    rest = sk.standing()
    seam = 1.325 - flat[:, 1] + 0.05 * np.abs(flat[:, 0])
    for side in "LR":
        elbow, hand = rest[sk.arm(side, sk.ELBOW)], rest[sk.arm(side, sk.HAND)]
        fore = 0.055 - (flat - elbow) @ unit(hand - elbow)
        seam = np.where((flat[:, 0] * hand[0] > 0.24 * abs(hand[0])) & (arms > 0.5), np.minimum(seam, fore), seam)
    # Sleeves use their own length, the trunk its height, so the weave runs along the cloth.
    n = np.abs(normals_of(place, np.vstack([quads[:, [0, 1, 2]], quads[:, [0, 2, 3]]])))
    uv = np.where((n[:, [0]] > n[:, [2]]) & (n[:, [0]] > n[:, [1]]), place[:, [2, 1]],
                  np.where(n[:, [1]] > n[:, [2]], place[:, [0, 2]], place[:, [0, 1]]))
    # Whatever hangs under the spray deck is never seen.
    quads = quads[place[quads][..., 1].max(1) > 0.236]
    used, index = np.unique(quads, return_inverse=True)
    quads, place, uv, seam, weights = index.reshape(-1, 4), place[used], uv[used], seam[used], weights[used]
    f = np.vstack([quads[:, [0, 1, 2]], quads[:, [0, 2, 3]]])
    return Piece("Jacket", place, f, uv, seam, weights)


def loops(piece):
    """Open edges of a piece as ordered rings."""
    e = np.concatenate([piece.triangles[:, [0, 1]], piece.triangles[:, [1, 2]], piece.triangles[:, [2, 0]]])
    key = np.sort(e, 1)
    unique, first, count = np.unique(key, axis=0, return_index=True, return_counts=True)
    after = dict(e[first[count == 1]].tolist())
    rings = []
    while after:
        start = next(iter(after))
        ring = [start]
        while ring[-1] in after:
            ring.append(after.pop(ring[-1]))
        if len(ring) > 30:
            rings.append(np.array(ring[:-1]))
    return rings


def cuffs(jacket, seated, joints):
    """Neoprene at the wrists and neck, closing the gap from cloth to skin."""
    pieces = []
    skin = seated["place"]
    for ring in loops(jacket):
        p = jacket.place[ring]
        middle = p.mean(0)
        if middle[1] < 0.25:
            continue
        neck = abs(middle[0]) < 0.05
        if neck:
            root, tip = middle + [0, -0.020, 0.006], middle + [0, 0.040, -0.016]
        else:
            side = "L" if middle[0] < 0 else "R"
            elbow, hand = joints[sk.arm(side, sk.ELBOW)], joints[sk.arm(side, sk.HAND)]
            ahead = unit(hand - elbow)
            root, tip = hand - ahead * 0.030, hand + ahead * 0.016
        ahead = unit(tip - root)
        right = unit(np.cross(ahead, [0, 0, 1] if neck else [0, 1, 0]))
        up = np.cross(right, ahead)
        turns = np.linspace(0, 2 * np.pi, 65)[:-1]
        near = skin[np.linalg.norm(skin - middle, axis=1) < 0.16]
        q = near - root
        h, a, r = q @ ahead, np.arctan2(q @ up, q @ right), np.hypot(q @ up, q @ right)
        cloth = p - root
        ca, cr = np.arctan2(cloth @ up, cloth @ right), np.hypot(cloth @ up, cloth @ right)
        ch = (cloth @ ahead).mean()
        length = np.linalg.norm(tip - root)
        rows, share = [], np.linspace(0, 1, 15)
        for k, s in enumerate(share):
            band = (abs(h - s * length) < 0.006) & (r < (0.085 if neck else 0.045))
            skin_r = np.array([r[band][np.argsort(np.abs((a[band] - t + np.pi) % (2 * np.pi) - np.pi))[:5]].mean()
                               for t in turns])
            skin_r = soften(skin_r[:, None], 10, True)[:, 0] + (0.0050 if neck else 0.0030)
            cloth_r = np.array([cr[np.argsort(np.abs((ca - t + np.pi) % (2 * np.pi) - np.pi))[:3]].mean() for t in turns])
            blend = np.clip((s * length - ch + 0.004) / 0.016, 0, 1)
            blend = blend * blend * (3 - 2 * blend)
            out = (cloth_r + (0.0022 if neck else -0.0025)) * (1 - blend) + skin_r * blend
            out += 0.0010 * np.exp(-((s - 0.93) / 0.05) ** 2) - (0.003 if s == 1 else 0)
            rows.append(root + ahead * s * length + np.outer(np.cos(turns) * out, right) + np.outer(np.sin(turns) * out, up))
        place = np.array(rows)

        uv = np.stack(np.broadcast_arrays(turns * 0.04, share[:, None] * length), -1)
        seam = np.broadcast_to(np.abs(share - 0.86)[:, None] * length, place.shape[:2])
        piece = Piece("Cuff", place.reshape(-1, 3), grid(15, 64, True)[:, ::-1], uv.reshape(-1, 2), seam.ravel().copy())
        source, owner = (jacket.place, jacket.weights) if neck else (skin, seated["weights"])
        piece.weights = nearest_weights(piece.place, source, owner, 12)
        if neck:
            body = nearest_weights(piece.place, skin, seated["weights"], 12)
            t = np.repeat(share, 64)[:, None]
            piece.weights = piece.weights * (1 - t) + body * t
        pieces.append(piece)
    return pieces


def rigid(piece, bone):
    piece.weights = np.zeros((len(piece.place), len(sk.NAMES)))
    piece.weights[:, bone] = 1
    return piece


def dress(folder):
    seated, raw, boat = np.load(folder / "seated.npz"), np.load(folder / "jacket.npz"), np.load(folder / "kayak.npz")
    joints = seated["joints"]
    rng = np.random.default_rng(4)
    share = seated["coarse_weights"]
    trunk_only = share[:, [i for i in range(8, 19) if i != 13]].sum(1) < 0.25
    coarse = seated["coarse"]
    gear, trunk = vest.build(coarse[trunk_only & (coarse[:, 1] < 0.66)], raw["place"])
    face, hands = skin_piece(seated)
    jacket = jacket_piece(raw, trunk, coarse, joints)
    bands = [p for p in gear if p.tags.get("shoulder") and p.look == "VestSide"]
    for piece in bands + [p for p in gear if not any(p is b for b in bands)]:
        piece.weights = trunk_weights(piece.place)
        if any(piece is b for b in bands):
            near = nearest_weights(piece.place, jacket.place, jacket.weights, 160)
            near[:, 7] += near[:, 8:13].sum(1)
            near[:, 13] += near[:, 14:19].sum(1)
            near[:, 8:13] = near[:, 14:19] = 0
            t = np.clip((piece.place[:, 1] - 0.55) / 0.06, 0, 1)[:, None]
            piece.weights = piece.weights * (1 - t) + near * t
        elif piece.tags.get("shoulder"):
            # Webbing and its buckle ride on the padding they are sewn to.
            piece.weights = nearest_weights(piece.place, np.vstack([b.place for b in bands]),
                                            np.vstack([b.weights for b in bands]), 40)
    deck = spraydeck.build(boat["Coaming"], trunk)
    for piece in deck:
        s = piece.tags["share"][:, None]
        piece.weights = trunk_weights(piece.place) * s
        piece.weights[:, sk.HULL] += 1 - s[:, 0]
    skull = hd.Skull(face.place)
    normals = face.tags["normals"]
    lash = hd.lashes(face.place, seated["eyes"], rng)
    for i, piece in enumerate(lash):
        fc.rig_lash(piece, seated["eyes"][i // 2], i // 2, upper=i % 2 == 0)
    balls = hd.eyeballs(seated["eyes"])
    brows = hd.brows(face.place, normals, face.triangles, rng)
    for piece in [brows, *lash]:
        piece.look = "Brows"
    fc.rig_skin(face, seated["eyes"])
    fc.rig_deck(deck[0])
    tops = [*hd.cap(skull), hd.hair(face.place, normals, face.triangles, rng), brows]
    pieces = [face, hands, jacket, *cuffs(jacket, seated, joints), *gear, *deck, *lash, *fc.teeth(),
              fc.collar_floor(seated, joints), *[rigid(p, sk.HEAD) for p in tops],
              *[rigid(p, sk.HEAD) for p in balls]]
    for piece in pieces:
        if piece.weights.shape[1] == len(sk.NAMES):
            piece.weights = fc.widen(piece.weights)
    for k, ball in enumerate(balls):
        fc.hand_over(ball.weights, fc.EYE + k, np.ones(len(ball.place)))
    return pieces, np.vstack([joints, fc.joints(seated["eyes"])]), seated["eyes"].mean(0)


def pack(piece, open_, thin):
    normal = piece.tags.get("normals")
    if normal is None:
        normal = normals_of(piece.place, piece.triangles)
    n = normal / np.maximum(np.abs(normal).sum(1, keepdims=True), 1e-9)
    flat = np.where(n[:, 2:3] >= 0, n[:, :2], (1 - np.abs(n[:, 1::-1])) * np.where(n[:, :2] >= 0, 1, -1))
    order = np.argsort(-piece.weights, 1)[:, :4]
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


def main(folder):
    pieces, joints, eyes = dress(folder)
    by_look = {}
    for piece in pieces:
        by_look.setdefault(piece.look, []).append(piece)
    for look, group in by_look.items():
        if all("normals" in p.tags for p in group):
            continue
        for p in group:
            p.tags.setdefault("normals", normals_of(p.place, p.triangles))
    looks = [(look, join(group), np.vstack([p.tags["normals"] for p in group])) for look, group in by_look.items()]
    place = np.vstack([p.place for _, p, _ in looks])
    base = np.cumsum([0] + [len(p.place) for _, p, _ in looks])
    solid = [i for i, (look, _, _) in enumerate(looks) if look not in ("Hair", "Brows")]
    np.savez(folder / "dressed.npz", place=place, normals=np.vstack([n for _, _, n in looks]),
             triangles=np.vstack([looks[i][1].triangles + base[i] for i in solid]),
             flesh=np.concatenate([np.full(len(p.place), look in ("Face", "Hands")) for look, p, _ in looks]))

    def shade(name, otherwise):
        """Written by shade.py for exactly this mesh."""
        file = folder / name
        found = np.load(file) if file.exists() else np.empty(0)
        return found if len(found) == len(place) else np.full(len(place), otherwise)

    open_, thin = shade("open.npy", 1.0), shade("thin.npy", 0.0)
    vertices, indices, parts, start = [], [], [], 0
    for i, (look, piece, normal) in enumerate(looks):
        piece.tags["normals"] = normal
        light = open_[base[i] : base[i + 1]]
        if look == "Jacket":
            light = np.maximum(light, 0.38)
        elif look in ("Face", "Hands"):
            # One point under the collar or behind a lid must not darken a whole triangle.
            light = settled(light, piece, 10)
        elif look == "Eye":
            # The ball turns behind the lids, so shade cannot be baked into it.
            light = np.ones_like(light)
        elif look == "Teeth":
            light = np.maximum(light, 0.15)
        vertices.append(pack(piece, light, thin[base[i] : base[i + 1]]))
        indices.append((piece.triangles + base[i]).astype("<u4"))
        parts.append(dict(look=look, start=start, count=piece.triangles.size))
        start += piece.triangles.size
    header = json.dumps(dict(vertices=len(place), indices=start, parts=parts, bones=sk.NAMES + fc.NAMES,
                             joints=np.round(joints, 5).tolist(), eyes=np.round(eyes, 5).tolist())).encode()
    header += b" " * (-(8 + len(header)) % 16)
    OUT.mkdir(parents=True, exist_ok=True)
    with open(OUT / "Paddler.person", "wb") as sink:
        sink.write(b"APER" + struct.pack("<I", len(header)) + header)
        for block in vertices + indices:
            sink.write(block.tobytes())
    print("PERSON", start // 3, "triangles", len(place), "vertices", {p["look"]: p["count"] // 3 for p in parts})


if __name__ == "__main__":
    main(Path(sys.argv[1]))
