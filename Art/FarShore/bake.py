"""Bake the far shore for the engine: houses, street lamps, railways, the road and the lights on the summit.

Run fetch.py and houses.py first. Writes to Assets/FarShore. Everything is little-endian Float32 in the game's frame.

Houses.bin, 12 floats: foot X, Y, Z, turn of the ridge | width, length, eaves, ridge | roof R, G, B (linear), look.
    look = kind + 8 * round(15 * hip) + 128 * seed of 1024 steps. Kinds are in KINDS.
Lamps.bin, 4 floats: X, Y, Z, kind + seed. Kinds: 0 warm street lamp, 1 white street lamp, 2 landing stage, 3 hut, 4 summit.
Lines.json: polylines as [X, Y, Z] and the distance along them of every stop.
"""

import json
import pickle
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage, sparse, spatial
from scipy.sparse import csgraph

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Lake"))
import houses
import survey

OUT = survey.ROOT / "Assets/FarShore"
KINDS = dict(plaster=0, chalet=1, barn=2, hall=3, tower=4, nave=5)
SIZE, SPACING = 8192, 3.0
LANDINGS = [(2635163, 1172343), (2637745, 1174179), (2640060, 1176288), (2645825, 1178243)]
HUTS = [(2645800, 1181930, 3), (2644392, 1180310, 3), (2646255, 1181990, 3)]
SUMMIT = (2646260, 1182090)
BRIENZ_CHURCH = (3680, -4394)
# Chains of stations in LV95. Trains wait at every one.
VALLEY_LINE = [(2633022, 1171162), (2635270, 1172620), (2637468, 1174031), (2639766, 1176283), (2642131, 1178085),
               (2644445, 1178623), (2645866, 1178359), (2649823, 1177373)]  # fmt: skip
RACK_LINE = [(2645800, 1178400), (2644392, 1180297), (2645800, 1181978)]
ROAD = [(2635100, 1172500), (2637600, 1174150), (2639900, 1176350), (2642100, 1178130), (2645800, 1178330), (2648900, 1177700)]


def frame(points):
    p = np.asarray(points, float)
    return np.stack([p[:, 0] - survey.EAST, survey.NORTH - p[:, 1]], 1)


class Land:
    def __init__(self):
        self.ground = survey.tiles("ground", SIZE, SPACING)[0] - survey.LEVEL
        self.ground[np.isnan(self.ground)] = 0
        self.photo = survey.tiles("photo", SIZE, SPACING) / 255.0

    def spot(self, points):
        return np.asarray(points)[:, 1] / SPACING + SIZE / 2 - 0.5, np.asarray(points)[:, 0] / SPACING + SIZE / 2 - 0.5

    def height(self, points):
        return ndimage.map_coordinates(self.ground, self.spot(points), order=1, mode="nearest")

    def seen(self, points, rise):
        """True where the top of a thing can be seen from somewhere on the paddler's side of the lake."""
        found = np.zeros(len(points), bool)
        top = self.height(points) + rise
        for eye in [(-5300, 2700), (-3300, 1700), (-1500, 900), (0, 0), (1500, -900), (3400, -1300)]:
            eye = np.array(eye, float)
            clear = np.ones(len(points), bool)
            for t in np.linspace(0.02, 0.985, 160):
                line = 2.0 + (top - 2.0) * t
                clear &= self.height(eye + (points - eye) * t) < line
            found |= clear
        return found


