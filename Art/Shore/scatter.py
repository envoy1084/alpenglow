"""Lay the boulders, ledges and dead wood of the south shore, from Bönigen to the Giessbach.

python Art/Shore/scatter.py    Run after stock.py and Art/Lake/falls.py. Writes to Assets/Shore:
Scatter.bin  "ASCT", count, then 32 bytes each: place, size, turn as a quaternion of shorts, kind, a random number, spare.
rocks.json   [x, y, z, radius] of every rock a boat can touch.
kinds.json   what may stand on the shore, in the order `kind` counts.
"""

import json
import shutil
import struct
from pathlib import Path

import numpy as np
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "Assets/Shore"
FALLS = (3650.0, -2050.0)
WEST, EAST = -6300.0, 4160.0


class Heights:
    def __init__(self, name, centre=(0.0, 0.0)):
        raw = (ROOT / f"Assets/Lake/{name}.height").read_bytes()
        size, self.spacing, low, span = struct.unpack("<Ifff", raw[4:20])
        self.grid = np.frombuffer(raw[20:], "<u2").reshape(size, size).astype(np.float32) / 65535 * span + low
        self.centre, self.size = centre, size

    def covers(self, x, z, share=0.47):
        reach = self.size * self.spacing * share
        return np.maximum(abs(x - self.centre[0]), abs(z - self.centre[1])) < reach

    def at(self, x, z):
        u = (x - self.centre[0]) / self.spacing + self.size / 2 - 0.5
        v = (z - self.centre[1]) / self.spacing + self.size / 2 - 0.5
        return ndimage.map_coordinates(self.grid, [v, u], order=1, mode="nearest")


class Bank:
    """Ground of the whole lake, finest survey first."""

    def __init__(self):
        self.basin, self.shore, self.falls = Heights("Basin"), Heights("Shore"), Heights("Falls", FALLS)

    def at(self, x, z):
        return np.where(self.falls.covers(x, z), self.falls.at(x, z),
                        np.where(self.shore.covers(x, z), self.shore.at(x, z), self.basin.at(x, z)))

    def slope(self, x, z, e=1.0):
        return np.stack([self.at(x + e, z) - self.at(x - e, z), self.at(x, z + e) - self.at(x, z - e)], -1) / (2 * e)


def noise(x, z, size, seed):
    """Smooth clumps about `size` metres wide, 0 to 1."""
    rng = np.random.default_rng(seed)
    grid = ndimage.gaussian_filter(rng.uniform(0, 1, (512, 512)), 1.0, mode="wrap")
    grid = (grid - grid.mean()) / grid.std() * 0.22 + 0.5
    return ndimage.map_coordinates(grid, [(z / size * 2) % 512, (x / size * 2) % 512], order=1, mode="wrap")


def turn(way, angle):
    way = way / np.linalg.norm(way, axis=-1, keepdims=True)
    return np.concatenate([way * np.sin(angle / 2)[..., None], np.cos(angle / 2)[..., None]], -1)


def after(a, b):
    """Quaternion that turns by b, then by a."""
    av, aw, bv, bw = a[..., :3], a[..., 3:], b[..., :3], b[..., 3:]
    return np.concatenate([aw * bv + bw * av + np.cross(av, bv), aw * bw - (av * bv).sum(-1, keepdims=True)], -1)


def leaning(up):
    """Turns straight up into `up` by the shortest way."""
    axis = np.cross(np.array([0.0, 1.0, 0.0]), up) + [1e-9, 0, 0]
    return turn(axis, np.arccos(np.clip(up[..., 1], -1, 1)))


