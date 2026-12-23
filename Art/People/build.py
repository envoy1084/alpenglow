"""Build the crowd: a dozen original people in summer clothes, each at three levels of detail.

python Art/People/build.py FOLDER    reads man.npz and woman.npz from extract.py, writes Assets/Models/People.crowd

Layout: "ACRO", length of the JSON, JSON, padding to 16, then vertices (32 bytes) and indices of every figure in turn.
Needs fast-simplification and embreex besides numpy and scipy.
"""

import json
import struct
import sys
from pathlib import Path

import fast_simplification
import numpy as np
from anatomy import COUNT, Person, normals_of, unit
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene
from scipy.spatial import cKDTree
from wardrobe import BOTTOM, EYE, HAT, SHOE, TRIM, Dresser, grid, rigid, sheet

OUT = Path(__file__).resolve().parents[2] / "Assets/Models/People.crowd"
VERTEX = np.dtype([("place", "<f4", 3), ("normal", "<i2", 2), ("uv", "<f2", 2), ("bones", "u1", 4), ("weights", "u1", 4),
                   ("kind", "u1"), ("tone", "u1"), ("open", "u1"), ("spare", "u1")])
SHARES = (0.45, 0.10, 0.012)

CAST = {
    "tourist": ("man", dict(), lambda d: [*d.shoes(), d.top(), d.legs(end=0.52, straight=0.092), *d.hair("short")]),
    "stout": ("man", dict(height=0.98, girth=1.13, belly=1.0, head=1.02, face=1.05),
              lambda d: [*d.shoes(), d.top(hem=-0.12, ease=0.018), d.legs(end=0.10, straight=0.078), *d.hair("bald"), *d.hat("cap")]),
    "swimmer": ("man", dict(height=1.02, girth=0.97), lambda d: [d.legs(end=0.68, straight=0.095, waist=0.01), *d.hair("medium")]),
    "captain": ("man", dict(height=1.0, girth=1.06, belly=0.4), lambda d: [
        *d.shoes(), d.top(sleeve=0.40, neck=0.066), d.legs(end=0.10, straight=0.076), *d.hair("short"), *d.hat("officer")]),
    "angler": ("man", dict(height=0.97, girth=1.04, belly=0.5, curl=0.9), lambda d: [
        *d.shoes(), d.top(sleeve=0.93, neck=0.068), d.legs(end=0.10, straight=0.082), *d.hair("short"), *d.hat("sun")]),
    "paddler": ("man", dict(height=1.01, curl=1.0), lambda d: [
        *d.shoes(), d.top(sleeve=0.45), d.legs(end=0.55, straight=0.088), *d.hair("medium"), d.vest()]),
    "walker": ("woman", dict(), lambda d: [*d.shoes(), d.top(sleeve=0.30, low=0.02), d.legs(end=0.62, straight=0.085), *d.hair("tail")]),
    "dress": ("woman", dict(height=1.02, girth=0.97), lambda d: [
        *d.shoes(), d.top(sleeve=0.0, hem=0.02, low=0.025), d.skirt(), *d.hair("long"), *d.hat("sun")]),
    "bather": ("woman", dict(height=1.01), lambda d: [d.swimwear(True), *d.hair("bun")]),
    "elder": ("woman", dict(height=0.97, girth=1.10, belly=0.6), lambda d: [
        *d.shoes(), d.top(sleeve=0.60, hem=-0.13, ease=0.018), d.legs(end=0.12, straight=0.078), *d.hair("bob")]),
    "rower": ("woman", dict(height=1.03, curl=1.0), lambda d: [
        *d.shoes(), d.top(sleeve=0.32), d.legs(end=0.60, straight=0.08), *d.hair("tail"), d.vest(), *d.hat("cap")]),
    "boy": ("man", dict(height=0.80, girth=0.92, legs=0.90, head=1.24, face=1.04, chest=0.86), lambda d: [
        *d.shoes(), d.top(ease=0.018), d.legs(end=0.52, straight=0.085), *d.hair("medium")]),
    "girl": ("woman", dict(height=0.78, girth=0.92, legs=0.90, head=1.18, face=1.04, chest=0.90), lambda d: [
        *d.shoes(), d.top(sleeve=0.22, hem=0.02), d.skirt(end=0.60, flare=0.18), *d.hair("tail")]),
}