def village(land):
    fits = pickle.loads(houses.FITS.read_bytes())
    centres = np.array([h["centre"] for h in fits])
    near = np.hypot(*centres.T) < 10500
    wanted = near & land.seen(centres, 7.0)
    fits = [h for h, keep in zip(fits, wanted) if keep and "unsichtbar" not in h["sort"] and "Unter" not in h["sort"]
            and "Mauer" not in h["sort"]]  # fmt: skip
    rng = np.random.default_rng(1856)
    photo = np.stack([ndimage.uniform_filter(band, 3) for band in land.photo])
    records = []
    for h in fits:
        x, z = h["centre"]
        j, i = (int(round(v[0])) for v in land.spot([(x, z)]))
        roof = np.clip(photo[:, j, i], 0.05, 0.8) ** 2.2
        area, roll = h["width"] * h["length"], rng.random()
        holy = "Sakral" in h["sort"] or "Kapelle" in h["sort"]
        if holy:
            kind = "nave"
        elif area > 420 or "Treibhaus" in h["sort"] or "tank" in h["sort"]:
            kind = "hall"
        elif area < 60 or h["foot"] > 260 and roll < 0.7:
            kind = "barn"
        else:
            kind = "chalet" if roll < 0.44 else "plaster"
        parts = [(x, z, h["width"], h["length"], h["eaves"], h["ridge"], h["hip"], kind)]
        if holy:
            # The survey's roof holds the tower too.
            nave = 0.52 * h["ridge"]
            parts = [(x, z, h["width"] * 0.85, h["length"], nave * 0.55, nave, h["hip"], "nave")]
            along = np.array([np.cos(h["turn"]), np.sin(h["turn"])]) * h["length"] * 0.5
            tall = np.hypot(x - BRIENZ_CHURCH[0], z - BRIENZ_CHURCH[1]) < 60
            side = min(6.4, h["width"] * 0.45)
            parts.append((x + along[0], z + along[1], side, side, h["ridge"] * (0.9 if tall else 0.75),
                          h["ridge"] * (1.55 if tall else 1.2), 1.0, "tower"))  # fmt: skip
        for x, z, width, length, eaves, ridge, hip, kind in parts:
            look = KINDS[kind] + 8 * round(15 * hip) + 128 * int(rng.integers(1024))
            records.append((x, h["foot"], z, h["turn"], width, length, eaves, ridge, *roof, look))
    records = np.array(records, "<f4")
    # Neighbours lie together so that the engine can skip whole blocks.
    block = np.floor(records[:, [0, 2]] / 700)
    records = records[np.lexsort((block[:, 0], block[:, 1]))]
    records.tofile(OUT / "Houses.bin")
    print("Houses.bin", len(records), "of", len(centres))
    return records, fits


def clear(records, fits, lines):
    """Ground that Art/Lake/bake.py must keep free of the lidar surface: roofs and tracks are in it."""
    image = Image.new("L", (4096, 4096))
    pen = ImageDraw.Draw(image)
    spot = lambda p: tuple(np.asarray(p) / 6.0 + 2048)
    for h in fits:
        for ring in h["outline"]:
            pen.polygon([spot(p) for p in ring[:, [0, 2]]], fill=255)
    for line in lines:
        pen.line([spot(p) for p in np.asarray(line)[:, [0, 2]]], fill=255, width=2)
    mask = ndimage.binary_dilation(np.array(image) > 0, iterations=1)
    Image.fromarray(mask.astype(np.uint8) * 255).save(survey.CACHE / "open-ground.png")


def path(features, stops, detour=lambda feature: 1.0):
    """Shortest way over a net of surveyed lines through the given places. `detour` makes some of them longer."""
    index, points, links, costs = {}, [], [], []

    def node(p):
        key = (round(p[0]), round(p[1]))
        if key not in index:
            index[key] = len(points)
            points.append(p)
        return index[key]

    for feature in features:
        for strand in feature["geometry"]["coordinates"]:
            ids = [node(p) for p in strand]
            fresh = [(a, b) for a, b in zip(ids[:-1], ids[1:]) if a != b]
            links += fresh
            costs += [detour(feature)] * len(fresh)
    points = np.array(points)
    tree = spatial.cKDTree(points)
    # Neighbouring map sheets do not always join to the metre.
    joints = list(tree.query_pairs(4.0))
    links += joints
    costs += [5.0] * len(joints)
    a, b = np.array(links).T
    span = np.hypot(*(points[a] - points[b]).T) * costs
    net = sparse.coo_matrix((span + 1e-3, (a, b)), shape=(len(points),) * 2).tocsr()
    net = net.maximum(net.T)
    ids = tree.query(np.asarray(stops, float))[1]
    route = [ids[0]]
    for start, end in zip(ids[:-1], ids[1:]):
        length, before = csgraph.dijkstra(net, indices=start, return_predecessors=True)
        assert np.isfinite(length[end]), "the line is broken"
        leg = [end]
        while leg[-1] != start:
            leg.append(before[leg[-1]])
        route += leg[-2::-1]
    return points[route]


def even(points, step):
    along = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(points, axis=0).T))])
    keep = np.concatenate([[True], np.diff(along) > 0.01])
    at = np.arange(0, along[-1], step)
    line = np.stack([np.interp(at, along[keep], points[keep, k]) for k in (0, 1)], 1)
    return np.stack([ndimage.gaussian_filter1d(line[:, k], 12 / step, mode="nearest") for k in (0, 1)], 1)