class Scatter:
    def __init__(self):
        self.kinds = json.loads((Path(__file__).parent / "kinds.json").read_text())
        self.names = [k["name"] for k in self.kinds]
        self.rng = np.random.default_rng(1874)
        self.bank = Bank()
        self.records, self.rocks = [], []
        self.extent = {n: self.measure(n) for n, k in zip(self.names, self.kinds) if "grown" not in k}
        self.built = [p["position"] for f in sorted((ROOT / "Assets/Structures").glob("*.json"))
                      for p in json.loads(f.read_text())]
        self.built += [(p["at"][0], 0, p["at"][-1]) for p in json.loads((ROOT / "Assets/Moorings/afloat.json").read_text())]

    def measure(self, name):
        raw = (OUT / f"{name}.model").read_bytes()
        length = struct.unpack("<I", raw[4:8])[0]
        count = json.loads(raw[8 : 8 + length])["vertices"]
        table = np.frombuffer(raw[8 + length : 8 + length + count * 24], [("p", "<f4", 3), ("r", "V12")])
        return np.ptp(table["p"], axis=0)

    def candidates(self, density, low, high):
        """Random places near the south waterline whose ground lies between two heights."""
        coarse = 24.0
        x = np.arange(WEST, EAST, coarse) + coarse / 2
        z = np.arange(-2700, 3300, coarse) + coarse / 2
        x, z = (v.ravel() for v in np.meshgrid(x, z))
        g = self.bank.basin.at(x, z)
        step = [self.bank.basin.at(x + dx, z + dz) for dx in (-24, 0, 24) for dz in (-24, 0, 24)]
        # The lake lies to the north of a south shore.
        near = (np.min(step, 0) < high) & (np.max(step, 0) > low) & (np.min(step, 0) < 1)
        near &= self.bank.basin.at(x, z + 60) - self.bank.basin.at(x, z - 60) > 4
        near |= self.bank.shore.covers(x, z) & (g < high + 8) & (g > low - 8)
        x, z = x[near], z[near]
        count = self.rng.poisson(density * coarse**2, len(x))
        x = np.repeat(x, count) + self.rng.uniform(-coarse / 2, coarse / 2, count.sum())
        z = np.repeat(z, count) + self.rng.uniform(-coarse / 2, coarse / 2, count.sum())
        h = self.bank.at(x, z)
        keep = (h > low) & (h < high)
        for spot in self.built:
            keep &= np.hypot(x - spot[0], z - spot[2]) > 14
        return x[keep], z[keep], h[keep]

    def place(self, kinds, x, z, size, bury, tilt=0.25, follow=0.5, heading=None, lift=0.0):
        """`follow` is how far each leans with the slope, `bury` the share of its height below ground."""
        n = len(x)
        if not n:
            return
        kind = self.rng.choice([self.names.index(k) for k in kinds], n)
        slope = self.bank.slope(x, z)
        up = np.stack([-slope[:, 0] * follow, np.ones(n), -slope[:, 1] * follow], -1)
        up[:, [0, 2]] += self.rng.normal(0, tilt, (n, 2))
        up /= np.linalg.norm(up, axis=1, keepdims=True)
        yaw = self.rng.uniform(0, 2 * np.pi, n) if heading is None else heading
        spin = turn(np.tile([0.0, 1.0, 0.0], (n, 1)), yaw)
        q = after(leaning(up), spin)
        tall = np.array([self.extent[self.names[k]][1] for k in kind]) * size
        y = self.bank.at(x, z) - tall * bury + lift
        # The scans have no underside. On a slope each sinks until its lower edge is in the ground too.
        reach = np.array([max(self.extent[self.names[k]][::2]) for k in kind]) * size * 0.45
        for angle in np.arange(8) * np.pi / 4:
            dx, dz = reach * np.cos(angle), reach * np.sin(angle)
            rim = self.bank.at(x + dx, z + dz) + (up[:, 0] * dx + up[:, 2] * dz) / up[:, 1]
            y = np.minimum(y, np.maximum(rim - 0.04, self.bank.at(x, z) - tall * 0.85))
        self.records.append((np.stack([x, y, z], 1), size, q, kind))
        for i in range(n):
            wide = self.extent[self.names[kind[i]]] * size[i]
            top = y[i] + wide[1]
            radius = float((wide[0] + wide[2]) / 4)
            if self.kinds[kind[i]]["sort"] == "rock" and radius > 0.25 and top > -0.6 and y[i] < 1:
                self.rocks.append([round(float(v), 2) for v in (x[i], top - min(radius, wide[1]), z[i], radius)])

    def lay(self):
        rng = self.rng
        boulders = ["Block", "Wedge", "Round", "Rough", "MossA", "MossB", "MossC", "Flat"]
        # Boulders gather in heaps along the waterline. Bigger ones are rarer.
        x, z, h = self.candidates(0.75, -3.0, 1.5)
        steep = np.linalg.norm(self.bank.slope(x, z), axis=1)
        heap = noise(x, z, 17, 1) + 0.35 * noise(x, z, 5, 2)
        keep = rng.uniform(0, 1, len(x)) < np.clip((heap - 0.50) * 2.2, 0.05, 1) * np.clip(steep * 2.2, 0.12, 1)
        x, z = x[keep], z[keep]
        self.place(boulders, x, z, np.clip(rng.lognormal(-0.55, 0.62, len(x)), 0.2, 2.6), rng.uniform(0.18, 0.45, len(x)))
        # Ledges and broken slabs that lean with the bank.
        x, z, h = self.candidates(0.085, -1.1, 1.3)
        keep = rng.uniform(0, 1, len(x)) < np.clip((noise(x, z, 38, 3) - 0.36) * 3, 0, 1)
        x, z = x[keep], z[keep]
        self.place(["Slab", "Outcrop", "Rubble", "Rubble"], x, z, rng.uniform(0.55, 1.35, len(x)),
                   rng.uniform(0.30, 0.5, len(x)), 0.06, 0.95)
        # Fallen rock on the slopes above.
        x, z, h = self.candidates(0.045, 1.3, 30)
        steep = np.linalg.norm(self.bank.slope(x, z), axis=1)
        keep = (steep > 0.3) & (steep < 1.3) & (noise(x, z, 30, 4) > 0.45)
        x, z = x[keep], z[keep]
        self.place(boulders + ["Slab"], x, z, np.clip(rng.lognormal(-0.35, 0.55, len(x)), 0.3, 2.6),
                   rng.uniform(0.25, 0.5, len(x)), 0.3, 0.6)
        self.faces()
        self.wood()

    def faces(self):
        """Scanned walls set into the steepest ground, looking out over the lake."""
        x, z, h = self.candidates(0.05, 0.2, 40)
        slope = self.bank.slope(x, z, 2.0)
        steep = np.linalg.norm(slope, axis=1)
        keep = (steep > 1.25) & (self.rng.uniform(0, 1, len(x)) < 0.35)
        x, z, slope = x[keep], z[keep], slope[keep]
        out = np.arctan2(-slope[:, 0], -slope[:, 1])
        size = self.rng.uniform(0.7, 1.25, len(x))
        away = -slope / np.linalg.norm(slope, axis=1, keepdims=True)
        # The scans are hollow shells a few metres deep. Their backs go into the hill.
        back = 1.9 * size
        self.place(["FaceA", "FaceB"], x - away[:, 0] * back, z - away[:, 1] * back, size, np.zeros(len(x)), 0.05, 0.0,
                   out + self.rng.normal(0, 0.18, len(x)))
        place, size, q, kind = self.records[-1]
        # The lower edge has to be under the ground in front of it.
        foot = [self.bank.at(x + away[:, 0] * r * size, z + away[:, 1] * r * size) for r in (0, 1.5, 3, 4.5)]
        place[:, 1] = np.min(foot, 0) - 0.8

    def wood(self):
        rng = self.rng
        x, z, h = self.candidates(0.012, -0.12, 0.55)
        slope = self.bank.slope(x, z)
        along = np.arctan2(slope[:, 0], slope[:, 1]) + rng.normal(0, 0.3, len(x))
        pick = rng.uniform(0, 1, len(x))
        flat = np.linalg.norm(slope, axis=1) < 0.7
        for kind, low, high, size in [("Driftlog", 0, .12, .75), ("Trunk", .12, .3, 1), ("Branch", .3, 1, 1.1)]:
            some = (pick >= low) & (pick < high) & flat
            self.place([kind], x[some], z[some], size * rng.uniform(0.7, 1.2, some.sum()),
                       np.full(some.sum(), 0.22), 0.05, 0.5, along[some])
        # Dead trunks still held by the bank, leaning out over the water.
        x, z, h = self.candidates(0.010, 0.5, 2.4)
        slope = self.bank.slope(x, z)
        steep = np.linalg.norm(slope, axis=1)
        keep = (steep > 0.45) & (steep < 2) & (rng.uniform(0, 1, len(x)) < 0.45)
        x, z, slope = x[keep], z[keep], slope[keep]
        out = np.arctan2(-slope[:, 0], -slope[:, 1]) - np.pi / 2 + rng.normal(0, 0.35, len(x))
        self.place(["Snag", "Trunk"], x, z, rng.uniform(0.8, 1.35, len(x)), np.full(len(x), 0.2), 0.06, 0.35, out)
        # Roots grip the edge where the waves have cut under it.
        x, z, h = self.candidates(0.09, 0.15, 1.5)
        slope = self.bank.slope(x, z)
        steep = np.linalg.norm(slope, axis=1)
        keep = (steep > 0.5) & (noise(x, z, 14, 9) > 0.55)
        x, z, slope = x[keep], z[keep], slope[keep]
        down = np.arctan2(-slope[:, 0], -slope[:, 1]) + rng.normal(0, 0.5, len(x))
        self.place(["Root"], x, z, rng.uniform(0.7, 1.7, len(x)), np.full(len(x), 0.35), 0.06, 0.95, down)

    def write(self):
        place, size, q, kind = (np.concatenate([r[i] for r in self.records]) for i in range(4))
        table = np.zeros(len(place), [("p", "<f4", 3), ("s", "<f4"), ("q", "<i2", 4), ("k", "<u2"), ("r", "<u2"),
                                      ("n", "<f4")])
        table["p"], table["s"], table["k"] = place, size, kind
        table["q"] = np.round(q / np.linalg.norm(q, axis=1, keepdims=True) * 32767)
        table["r"] = self.rng.integers(0, 65536, len(place))
        (OUT / "Scatter.bin").write_bytes(b"ASCT" + struct.pack("<I", len(table)) + table.tobytes())
        (OUT / "rocks.json").write_text(json.dumps(self.rocks, separators=(",", ":")))
        shutil.copy(Path(__file__).parent / "kinds.json", OUT / "kinds.json")
        counts = np.bincount(kind, minlength=len(self.names))
        print({n: int(c) for n, c in zip(self.names, counts) if c}, len(self.rocks), "rocks a boat can touch")


if __name__ == "__main__":
    scatter = Scatter()
    scatter.lay()
    scatter.write()
