"""The real buildings around the lake, from swissBUILDINGS3D 3.0 (swisstopo open data).

python Art/Structures/surveyed.py    downloads the sheets and caches every building as flat roof and wall pieces.
"""

import json
import pickle
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

import numpy as np
import shapely
from PIL import Image

from mesh import unit

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "research/scratchpad/geodata/buildings"
STORE = CACHE / "buildings.pickle"
ORIGIN = np.array([2641000.0, 563.75, 1174100.0])
SITE = "7.88,46.675,8.035,46.745"
API = "https://data.geo.admin.ch/api/stac/v0.9/collections/ch.swisstopo.swissbuildings3d_3_0/items"
GML, BUILDING, GENERIC = (f"{{http://www.opengis.net/{k}}}" for k in ("gml", "citygml/building/2.0", "citygml/generics/2.0"))
UP = np.array([0.0, 1.0, 0.0])


class Plane:
    """A flat piece: a polygon in the axes u (level) and v (up the slope), facing n."""

    def __init__(self, normal, middle):
        self.n = unit(normal)
        level = np.cross(UP, self.n)
        self.u = unit(level) if np.linalg.norm(level) > 0.02 else np.array([1.0, 0.0, 0.0])
        self.v = np.cross(self.n, self.u)
        self.origin = self.n * (self.n @ middle)
        self.shape = None

    def flat(self, points):
        q = np.asarray(points) - self.origin
        return np.stack([q @ self.u, q @ self.v], -1)

    def at(self, flat):
        flat = np.asarray(flat, float)
        return self.origin + flat[..., :1] * self.u + flat[..., 1:2] * self.v


def triangle_normals(faces):
    a = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])
    area = np.linalg.norm(a, axis=1) / 2
    return a / np.maximum(area[:, None] * 2, 1e-9), area


def planes(faces, upward):
    """Join triangles that lie in one plane."""
    if not len(faces):
        return []
    normals, area = triangle_normals(faces)
    if upward:
        normals = np.where(normals[:, 1:2] < 0, -normals, normals)
    left = area > 0.02
    out = []
    while left.any():
        k = np.argmax(np.where(left, area, 0))
        away = np.abs((faces - faces[k].mean(0)) @ normals[k]).max(1)
        near = left & (normals @ normals[k] > 0.995) & (away < 0.14)
        near[k] = True
        left &= ~near
        plane = Plane((normals[near] * area[near, None]).sum(0), np.average(faces[near].mean(1), 0, area[near]))
        pieces = [shapely.Polygon(plane.flat(f)).buffer(0.02, join_style="mitre") for f in faces[near]]
        shape = shapely.union_all(pieces).buffer(-0.02, join_style="mitre").simplify(0.06).buffer(0)
        if shape.area > 0.15:
            plane.shape = shape
            out.append(plane)
    return out


class Building:
    """One surveyed building, in world axes about its own centre at the lake's level."""

    def __init__(self, number, faces, kind):
        self.number, self.kind = number, kind
        points = np.concatenate([f.reshape(-1, 3) for f in faces.values() if len(f)])
        self.low, self.high = points.min(0), points.max(0)
        self.centre = np.array([(self.low[0] + self.high[0]) / 2, 0, (self.low[2] + self.high[2]) / 2])
        faces = {k: f - self.centre for k, f in faces.items()}
        base = faces["Ground"] if len(faces["Ground"]) else faces["Roof"]
        self.foot = shapely.union_all([shapely.Polygon(f[:, [0, 2]]).buffer(0.02) for f in base]).buffer(-0.02)
        self.roofs = planes(faces["Roof"], True)
        self.walls = self.outer(planes(faces["Wall"], False))

    def outer(self, walls):
        """Walls that face the open, turned outwards."""
        kept = []
        for wall in walls:
            if abs(wall.n[1]) > 0.1 or wall.shape.area < 1.0:
                continue
            spot = wall.at(np.array(wall.shape.representative_point().coords)[0])
            front, back = (self.foot.contains(shapely.Point(*(spot + s * 0.35 * wall.n)[[0, 2]])) for s in (1, -1))
            if front == back:
                # Dormers, towers and upper storeys stand on a roof, inside the footprint.
                front, back = (not self.open(wall, side) for side in (1, -1))
                if front == back:
                    continue
            if front:
                turned = Plane(-wall.n, wall.origin)
                turned.shape = shapely.transform(wall.shape, lambda p, w=wall, t=turned: t.flat(w.at(p)))
                wall = turned
            kept.append(wall)
        return kept

    def open(self, wall, side):
        """Whether the roof on one side of a wall, past its own eaves, lies well below its top."""
        top = wall.at(np.array([[wall.shape.centroid.x, wall.shape.bounds[3]]]))[0]
        ahead = [top + reach * side * wall.n for reach in (0.5, 1.3, 2.1)]
        return min(self.roof_height(p[0], p[2]) for p in ahead) < top[1] - 0.9

    def roof_height(self, x, z):
        """Highest roof above a place, or -100 beside the building."""
        best = -100.0
        for roof in self.roofs:
            if roof.n[1] < 0.05:
                continue
            y = (roof.n @ roof.origin - roof.n[0] * x - roof.n[2] * z) / roof.n[1]
            if roof.shape.buffer(0.02).contains(shapely.Point(*roof.flat([x, y, z]))):
                best = max(best, y)
        return best