def graded(land, line, step, steepest):
    """Tracks neither climb over the hill they tunnel through nor drop into the ditch they bridge."""
    # A single low sample is a gap in the survey or a ravine under a bridge.
    level = ndimage.median_filter(land.height(line), 9, mode="nearest")
    rise = steepest * step * np.abs(np.subtract.outer(np.arange(len(line)), np.arange(len(line))))
    level = ((level + rise).min(1) + (level - rise).max(1)) / 2
    level = ndimage.gaussian_filter1d(level, 25 / step, mode="nearest")
    return np.stack([line[:, 0], level, line[:, 1]], 1)


def stops_on(line, stops):
    flat = line[:, [0, 2]]
    run = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(flat, axis=0).T))])
    return [round(float(run[np.argmin(np.hypot(*(flat - s).T))]), 1) for s in frame(stops)]


def railways(land):
    rails = json.loads((survey.CACHE / "rails.json").read_text())
    roads = json.loads((survey.CACHE / "roads.json").read_text())
    sort = lambda f: (f["properties"]["objektart"], f["properties"]["zahnradbahn"])
    streets = [f for f in roads if f["properties"]["objektart"] in (4, 6, 8, 9, 10, 11, 20)]
    through = lambda f: 1.0 if f["properties"]["verkehrsbedeutung"] in (200, 300) else 4.0
    sources = {
        "valley": (path([f for f in rails if sort(f) == (2, 1)], VALLEY_LINE), VALLEY_LINE, 10.0, 0.03),
        "rack": (path([f for f in rails if sort(f) == (2, 2)], RACK_LINE), RACK_LINE, 10.0, 0.36),
        "road": (path(streets, ROAD, through), ROAD[:1], 10.0, 0.09),
    }
    result = {}
    for name, (points, stops, step, steepest) in sources.items():
        line = graded(land, even(frame(points), step), step, steepest)
        result[name] = dict(points=np.round(line, 2).tolist(), stops=stops_on(line, stops))
        grade = np.abs(np.diff(line[:, 1])) / step
        print(name, f"{len(line) * step / 1000:.1f} km, steepest {grade.max():.2f}", result[name]["stops"])
    (OUT / "Lines.json").write_text(json.dumps(result))
    return result, roads


def lamps(land, records, roads):
    """A lamp every 38 m where houses stand along a street."""
    homes = spatial.cKDTree(records[:, [0, 2]])
    rng = np.random.default_rng(1903)
    places = []
    for feature in roads:
        if feature["properties"]["objektart"] not in (8, 9, 10, 11):
            continue
        for strand in feature["geometry"]["coordinates"]:
            line = frame(strand)
            if np.hypot(*np.diff(line, axis=0).T).sum() < 12:
                continue
            for p in even(line, 38.0) if len(line) > 1 else []:
                if len(homes.query_ball_point(p, 55)) >= (4 if feature["properties"]["objektart"] < 11 else 6):
                    places.append(p)
    places = np.array(places)
    # Streets meet: keep one lamp where two would stand together.
    twins = spatial.cKDTree(places).query_pairs(24)
    places = np.delete(places, list({b for _, b in twins}), axis=0)
    places = places[land.seen(places, 6.5)]
    kinds = (rng.random(len(places)) < 0.45).astype(float)
    listed = [(*p, h + 6.5, k) for p, h, k in zip(places, land.height(places), kinds)]
    for p in frame(LANDINGS):
        listed += [(p[0] + dx, p[1] + dz, 3.6, 2) for dx, dz in [(0, 0), (9, 5), (-9, -5)]]
    for *p, kind in HUTS:
        q = frame([p])
        listed.append((*q[0], land.height(q)[0] + 4, kind))
    q = frame([SUMMIT])
    listed.append((*q[0], land.height(q)[0] + 9, 4))
    listed = np.array(listed)[:, [0, 2, 1, 3]]
    listed[:, 3] += rng.random(len(listed)) * 0.98
    listed.astype("<f4").tofile(OUT / "Lamps.bin")
    print("Lamps.bin", len(listed), "summit", listed[-1].round(1))


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    land = Land()
    records, fits = village(land)
    lines, roads = railways(land)
    clear(records, fits, [line["points"] for line in lines.values()])
    lamps(land, records, roads)
