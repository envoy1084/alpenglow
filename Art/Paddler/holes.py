"""Looks for holes in the dressed paddler: places where the first thing in sight is the inside of skin or cloth.

python Art/Paddler/holes.py [PICTURE]    checks Assets/Models/Paddler.person in poses from every recorded stroke

Rays come from all round the paddler and from the eyes. A few hits on the back are fine: a hem that is turned in, or a
rounded edge. The five worst views are drawn to PICTURE, with the holes in red.
"""

import json
import struct
import sys
from collections import Counter
from pathlib import Path

import numpy as np
import skeleton as sk
from assemble import FOLD_REACH, OFFSET, OUT, VERTEX
from correctives import COUNT, Keys, carried
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene
from hands import unit
from PIL import Image
from shade import JACKET, SHIRT
from skeleton import step
from stroke_poses import recorded, skeleton_in

POSES, SIDE, WIDE = 36, 320, 1.1
HEAD = ("Face", "Scalp", "Cap", "Peak", "Hair", "Brows", "Lashes", "Eye", "Teeth", "Gums", "Beard", "Tear", "Down")
CARDS = ("Hair", "Brows", "Lashes", "Beard", "Down", "ArmHair", "Tear")


class Person:
    def __init__(self, path):
        raw = path.read_bytes()
        size = struct.unpack_from("<I", raw, 4)[0]
        self.head = head = json.loads(raw[8 : 8 + size])
        at = 8 + size
        table = np.frombuffer(raw, VERTEX, head["vertices"], at)
        at += table.nbytes
        self.triangles = np.frombuffer(raw, "<u4", head["indices"], at).reshape(-1, 3).astype(int)
        at += self.triangles.size * 4 + head["shapes"]["vertices"] * len(head["shapes"]["names"]) * OFFSET.itemsize
        poses = head["poses"]
        self.start = poses["start"]
        self.folds = np.frombuffer(raw, OFFSET, poses["vertices"] * COUNT, at).reshape(-1, COUNT)["place"]
        self.place = table["place"].astype(float)
        self.weights = np.zeros((len(table), len(head["bones"])))
        np.add.at(self.weights, (np.arange(len(table))[:, None], table["bones"]), table["weights"] / 255)
        self.joints = np.array(head["joints"])

    def posed(self, keys, arms):
        place = self.place.copy()
        rows = slice(self.start, self.start + len(self.folds))
        left, right = keys.shares(arms[None, 0])[0], keys.shares(arms[None, 1])[0]
        side = step(-0.06, 0.06, place[rows, 0])[:, None]
        near = left * (1 - side) + right * side
        place[rows] += np.einsum("nk,nkd->nd", near, self.folds) * FOLD_REACH / 32767
        turn, move = carried(self.weights, *skeleton_in(arms, self.joints), self.joints)
        return turn.apply(place) + move


def views(eyes):
    """Origins and directions of the rays of each view, seen from outside and then from the seat."""
    u, v = np.meshgrid(np.linspace(-0.5, 0.5, SIDE), np.linspace(0.5, -0.5, SIDE))
    middle = np.array([0, 0.40, -0.05])
    for height in (-0.15, 0.25, 0.8):
        for turn in np.arange(12) / 12 * 2 * np.pi:
            ahead = unit(np.array([np.sin(turn), -height, np.cos(turn)]))
            right = unit(np.cross(ahead, [0, 1, 0]))
            up = np.cross(right, ahead)
            start = middle - ahead * 1.5 + (u[..., None] * right + v[..., None] * up) * WIDE
            yield start.reshape(-1, 3), np.broadcast_to(ahead, (SIDE * SIDE, 3)), False
    for x, y in ((0, -0.1), (-0.5, -0.7), (0.5, -0.7), (0, -1.0)):
        ahead = unit(np.array([x, y, -1.0]))
        right = unit(np.cross(ahead, [0, 1, 0]))
        way = unit(ahead + 1.6 * (u[..., None] * right + v[..., None] * np.cross(right, ahead)))
        yield np.broadcast_to(eyes, (SIDE * SIDE, 3)), way.reshape(-1, 3), True


def main(picture):
    person = Person(OUT / "Paddler.person")
    keys = Keys(person.joints)
    frames = np.concatenate(recorded())
    frames = frames[np.linspace(0, len(frames) - 1, POSES).astype(int)]
    eyes = np.array(person.head["eyes"])
    worst = []
    for name, off in (("shirt", JACKET), ("jacket", (*SHIRT, "Arms"))):
        total = seen = 0
        for f, arms in enumerate(frames):
            place = person.posed(keys, arms).astype(np.float32)
            for seat in (False, True):
                looks = [
                    p for p in person.head["parts"]
                    if p["level"] == 0 and p["look"] not in (*CARDS, *off, *((*HEAD, "Lens", "Frame") if seat else ()))
                    and (seat or not p["look"].endswith("Floor"))
                ]  # fmt: skip
                faces = np.vstack([person.triangles[p["start"] // 3 : (p["start"] + p["count"]) // 3] for p in looks])
                part = np.repeat([p["look"] for p in looks], [p["count"] // 3 for p in looks])
                corners = place[faces]
                normal = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
                scene = EmbreeScene()
                TriangleMesh(scene, corners)
                for k, (start, way, own) in enumerate(views(eyes)):
                    if own != seat:
                        continue
                    hit = scene.run(start.astype(np.float32).copy(), way.astype(np.float32).copy())
                    back = (hit >= 0) & ((normal[hit] * way).sum(1) > 0)
                    total, seen = total + back.sum(), seen + (hit >= 0).sum()
                    found = Counter(part[hit[back]].tolist())
                    worst.append((back.sum(), name, f, k, dict(found), hit >= 0, back))
            worst = sorted(worst, key=lambda w: -w[0])[:5]
        print(f"{name}: {total} of {seen} rays meet the inside ({100 * total / max(seen, 1):.3f} %)")
    for count, name, f, k, looks, _, _ in worst:
        print(f"  {count} in {name}, pose {f}, view {k}: {looks}")
    if picture:
        tiles = [np.where(b[:, None], [230, 30, 20], np.where(h[:, None], 150, 40)) for *_, h, b in worst]
        Image.fromarray(np.hstack([tile.reshape(SIDE, SIDE, 3) for tile in tiles]).astype(np.uint8)).save(picture)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else None)