def fetch():
    newest, url = {}, f"{API}?bbox={SITE}&limit=100"
    while url:
        with urllib.request.urlopen(url, timeout=60) as reply:
            page = json.load(reply)
        for item in page["features"]:
            sheet = item["id"].split("_")[-1]
            link = next((a["href"] for a in item["assets"].values() if a["href"].endswith("citygml.zip")), None)
            if link and item["id"] > newest.get(sheet, ("",))[0]:
                newest[sheet] = (item["id"], link)
        url = next((k["href"] for k in page.get("links", []) if k["rel"] == "next"), None)
    CACHE.mkdir(parents=True, exist_ok=True)
    for _, link in newest.values():
        # The name that Art/FarShore/fetch.py gives it.
        file = CACHE / link.rsplit("/", 1)[1]
        if not file.exists():
            urllib.request.urlretrieve(link, file)
        with zipfile.ZipFile(file) as pack:
            pack.extractall(CACHE / "gml")


def read(sheet):
    for _, element in ET.iterparse(sheet):
        if element.tag != BUILDING + "Building":
            continue
        faces, kind = {"Roof": [], "Wall": [], "Ground": []}, None
        for name in faces:
            for surface in element.iter(f"{BUILDING}{name}Surface"):
                for ring in surface.iter(GML + "posList"):
                    p = np.array(ring.text.split(), float).reshape(-1, 3)[:3]
                    faces[name].append([p[:, 0] - ORIGIN[0], p[:, 2] - ORIGIN[1], ORIGIN[2] - p[:, 1]])
        for text in element.iter(GENERIC + "stringAttribute"):
            if text.get("name") == "OBJEKTART":
                kind = text[0].text
        element.clear()
        if faces["Roof"]:
            yield {k: np.array(v, float).reshape(-1, 3, 3).transpose(0, 2, 1) for k, v in faces.items()}, kind


def load():
    with STORE.open("rb") as source:
        return pickle.load(source)


class Ground:
    """The baked survey, as the game reads it, and the colour of the aerial photograph."""

    def __init__(self):
        self.shore, self.basin = (self.grid(ROOT / f"Assets/Lake/{n}.height") for n in ("Shore", "Basin"))
        Image.MAX_IMAGE_PIXELS = None
        self.photo = np.asarray(Image.open(ROOT / "Assets/Lake/Basin.png").convert("RGB"))

    @staticmethod
    def grid(file):
        data = file.read_bytes()
        size = int.from_bytes(data[4:8], "little")
        spacing, low, span = np.frombuffer(data[8:20], "<f4")
        return np.frombuffer(data[20:], "<u2").reshape(size, size), float(spacing), float(low), float(span)

    def height(self, x, z):
        x, z = np.asarray(x, float), np.asarray(z, float)
        out = []
        for samples, spacing, low, span in (self.shore, self.basin):
            size = len(samples)
            u, v = (np.clip(k / spacing + size / 2 - 0.5, 0, size - 1.001) for k in (x, z))
            i, j = u.astype(int), v.astype(int)
            s, t = u - i, v - j
            a = samples[j, i] * (1 - s) + samples[j, i + 1] * s
            b = samples[j + 1, i] * (1 - s) + samples[j + 1, i + 1] * s
            out.append((a * (1 - t) + b * t) / 65535 * span + low)
        inside = np.maximum(np.abs(x), np.abs(z)) < len(self.shore[0]) * self.shore[1] / 2 - 2 * self.shore[1]
        return np.where(inside, out[0], out[1])

    def colour(self, x, z):
        size = len(self.photo)
        i, j = (np.clip((np.asarray(k) / 3 + size / 2).astype(int), 0, size - 1) for k in (x, z))
        return self.photo[j, i].astype(float)


def clearings(found):
    """Where the lidar canopy must give way: under buildings and along the funicular. Read by Art/Lake/bake.py."""
    rings = [np.array(b.foot.buffer(5).convex_hull.exterior.coords) + b.centre[[0, 2]] for b in found if b.foot.area]
    track = shapely.LineString([[3345, -1990], [3690, -2042]]).buffer(5)
    rings.append(np.array(track.exterior.coords))
    (CACHE / "clearings.json").write_text(json.dumps([r.round(1).tolist() for r in rings]))


def main():
    fetch()
    found = []
    for sheet in sorted((CACHE / "gml").rglob("*.gml")):
        for faces, kind in read(sheet):
            found.append(Building(len(found), faces, kind))
        print(sheet.name, len(found), flush=True)
    with STORE.open("wb") as sink:
        pickle.dump(found, sink)
    clearings(found)


if __name__ == "__main__":
    # Under its own name, so that the cache can be read back from other scripts.
    __import__("surveyed").main()