def vest(self):
    """A buoyancy vest over the shirt."""
    p = self.p
    y, x = p.place[:, 1], np.abs(p.place[:, 0])
    shoulder = p.joints[6, 1]
    mask = ~self.limb & (y > self.height(0.06)) & (y < p.joints[3, 1] + 0.02)
    mask &= (x < 0.160 * self.unit) | (y < shoulder - 0.12 * self.unit)
    mask &= (np.hypot(x, p.place[:, 2] - p.joints[3, 2]) > 0.074 * self.unit) | (y < shoulder - 0.01)
    kept = self.hidden.copy()
    out = self.garment(TRIM, mask, 0.044, 0.0012, 21, calm=6)
    self.hidden = kept
    return out


Dresser.vest = vest


def dress(folder, sex, body, wear):
    person = Person(folder, sex).shape(**body)
    d = Dresser(person)
    pieces = wear(d)
    pieces += d.eyes()
    pieces += d.skin()
    return person, [p for p in pieces if len(p.triangles)]


def openness(place, normal, triangles):
    """Share of the sky each point sees."""
    scene = EmbreeScene()
    TriangleMesh(scene, place[triangles].astype(np.float32))
    count = 48
    k = np.arange(count) + 0.5
    turn = np.pi * (1 + 5**0.5) * k
    fan = np.stack([np.cos(turn) * np.sqrt(k / count), np.sin(turn) * np.sqrt(k / count), np.sqrt(1 - k / count)], 1)
    a = unit(np.cross(normal, np.where(np.abs(normal[:, 1:2]) < 0.9, [[0, 1.0, 0]], [[1.0, 0, 0]])))
    b = np.cross(normal, a)
    total = np.zeros(len(place))
    for f in fan:
        ray = a * f[0] + b * f[1] + normal * f[2]
        away = np.full(len(place), 0.6, np.float32)
        hit = scene.run((place + normal * 0.003).astype(np.float32), ray.astype(np.float32), away, query="DISTANCE")
        total += np.clip(hit / 0.6, 0, 1) ** 0.8
    return total / count


def level(pieces, share):
    """The same pieces with fewer triangles. What each point wears comes from the nearest original point."""
    out = []
    for p in pieces:
        want = max(8, int(len(p.triangles) * (share if p.kind != EYE else share * 0.7)))
        if share >= 1 or len(p.triangles) <= 24:
            out.append((p, np.arange(len(p.place)), p.place, p.triangles))
            continue
        place, triangles = fast_simplification.simplify(p.place.astype(np.float32), p.triangles.astype(np.int32),
                                                        target_reduction=1 - want / len(p.triangles), agg=4)
        if len(triangles):
            out.append((p, cKDTree(p.place).query(place)[1], place, triangles))
    return out


def pack(parts, opens):
    tables, faces, base = [], [], 0
    for (piece, near, place, triangles), (open_, normal) in zip(parts, opens):
        n = normal[near]
        n = n / np.abs(n).sum(1, keepdims=True)
        flat = np.where(n[:, 2:3] >= 0, n[:, :2], (1 - np.abs(n[:, 1::-1])) * np.where(n[:, :2] >= 0, 1, -1))
        w = piece.weights[near]
        order = np.argsort(-w, 1)[:, :4]
        w = np.take_along_axis(w, order, 1)
        whole = np.floor(w / w.sum(1, keepdims=True) * 255 + 0.5).astype(int)
        whole[:, 0] += 255 - whole.sum(1)
        table = np.zeros(len(place), VERTEX)
        table["place"], table["normal"], table["uv"] = place, np.round(flat * 32767), piece.uv[near]
        table["bones"], table["weights"], table["kind"] = order, whole, piece.kind
        table["tone"], table["open"] = np.clip(piece.tone[near], 0, 1) * 255, np.clip(open_[near], 0, 1) * 255
        tables.append(table)
        faces.append(triangles + base)
        base += len(place)
    return np.concatenate(tables), np.vstack(faces)


def tube(path, radius, squash=1.0, sides=10):
    a = np.linspace(0, 2 * np.pi, sides + 1)[:-1]
    path, radius = np.asarray(path, float), np.asarray(radius, float)
    ahead = unit(np.gradient(path, axis=0))
    right = unit(np.cross(ahead, np.where(np.abs(ahead[:, :1]) < 0.9, [[1.0, 0, 0]], [[0, 1.0, 0]])))
    up = np.cross(right, ahead)
    ring = path[:, None] + (right[:, None] * np.cos(a)[None, :, None] * np.reshape(squash, (-1, 1, 1)) + up[:, None] * np.sin(a)[None, :, None]) * radius[:, None, None]
    return ring.reshape(-1, 3), grid(len(path), sides, True)


