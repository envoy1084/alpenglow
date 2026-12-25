"""Lay the boulders, ledges and dead wood of the south shore, from Bönigen to the Giessbach.

python Art/Shore/scatter.py    Run after stock.py, Art/Lake/falls.py and Art/Forest/plant.py. Writes to Assets/Shore:
Scatter.bin  "ASCT", count, then 32 bytes each: place, size, turn as a quaternion of shorts, kind, a random number, local reach.
Lakeside.bin One bit per basin cell within 37 m of the navigable lake, least significant bit first.
rocks.json   Oriented boxes along the waterline of each solid that the hull can touch.
kinds.json   what may stand on the shore, in the order `kind` counts.
"""

import json
import shutil
import struct
import sys
from pathlib import Path

import numpy as np
from scipy import ndimage

sys.path.insert(0, str(Path(__file__).resolve().parent))
from contacts import contacts, vertices  # noqa: E402
from deposits import fallen, fan, outlet, sunken  # noqa: E402
from heaps import deposits  # noqa: E402
from undercut import undercut  # noqa: E402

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
        self.records = []
        self.streams = json.loads((ROOT / "Assets/Lake/Streams.json").read_text())
        self.stream = np.array(next(s for s in self.streams if s["name"] == "Giessbach")["line"])[-160:, [0, 2]]
        self.extent = {n: np.ptp(vertices(n, 0), axis=0) for n, k in zip(self.names, self.kinds) if "grown" not in k}
        # The largest connected water body at kayak draught is the lake, not a pond or a stream.
        labels, _ = ndimage.label(self.bank.basin.grid < -.25)
        lake = labels == (np.argmax(np.bincount(labels.ravel())[1:]) + 1)
        self.distance = ndimage.distance_transform_edt(~lake) * self.bank.basin.spacing
        self.built = [p["position"] for f in sorted((ROOT / "Assets/Structures").glob("*.json"))
                      for p in json.loads(f.read_text())]
        self.built += [(p["at"][0], 0, p["at"][-1]) for p in json.loads((ROOT / "Assets/Moorings/afloat.json").read_text())]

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

    def lakeside(self, x, z):
        grid = self.bank.basin
        coords = np.stack([z, x]) / grid.spacing + grid.size / 2 - .5
        return ndimage.map_coordinates(self.distance, coords, order=1) < 37

    def place(self, kinds, x, z, size, bury, tilt=0.25, follow=0.5, heading=None, broken=False):
        """`follow` is how far each leans with the slope, `bury` the share of its height below ground."""
        n = len(x)
        if not n:
            return
        kind = self.rng.choice([self.names.index(k) for k in kinds], n)
        new = np.zeros(n, dtype=bool)
        if broken:
            # Keep the original distribution and seed for everything further up the slope.
            rng = np.random.default_rng(n)
            new = self.lakeside(x, z) & (rng.random(n) < .82)
            start = 8 if "Outcrop" in kinds else 0
            kind[new] = self.names.index("Karst00") + rng.integers(start, 12, new.sum())
        slope = self.bank.slope(x, z)
        # Only small stones hold on a steep bank.
        size = size * np.clip(1.6 - np.linalg.norm(slope, axis=1), 0.3, 1)
        up = np.stack([-slope[:, 0] * follow, np.ones(n), -slope[:, 1] * follow], -1)
        up[:, [0, 2]] += self.rng.normal(0, tilt, (n, 2))
        up /= np.linalg.norm(up, axis=1, keepdims=True)
        yaw = self.rng.uniform(0, 2 * np.pi, n) if heading is None else heading
        spin = turn(np.tile([0.0, 1.0, 0.0], (n, 1)), yaw)
        q = after(leaning(up), spin)
        tall = np.array([self.extent[self.names[k]][1] for k in kind]) * size
        base = self.bank.at(x, z)
        # A chip on a cliff needs a socket. Only bury its foot on gentler slopes.
        pocket = new & (size < .55) & (np.linalg.norm(slope, axis=1) > .85)
        y = base - tall * np.where(pocket, .62, bury)
        # The scans have no underside. On a slope each sinks until its lower edge is in the ground too.
        reach = np.array([max(self.extent[self.names[k]][::2]) for k in kind]) * size * 0.45
        for angle in np.arange(8) * np.pi / 4:
            dx, dz = reach * np.cos(angle), reach * np.sin(angle)
            rim = self.bank.at(x + dx, z + dz) + (up[:, 0] * dx + up[:, 2] * dz) / up[:, 1]
            y = np.where(new, y, np.minimum(y, np.maximum(rim - 0.04, base - tall * 0.85)))
        self.records.append((np.stack([x, y, z], 1), size, q, kind))

    def lay(self):
        rng = self.rng
        boulders = ["Block", "Wedge", "Round", "Rough", "MossA", "MossB", "MossC", "Flat"]
        # Draw the original candidates first. Keeping their random sequence leaves the cliffs and walls alone.
        x, z, h = self.candidates(0.75, -3.0, 1.5)
        steep = np.linalg.norm(self.bank.slope(x, z), axis=1)
        self.waterline = x, z
        heap = noise(x, z, 17, 1) + 0.35 * noise(x, z, 5, 2)
        keep = rng.uniform(0, 1, len(x)) < np.clip((heap - 0.50) * 2.2, 0.05, 1) * np.clip(steep * 2.2, 0.12, 1)
        x, z = x[keep], z[keep]
        self.place(boulders, x, z, np.clip(rng.lognormal(-0.55, 0.62, len(x)), 0.2, 2.6),
                   rng.uniform(0.18, 0.45, len(x)), broken=True)
        self.loose = len(x)
        # Ledges and broken slabs that lean with the bank.
        x, z, h = self.candidates(0.085, -1.1, 1.3)
        keep = rng.uniform(0, 1, len(x)) < np.clip((noise(x, z, 38, 3) - 0.36) * 3, 0, 1)
        x, z = x[keep], z[keep]
        self.place(["Slab", "Outcrop", "Rubble", "Rubble"], x, z, rng.uniform(0.55, 1.35, len(x)),
                   rng.uniform(0.30, 0.5, len(x)), 0.06, 0.95, broken=True)
        # Fallen rock on the slopes above.
        x, z, h = self.candidates(0.045, 1.3, 30)
        steep = np.linalg.norm(self.bank.slope(x, z), axis=1)
        keep = (steep > 0.3) & (steep < 1.3) & (noise(x, z, 30, 4) > 0.45)
        x, z = x[keep], z[keep]
        self.place(boulders + ["Slab"], x, z, np.clip(rng.lognormal(-0.35, 0.55, len(x)), 0.3, 2.6),
                   rng.uniform(0.25, 0.5, len(x)), 0.3, 0.6, broken=True)
        self.faces()
        self.forest_floor()
        self.walls()
        self.wood()
        sunken(self)
        fallen(self)
        for stream in self.streams:
            fan(self, stream)

    def faces(self):
        """Scanned walls set into steep ground. Each is fitted: its rim goes under the ground and its middle stands out."""
        rng = self.rng
        x, z, h = self.candidates(0.10, -0.6, 34)
        x2, z2, h2 = self.around_falls(0.30, 0.2, 60)
        x, z, h = np.concatenate([x, x2]), np.concatenate([z, z2]), np.concatenate([h, h2])
        slope = self.bank.slope(x, z, 2.5)
        steep = np.linalg.norm(slope, axis=1)
        # A wall this wide would stick out into the water beside it.
        clear = np.min(np.hypot(x[:, None] - self.stream[:, 0], z[:, None] - self.stream[:, 1]), 1) > 9
        keep = (steep > 0.72) & clear
        x, z, slope, steep = x[keep], z[keep], slope[keep], steep[keep]
        shells = {n: self.shell(n) for n in ("FaceA", "FaceB")}
        placed = np.zeros((0, 2))
        for i in np.argsort(-steep + rng.uniform(0, 0.4, len(x))):
            if len(placed) and np.min(np.hypot(*(placed - [x[i], z[i]]).T)) < 2.6:
                continue
            name = "FaceA" if steep[i] < 1.35 else "FaceB"
            points, rim, lean = shells[name]
            size = rng.uniform(0.55, 1.05)
            heading = np.arctan2(-slope[i, 0], -slope[i, 1]) + rng.normal(0, 0.22)
            # Tip the scan so that it lies as steep as the ground.
            tip = np.clip(np.arctan(steep[i]) - lean, -0.5, 0.45)
            q = after(turn(np.array([[0.0, 1, 0]]), np.array([heading])), turn(np.array([[1.0, 0, 0]]), np.array([tip])))[0]
            spun = points * size + 2 * np.cross(q[:3], np.cross(q[:3], points * size) + q[3] * points * size)
            above = spun[:, 1] - self.bank.at(x[i] + spun[:, 0], z[i] + spun[:, 2])
            sink = np.percentile(above[rim], 80)
            # Rock that would hide altogether, or hang in the air, is left out.
            if np.mean(above[~rim] - sink > 0.12) < 0.35 or np.max(above[rim] - sink) > 1.3:
                continue
            placed = np.vstack([placed, [x[i], z[i]]])
            self.records.append((np.array([[x[i], -sink, z[i]]]), np.array([size]), q[None],
                                 np.array([self.names.index(name)])))

    def shell(self, name):
        """Some points of a scanned wall about its middle, which of them lie on its rim, and how steep it is."""
        shape = vertices(name)
        points = shape[self.rng.choice(len(shape), 700, replace=False)]
        u = np.ptp(points, 0)
        rim = (abs(points[:, 0]) > 0.42 * u[0]) | (points[:, 1] < 0.07 * u[1]) | (points[:, 1] > 0.94 * u[1])
        rise = np.polyfit(-points[:, 2], points[:, 1], 1)[0]
        return points, rim, np.arctan(rise)

    def around_falls(self, density, low, high):
        """Random places on the slopes beside the lowest falls."""
        middle, reach = np.array([3490.0, -2060.0]), 130.0
        n = self.rng.poisson(density * (2 * reach) ** 2 / 4)
        x, z = (middle[k] + self.rng.uniform(-reach, reach, n) for k in (0, 1))
        h = self.bank.at(x, z)
        dry = np.min(np.hypot(x[:, None] - self.stream[:, 0], z[:, None] - self.stream[:, 1]), 1) > 5
        keep = (h > low) & (h < high) & dry
        return x[keep], z[keep], h[keep]

    def forest_floor(self):
        """Mossy boulders and fallen trunks under the trees beside the falls."""
        rng = self.rng
        x, z, h = self.around_falls(0.16, 0.8, 70)
        steep = np.linalg.norm(self.bank.slope(x, z), axis=1)
        keep = (steep < 0.7) & (rng.uniform(0, 1, len(x)) < np.clip((noise(x, z, 15, 21) - 0.36) * 3, 0.08, 1))
        x, z = x[keep], z[keep]
        self.place(["MossA", "MossB", "MossC", "Round", "Rough", "Block"], x, z,
                   np.clip(rng.lognormal(-0.15, 0.6, len(x)), 0.3, 2.4), rng.uniform(0.3, 0.5, len(x)), 0.25, 0.6)
        # Blocks that broke off the walls lie in the edge of the pool.
        x, z, h = self.around_falls(0.5, -0.7, 0.35)
        self.place(["MossA", "MossC", "Rough", "Round", "Block", "Wedge"], x, z,
                   np.clip(rng.lognormal(-0.1, 0.55, len(x)), 0.35, 2.2), rng.uniform(0.2, 0.4, len(x)), 0.3, 0.4)
        x, z, h = self.around_falls(0.014, 0.8, 70)
        slope = self.bank.slope(x, z)
        keep = np.linalg.norm(slope, axis=1) < 0.9
        x, z, slope = x[keep], z[keep], slope[keep]
        # Trunks come to rest across the slope or point down it.
        along = np.arctan2(slope[:, 0], slope[:, 1]) + rng.choice([0, np.pi / 2], len(x), p=[0.7, 0.3]) + rng.normal(0, 0.3, len(x))
        self.place(["Trunk", "Trunk", "Branch", "Snag"], x, z, rng.uniform(0.9, 1.5, len(x)), np.full(len(x), 0.24), 0.03, 0.95, along)

    def walls(self):
        """Dry-stone walls hold the low steep banks of the village, turf along their tops."""
        spots = [np.array(p[::2]) for p in self.built]
        placed = np.zeros((0, 2))
        gx, gz = (v.ravel() for v in np.meshgrid(np.arange(-960, -640, 0.4), np.arange(470, 640, 0.4)))
        h = self.bank.at(gx, gz)
        line = abs(h - 0.12) < 0.09
        gx, gz = gx[line], gz[line]
        slope = self.bank.slope(gx, gz, 2.0)
        way = slope / (np.linalg.norm(slope, axis=1, keepdims=True) + 1e-6)
        rise = self.bank.at(gx + way[:, 0] * 3.5, gz + way[:, 1] * 3.5)
        keep = rise > 1.55
        gx, gz, way = gx[keep], gz[keep], way[keep]
        for i in np.lexsort((gz, gx)):
            at = np.array([gx[i], gz[i]])
            if len(placed) and np.min(np.linalg.norm(placed - at, axis=1)) < 2.55:
                continue
            if min(np.linalg.norm(s - at) for s in spots) < 5:
                continue
            near = np.hypot(gx - at[0], gz - at[1]) < 2.2
            out = -way[near].mean(0)
            heading = np.arctan2(out[0], out[1])
            q = turn(np.array([[0.0, 1, 0]]), np.array([heading]))
            top = min(2.1, max(1.2, float(self.bank.at(*(at - out * 3.0)[:, None])[0]) + 0.1))
            self.records.append((np.array([[at[0] - out[0] * 0.3, top - 2.1, at[1] - out[1] * 0.3]]), np.array([1.0]), q,
                                 np.array([self.names.index("Wall")])))
            for side in (-1.0, 0.0, 1.0):
                lip = at - out * 0.6 + np.array([out[1], -out[0]]) * side
                self.records.append((np.array([[lip[0], top - 0.02, lip[1]]]), self.rng.uniform(1.0, 1.5, 1), q,
                                     np.array([self.names.index("Turf")])))
            placed = np.vstack([placed, at])
        print(len(placed), "lengths of wall")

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

    def seated(self, table):
        """Reject bad seats after the last random draw so neighbouring stones keep their grain."""
        kind = table["k"]
        keep = np.ones(len(table), dtype=bool)
        # A loose chip has no shelf to rest on above a bank steeper than 45 degrees.
        chips = (kind >= self.names.index("Karst00")) & (kind <= self.names.index("Karst11"))
        chips &= (table["n"] == 0) & (table["s"] < .26) & (table["p"][:, 1] > .35)
        keep[chips] = np.linalg.norm(self.bank.slope(*table["p"][chips, ::2].T), axis=1) < 1.
        # The survey is cut away under the falls. A wall scan across this cut exposes its open rim.
        walls = np.isin(kind, [self.names.index("FaceA"), self.names.index("FaceB")])
        centres = table["p"][walls, ::2]
        # Keep the old random draws for the other banks, but leave the new Giessbach wall clear.
        keep[walls] &= (abs(centres[:, 0] - 3719) > 36) | (abs(centres[:, 1] + 2288) > 22)
        for stream in self.streams:
            course, mouth = outlet(self, stream)
            channel = course[np.linalg.norm(course - course[mouth], axis=1) < 11]
            gap = np.linalg.norm(centres[:, None] - channel, axis=2).min(axis=1)
            keep[walls] &= gap >= 4. + stream["width"] / 2
        return table[keep]

    def write(self):
        place, size, q, kind = (np.concatenate([r[i] for r in self.records]) for i in range(4))
        table = np.zeros(len(place), [("p", "<f4", 3), ("s", "<f4"), ("q", "<i2", 4), ("k", "<u2"), ("r", "<u2"),
                                      ("n", "<f4")])
        table["p"], table["s"], table["k"] = place, size, kind
        table["q"] = np.round(q / np.linalg.norm(q, axis=1, keepdims=True) * 32767)
        table["r"] = self.rng.integers(0, 65536, len(place))
        table = deposits(self, table, self.loose, self.waterline)
        table = undercut(self, self.seated(table))
        (OUT / "Scatter.bin").write_bytes(b"ASCT" + struct.pack("<I", len(table)) + table.tobytes())
        np.packbits(self.distance < 37, bitorder="little").tofile(OUT / "Lakeside.bin")
        boxes = contacts(table, self.kinds)
        (OUT / "rocks.json").write_text(json.dumps(boxes, separators=(",", ":")))
        shutil.copy(Path(__file__).parent / "kinds.json", OUT / "kinds.json")
        counts = np.bincount(table["k"], minlength=len(self.names))
        print({n: int(c) for n, c in zip(self.names, counts) if c}, len(boxes), "hull contact boxes")


if __name__ == "__main__":
    scatter = Scatter()
    scatter.lay()
    scatter.write()
