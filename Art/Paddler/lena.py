"""Make the woman who paddles ahead out of the finished paddler.

She is never nearer than eight metres, so she only gets the two coarser levels. Her bones are the paddler's own: the game
draws them smaller by `BUILD` about `MIDDLE`, and so is this mesh. An invented person, nobody's likeness.

python Art/Paddler/lena.py    reads and writes Assets/Models, after assemble.py
"""

import json
import struct

import numpy as np
import skeleton as sk
from assemble import FOLD_REACH, OFFSET, OUT, VERTEX, pack
from skeleton import step
from strands import cards

BUILD, MIDDLE = 0.945, np.array([0, 0.09, 0.13])
HEAD = {"Face", "Scalp", "Hair", "Cap", "Peak", "Frame", "Lens", "Eye"}
SLEEVES = {"Jacket"}
# A short top, a man's watch and a beard stay with him.
LEFT = {"Shirt", "ShirtFloor", "Arms", "ArmHair", "Beard", "Strap", "Case", "Bezel", "Dial", "Lume"}
TONES = {"Hair": 0x4A2E1C, "Webbing": 0x2A2C30, "VestSide": 0x202428, "Peak": 0x8C7C62}


def linear(tone):
    return [round((tone >> shift & 255) / 255, 5) ** 2.2 for shift in (16, 8, 0)]


def face(p):
    """A narrower jaw and chin, a finer nose, a slimmer neck."""
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    jaw = step(0.755, 0.675, y) * step(0.645, 0.665, y)
    neck = step(0.690, 0.655, y) * step(0.565, 0.600, y)
    nose = step(0.018, 0.010, np.abs(x)) * step(0.725, 0.735, y) * step(0.780, 0.765, y) * step(-0.05, -0.07, z)
    out = p.copy()
    out[:, 0] = x * (1 - 0.13 * jaw - 0.13 * neck)
    out[:, 1] = y + 0.004 * jaw * step(0.03, -0.05, z)
    out[:, 2] = z + 0.006 * nose + (0.060 - z) * 0.12 * neck
    return out


def slimmer(p, bones, weights, joints):
    """Sleeves that hold thinner arms, and a narrower waist."""
    out = p.copy()
    for side in "LR":
        for bone, end, share in ((sk.UPPER, sk.ELBOW, 0.24), (sk.FOREARM, sk.HAND, 0.15)):
            start = joints[sk.arm(side, sk.SHOULDER if bone == sk.UPPER else sk.ELBOW)]
            way = joints[sk.arm(side, end)] - start
            along = np.clip((p - start) @ way / (way @ way), 0, 1)
            fade = step(0.0, 0.25, along) if bone == sk.UPPER else step(1.0, 0.75, along)
            held = np.where(bones == sk.arm(side, bone), weights, 0).sum(1) / 255
            out += (start + along[:, None] * way - p) * (share * held * fade)[:, None]
    return out


def waist(p):
    out = p.copy()
    out[:, 0] *= 1 - 0.09 * step(0.20, 0.30, p[:, 1]) * step(0.50, 0.38, p[:, 1])
    return out


def tail(rng, count=560):
    """Hair gathered through the back of the cap. It falls to the collar and swings a little less than the head."""
    root = np.array([0, 0.822, 0.146])
    spread = rng.normal(0, 1, (count, 2))
    t = np.linspace(0, 1, 6)
    middle = root + np.stack([0 * t, 0.012 * np.sin(np.pi * np.minimum(1, t * 2)) - 0.27 * t**1.35, 0.050 * np.sin(1.9 * t)], 1)
    wide = np.interp(t, [0, 0.15, 0.55, 1], [0.0045, 0.014, 0.017, 0.006])
    path = np.repeat(middle[:, None], count, 1)
    path[..., 0] += wide[:, None] * spread[:, 0]
    path[..., 2] += wide[:, None] * spread[:, 1] * 0.8
    path[..., 1] += np.outer(t, rng.normal(0, 0.012, count))
    out = np.stack([spread[:, 0], 0 * spread[:, 0], np.abs(spread[:, 1]) + 0.4], 1)
    piece = cards("Hair", path, out / np.linalg.norm(out, axis=1, keepdims=True), rng.uniform(0.004, 0.007, count), rng)
    share = 0.55 * step(0.0, 1.0, (root[1] - piece.place[:, 1]) / 0.27)
    piece.weights = sk.weights(len(piece.place))
    piece.weights[:, sk.HEAD], piece.weights[:, sk.NECK] = 1 - share, share
    return pack(piece, np.full(len(piece.place), 0.9), 0), piece.triangles