def props():
    """What people hold or stand on. Each has one bone at its own origin."""
    rod = [sheet(SHOE, *tube([[0, 0, 0.35 - 2.6 * t] for t in np.linspace(0, 1, 14)], np.interp(np.linspace(0, 1, 14), [0, 0.12, 0.14, 1], [0.014, 0.014, 0.006, 0.0015])), rigid(140, 0))]
    # The board: 3.3 m, its deck 0.09 m above the water.
    z = np.linspace(-1.65, 1.65, 41)
    wide = 0.40 * np.sqrt(np.clip(1 - np.abs(z / 1.66) ** 2.6, 0, 1)) + 0.004
    lift = 0.13 * np.clip((-z - 0.8) / 0.85, 0, 1) ** 2
    across = np.array([-1, -0.93, -0.5, 0, 0.5, 0.93, 1, 0.93, 0, -0.93])
    height = np.array([0.03, 0.09, 0.09, 0.09, 0.09, 0.09, 0.03, -0.03, -0.03, -0.03])
    ring = np.stack([across * wide[:, None], height + lift[:, None], np.broadcast_to(z[:, None], (41, 10))], -1)
    faces = grid(41, 10, True)
    pad = np.isin(np.arange(400) % 10, [2, 3]) & (np.arange(400) // 10 > 14) & (np.arange(400) // 10 < 36)
    board = [sheet(HAT, ring.reshape(-1, 3), faces[~pad], rigid(410, 0)), sheet(BOTTOM, ring.reshape(-1, 3), faces[pad], rigid(410, 0))]
    # The long paddle: origin at the grip on top, blade down.
    y = np.linspace(0, -1.55, 6)
    shaft = tube(np.stack([0 * y, y, 0 * y], 1), np.full(6, 0.014))
    y = np.linspace(-1.50, -1.98, 12)
    blade = tube(np.stack([0 * y, y, -0.25 * (-1.5 - y) ** 1.5], 1), 0.012 + 0.0 * y, np.interp(y, [-1.98, -1.9, -1.7, -1.5], [5, 7.5, 7, 1.2])[:, None])
    cross = tube([[-0.055, 0, 0], [0, 0.006, 0], [0.055, 0, 0]], [0.012, 0.015, 0.012])
    oar = [sheet(SHOE, *shaft, rigid(60, 0)), sheet(TRIM, *blade, rigid(120, 0)), sheet(SHOE, *cross, rigid(30, 0))]
    return {"rod": rod, "board": board, "oar": oar}


def main(folder):
    blocks, figures, start, first = [], [], 0, 0
    index_blocks = []
    for name, (sex, body, wear) in CAST.items():
        person, pieces = dress(folder, sex, body, wear)
        base = np.cumsum([0] + [len(p.place) for p in pieces])
        place = np.vstack([p.place for p in pieces])
        triangles = np.vstack([p.triangles + b for p, b in zip(pieces, base)])
        normal = np.vstack([normals_of(p.place, p.triangles) for p in pieces])
        open_ = openness(place, normal, triangles)
        opens = [(open_[a:b], normal[a:b]) for a, b in zip(base, base[1:])]
        levels = []
        for share in SHARES:
            table, faces = pack(level(pieces, share), opens)
            blocks.append(table)
            index_blocks.append((faces + first).astype("<u4"))
            levels.append(dict(start=start, count=faces.size))
            start += faces.size
            first += len(table)
        figures.append(dict(name=name, joints=np.round(person.joints, 4).tolist(),
                            eyes=np.round(person.eyes.mean(0), 4).tolist(), levels=levels))
        print("FIGURE", name, [v["count"] // 3 for v in levels], "of", len(triangles), "height", person.place[:, 1].max().round(2))
        np.savez(folder / f"{name}.npz", place=place, triangles=triangles, kind=np.concatenate([np.full(len(p.place), p.kind) for p in pieces]), open=open_)
    for name, pieces in props().items():
        place = np.vstack([p.place for p in pieces])
        opens = [(np.ones(len(p.place)), normals_of(p.place, p.triangles)) for p in pieces]
        table, faces = pack(level(pieces, 1), opens)
        blocks.append(table)
        index_blocks.append((faces + first).astype("<u4"))
        figures.append(dict(name=name, joints=np.zeros((COUNT, 3)).tolist(), eyes=[0, 0, 0], levels=[dict(start=start, count=faces.size)] * 3))
        start += faces.size
        first += len(table)
    header = json.dumps(dict(vertices=first, indices=start, figures=figures)).encode()
    header += b" " * (-(8 + len(header)) % 16)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with open(OUT, "wb") as sink:
        sink.write(b"ACRO" + struct.pack("<I", len(header)) + header)
        for block in blocks + index_blocks:
            sink.write(block.tobytes())
    print("CROWD", first, "vertices", start // 3, "triangles", OUT.stat().st_size >> 20, "MB")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
