"""Where each piece of gear lies on the deck, when that is not where the source has it.

Nothing may stand where the paddler's elbows and the shaft pass: see Tests/OutfitTests.swift for the rule.
Every place is in the game's axes: X right, Y up, -Z towards the bow, metres.
"""

import json
import struct
from pathlib import Path

import numpy as np
from numpy.lib.stride_tricks import sliding_window_view
from mathutils.bvhtree import BVHTree

from mesh import octahedral
from tautness import HIGH, height

KAYAK = Path(__file__).resolve().parents[2] / "Assets/Models/Kayak.model"


def solid(meshes):
    """One thing to lay others on, from tables of vertices and their triangles."""
    points, faces, base = [], [], 0
    for table, triangles in meshes:
        points.append(table["p"])
        faces.append(np.asarray(triangles) + base)
        base += len(table)
    return BVHTree.FromPolygons(np.concatenate(points).tolist(), np.concatenate(faces).tolist())


def sheet(place, high):
    """A smooth sheet through heights at places (x, z)."""
    middle, kept = place[:, 1].mean(), np.isfinite(high)

    def terms(x, z):
        z = z - middle
        return np.stack([np.ones_like(x), z, z * z, x**2, x**2 * z, x**4], -1)
    fit = np.linalg.lstsq(terms(*place[kept].T), high[kept], rcond=None)[0]
    print("SHEET off by up to", np.abs(terms(*place[kept].T) @ fit - high[kept]).max().round(4), "m")
    return lambda x, z: terms(x, z) @ fit


def bare_kayak(only=""):
    """The kayak without what the player can take off, or only its parts with one skin."""
    data = KAYAK.read_bytes()
    size = struct.unpack("<I", data[4:8])[0]
    head = json.loads(data[8 : 8 + size])
    table = np.frombuffer(data, [("p", "<f4", 3), ("n", "<i2", 2), ("t", "<f4", 2)], head["vertices"], 8 + size)
    index = np.frombuffer(data, "<u4", head["indices"], 8 + size + 24 * head["vertices"])
    fixed = [index[p["start"] : p["start"] + p["count"]] for p in head["parts"] if not p["name"] and p["skin"].startswith(only)]
    return solid([(table, np.concatenate(fixed).reshape(-1, 3))])


def moved(table, mount):
    """Carries vertices and their normals through a mount, in place."""
    p, step = table["p"].astype(float), 1e-3
    n = table["n"].astype(float) / 32767
    normal = np.c_[n, 1 - np.abs(n).sum(1)]
    fold = normal[:, 2] < 0
    normal[fold, :2] = (1 - np.abs(normal[fold][:, 1::-1])) * np.where(normal[fold, :2] >= 0, 1, -1)
    bend = np.stack([(mount(p + e) - mount(p - e)) / (2 * step) for e in np.eye(3) * step], 2)
    table["p"] = mount(p)
    table["n"] = octahedral(np.linalg.solve(bend.transpose(0, 2, 1), normal[:, :, None])[:, :, 0])


def highest(field, reach):
    """The highest value within a few cells of each."""
    tall = np.pad(field, reach, mode="edge")
    return sliding_window_view(tall, (2 * reach + 1,) * 2).max((2, 3))


def gaussian(field, sigma):
    reach = int(3 * sigma) + 1
    bell = np.exp(-0.5 * (np.arange(-reach, reach + 1) / sigma) ** 2)
    bell /= bell.sum()
    for axis in (0, 1):
        wide = np.pad(field, [(reach, reach) if a == axis else (0, 0) for a in (0, 1)], mode="edge")
        field = np.apply_along_axis(np.convolve, axis, wide, bell, "valid")
    return field


def finer(table, faces, slot, longest):
    """Halves edges until none is longer, so that flat pieces can be bent."""
    while True:
        corner = table["p"][faces]
        length = np.linalg.norm(corner - np.roll(corner, -1, 1), axis=2)
        edge = length.argmax(1)
        long = np.nonzero(length.max(1) > longest)[0]
        if not len(long):
            return table, faces, slot
        a, b, c = (faces[long, (edge[long] + k) % 3] for k in range(3))
        middle = table[a].copy()
        for name in ("p", "t"):
            middle[name] = (table[name][a] + table[name][b]) / 2
        new = len(table) + np.arange(len(long))
        table = np.concatenate([table, middle])
        faces = np.concatenate([faces, np.stack([new, b, c], 1)]).astype(faces.dtype)
        faces[long] = np.stack([a, new, c], 1)
        slot = np.concatenate([slot, slot[long]])