def main():
    raw = (OUT / "Paddler.person").read_bytes()
    size = struct.unpack("<I", raw[4:8])[0]
    head, at = json.loads(raw[8 : 8 + size]), 8 + size

    def block(kind, count):
        nonlocal at
        out = np.frombuffer(raw, kind, count, at)
        at += out.nbytes
        return out

    points, indices = block(VERTEX, head["vertices"]), block("<u4", head["indices"])
    names, folded = len(head["shapes"]["names"]), head["poses"]
    shapes = block(OFFSET, head["shapes"]["vertices"] * names).reshape(-1, names)
    folds = np.frombuffer(raw, OFFSET, offset=at).reshape(folded["vertices"], -1)

    parts = [p for p in head["parts"] if p["level"] > 0 and p["look"] not in LEFT]
    joints, used, looks = np.array(head["joints"]), np.zeros(len(points), bool), np.full(len(points), "", object)
    for part in parts:
        mine = indices[part["start"] : part["start"] + part["count"]]
        used[mine], looks[mine] = True, part["look"]
    kept = np.flatnonzero(used)
    points, looks = points[kept].copy(), looks[kept]
    place = points["place"].astype(float)
    mine = np.isin(looks, list(HEAD))
    place[mine] = face(place[mine])
    mine = np.isin(looks, list(SLEEVES))
    place[mine] = slimmer(place[mine], points["bones"][mine], points["weights"][mine], joints)
    mine = np.isin(looks, ["Jacket", "Vest", "VestSide", "Webbing", "Piping", "Plastic", "Reflector"])
    place[mine] = waist(place[mine])
    points["place"] = place

    number = np.cumsum(used) - 1
    faces, found = [], []
    for part in parts:
        mine = number[indices[part["start"] : part["start"] + part["count"]]]
        found.append({"look": part["look"], "level": part["level"], "start": sum(map(len, faces)), "count": len(mine)})
        faces.append(mine)
    hair, strands = tail(np.random.default_rng(8))
    for level in (1, 2):
        found.append({"look": "Hair", "level": level, "start": sum(map(len, faces)), "count": strands.size})
    faces.append(strands.ravel() + len(points))
    points = np.concatenate([points, hair])
    points["place"] = MIDDLE + (points["place"] - MIDDLE) * BUILD

    first, count = folded["start"], folded["vertices"]
    faced, creased = kept[kept < first], kept[(kept >= first) & (kept < first + count)] - first
    folded.update(start=len(faced), vertices=len(creased), reach=FOLD_REACH * BUILD)
    head["shapes"].update(vertices=len(faced), reach=head["shapes"]["reach"] * BUILD)
    globes = np.array(head["globes"])
    globes = np.c_[MIDDLE + (globes[:, :3] - MIDDLE) * BUILD, globes[:, 3] * BUILD]
    faces = np.concatenate(faces).astype("<u4")
    head.update(
        vertices=len(points), indices=len(faces), parts=found, globes=globes.round(6).tolist(), build=BUILD,
        middle=MIDDLE.tolist(), tones={look: linear(tone) for look, tone in TONES.items()},
        pictures={"Face": "Paddler_LenaFace"},
    )  # fmt: skip
    header = json.dumps(head).encode()
    header += b" " * (-(8 + len(header)) % 16)
    with open(OUT / "Lena.person", "wb") as sink:
        sink.write(b"APER" + struct.pack("<I", len(header)) + header)
        for part in (points, faces, shapes[faced], folds[creased]):
            sink.write(part.tobytes())
    print("Lena", len(points), "vertices,", [sum(p["count"] // 3 for p in found if p["level"] == k) for k in (1, 2)])


if __name__ == "__main__":
    main()