class Mounts(dict):
    def __init__(self):
        self.deck = bare_kayak()
        super().__init__(
            MapCase=self.map_case, DeckBag=self.deck_bag,
            # On the rear deck, left, behind the dry bag.
            BilgePump=lambda points: self.resting(points, -0.085, 1.47),
            SparePaddle=lambda points: self.resting(points, 0.065, 1.27))

    def surface(self, front, back, half):
        """The deck between two stations as a smooth sheet, a function of x and z."""
        place = np.array([(x * half, z) for z in np.linspace(front, back, 40) for x in np.linspace(-1, 1, 33)])
        return sheet(place, np.array([height(self.deck, x, z) for x, z in place]))

    def cover(self, front, back, half):
        """The same sheet, lifted softly where the shell stands higher, so that nothing comes through a thin cover."""
        smooth, step, margin = self.surface(front, back, half), 0.005, 0.06
        x, z = np.arange(-half, half + step, step), np.arange(front - margin, back + margin, step)
        shell = bare_kayak("Kayak_Shell")
        over = np.array([[height(shell, a, b) - smooth(np.array(a), np.array(b)) for a in x] for b in z])
        over = np.nan_to_num(over, nan=-HIGH, posinf=-HIGH, neginf=-HIGH)
        # Whatever covers a hump reaches past its foot before it comes down again.
        lift = gaussian(highest(np.maximum(over, 0), 5), 1.5)
        print("COVER lifted by up to", lift.max().round(4), "m")

        def between(field, a, b):
            i = np.clip((b - front + margin) / step, 0, len(z) - 1.001)
            j = np.clip((a + half) / step, 0, len(x) - 1.001)
            m, n = i.astype(int), j.astype(int)
            u, v = i - m, j - n
            low = field[m, n] * (1 - v) + field[m, n + 1] * v
            return low * (1 - u) + (field[m + 1, n] * (1 - v) + field[m + 1, n + 1] * v) * u

        def laid(a, b, thick, flat=False):
            """Height of a point that lay `thick` above the sheet in the source. A flat one may not sink in."""
            on = smooth(a, b)
            free = on + between(lift, a, b) + thick
            return np.maximum(free, on + between(over, a, b) + 0.003 + 0.15 * thick) if flat else free
        return laid

    def map_case(self, points):
        """Between compass and front hatch, clipped to the four map clips, under the crossed cords."""
        body = points[np.abs(points[:, 0]) < 0.14]
        cells = np.round(body[:, [0, 2]] / 0.012).astype(int)
        order = np.lexsort((body[:, 1], cells[:, 1], cells[:, 0]))
        lowest = order[np.unique(cells[order], axis=0, return_index=True)[1]]
        old, new = sheet(body[lowest][:, [0, 2]], body[lowest][:, 1]), self.cover(-1.07, -0.67, 0.20)

        def mount(p):
            x, y, z = p.T
            beyond = np.maximum(0, np.abs(x) - 0.143)
            across = np.sign(x) * (np.abs(x) + 0.6 * beyond)
            back = z + 0.40 + 1.3 * beyond * np.clip((z + 1.25) / 0.13, -1, 1)
            # The straps leave the edge of the case and run straight down to the clips.
            edge = np.clip(x, -0.14, 0.14)
            thick = y - old(edge, z) + 0.006
            return np.stack([across, np.where(beyond > 0, new(edge, back, thick), new(edge, back, thick, True))
                             - 0.5 * beyond, back], 1)
        return mount

    def deck_bag(self, _):
        """Over the front hatch, slimmer than the source has it: the deck narrows here."""
        old, new = self.surface(-1.06, -0.66, 0.21), self.surface(-1.46, -1.06, 0.15)

        def mount(p):
            x, y, z = p.T
            slim = 0.80 + 0.51 * (z + 0.747)
            back = z - 0.40
            return np.stack([x * slim, new(x * slim, back) + (y - old(x, z)) * 0.85, back], 1)
        return mount

    def resting(self, points, side, station):
        """Something stiff that lies as low as the deck lets it, with its middle over a place."""
        middle = (points.min(0) + points.max(0)) / 2
        cloud = points[:: max(1, len(points) // 4000)] - middle
        best = None
        for pitch in np.radians(np.linspace(-6, 6, 49)):
            turn = np.array([[1, 0, 0], [0, np.cos(pitch), -np.sin(pitch)], [0, np.sin(pitch), np.cos(pitch)]])
            lying = cloud @ turn.T + [side, 0, station]
            lift = max(height(self.deck, x, z) - y for x, y, z in lying) + 0.001
            if best is None or lift < best[1]:
                best = turn, lift
        turn, lift = best
        return lambda p: (p - middle) @ turn.T + [side, lift, station]


def lanyard(line, pump):
    """A loop of cord round the pump and its tail to the deck fitting beside it, so that it cannot be lost."""
    near = pump[np.abs(pump[:, 2] - 1.33) < 0.02]
    middle, radius = (near.min(0) + near.max(0)) / 2, (near.max(0) - near.min(0))[:2] / 2 + 0.004
    turn = np.linspace(0, 2 * np.pi, 25)
    ring = np.stack([middle[0] + radius[0] * np.cos(turn), middle[1] + radius[1] * np.sin(turn), 0 * turn + 1.33], 1)
    line.tube("Rope", ring, 0.003, sides=8, closed=True)
    start = np.array([middle[0] - radius[0], middle[1], 1.33])
    line.tube("Rope", [start, start + [-0.012, -0.014, 0], [-0.158, 0.128, 1.315], [-0.165, 0.124, 1.311]],
              0.003, sides=8)


MOUNTS = Mounts()
