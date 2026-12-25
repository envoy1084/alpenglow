"""Dress Iseltwald: streets, cars, gardens and what stands about in them, in squares of 50 m. Run after build.py.

python Art/Structures/village.py
"""

import json
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np
import shapely

import garden
import ornament
import street
import surveyed
import terrace
import vehicles
import village_places as places
from access import CLOSE, Water
from build import MODELS, ROOT, place, publish, save
from house import House, style_of
from mesh import Mesh, unit
from spot import Spot
from surveyed import UP

sys.path.append(str(Path(__file__).resolve().parents[1] / "Gardens"))
import kitchen  # noqa: E402

CELL = 50
HOME = shapely.box(-1000, 430, -180, 830)
ROADS = ROOT / "research/scratchpad/geodata/roads.json"
# The hedges, trees and shrubs that Art/Gardens/lidar.py found.
GROWN = ROOT / "research/scratchpad/geodata/gardens.json"
# Half width and lift of each kind of road in swissTLM3D: 3 m and 4 m roads, lanes, footpaths.
WIDTHS = {9: 3.0, 10: 2.7, 11: 2.1, 15: 1.1, 16: 0.8}
ASPHALT, GRAVEL, SLABS = ("Built_Asphalt", (1.0, 1.0, 1.02)), ("Built_Limestone", (0.85, 0.8, 0.7)), ("Built_Limestone", (1.05, 1.03, 0.98))


def turned(way):
    """Degrees for a spot whose right hand points along (x, z)."""
    return np.degrees(np.arctan2(way[1], way[0]))


class Village:
    def __init__(self, found, ground):
        self.ground, self.things = ground, []
        self.random = np.random.default_rng(1291)
        self.houses = {b.number: shapely.transform(b.foot, lambda p, b=b: p + b.centre[[0, 2]]) for b in found
                       if b.foot.area > 8 and HOME.contains(shapely.Point(b.centre[0], b.centre[2]))}
        self.buildings = {b.number: b for b in found if b.number in self.houses}
        self.solid = shapely.union_all(list(self.houses.values()))
        self.roads = self.read_roads()
        self.streets = shapely.union_all([line.buffer(WIDTHS[kind] + 0.25) for kind, line in self.roads])
        self.cars = []

    def read_roads(self):
        out = []
        for feature in json.loads(ROADS.read_text()):
            kind = feature["properties"]["objektart"]
            for line in feature["geometry"]["coordinates"]:
                line = shapely.LineString(np.array(line)[:, :2] * [1, -1] + [-surveyed.ORIGIN[0], surveyed.ORIGIN[2]])
                for part in shapely.get_parts(line.intersection(HOME)):
                    if kind in WIDTHS and part.length > 3:
                        out.append((kind, part))
        return out

    def height(self, x, z):
        return float(self.ground.height(x, z))

    def put(self, x, z, heading, draw, small=True, y=None):
        self.things.append((x, self.height(x, z) if y is None else y, z, heading, draw, small))

    def dry(self, x, z):
        return self.height(x, z) > 0.8

    def run(self, line, draw, step=2.0, small=True):
        """A fence along a line. It steps down with the ground."""
        line = shapely.LineString(line)
        count = max(1, round(line.length / step))
        marks = np.array([line.interpolate(k / count, normalized=True).coords[0] for k in range(count + 1)])
        for a, b in zip(marks, marks[1:]):
            if not (self.dry(*a) and self.dry(*b)):
                continue
            length = np.linalg.norm(b - a)
            self.put(*a, turned(b - a), lambda spot, n=length: draw(spot, n), small, min(self.height(*a), self.height(*b)))

    def streetscape(self):
        for kind, line in self.roads:
            half = WIDTHS[kind]
            skin, tint = GRAVEL if kind == 16 else ASPHALT
            count = max(2, round(line.length / 1.5))
            points = np.array([line.interpolate(k / count, normalized=True).coords[0] for k in range(count + 1)])
            self.pave(points, half, skin, tint)
            if kind <= 11:
                self.lakeside(points, half + 0.35)

        for line, half, slabs in places.PAVED:
            line = shapely.LineString(line)
            points = np.array([line.interpolate(k / 24, normalized=True).coords[0] for k in range(25)])
            self.pave(points, half, *(SLABS if slabs else ASPHALT), 0.03)

    def pave(self, points, half, skin, tint, lift=0.05):
        for k in range(0, len(points) - 1, 16):
            piece = points[k : k + 17]
            self.put(*piece[len(piece) // 2], None, lambda mesh, at, near, p=piece: street.ribbon(
                mesh, p - at[[0, 2]], half, lambda x, z: self.ground.height(x + at[0], z + at[2]), skin, tint, lift), False)

    def lakeside(self, points, away):
        """A tube rail wherever the lake lies close beside the road."""
        way = unit(np.gradient(points, axis=0))
        for s in (-1, 1):
            side = np.stack([-way[:, 1], way[:, 0]], 1) * s
            edge, beyond = points + side * away, points + side * (away + 5)
            for a, b, c in zip(edge, edge[1:], beyond):
                if self.height(*c) < 0.3 and self.dry(*a) and self.dry(*b) and not self.solid.intersects(shapely.LineString([a, b])):
                    ya, yb = self.height(*a), self.height(*b)
                    self.put(*a, None, lambda mesh, at, near, p=np.array([a[0], ya, a[1]]), q=np.array([b[0], yb, b[1]]): street.rail(
                        mesh, p - at * [1, 0, 1], q - at * [1, 0, 1], near), False)

    def fixed(self):
        for a, b, count, heading in places.CARS:
            for x, z in np.linspace(a, b, count):
                kind = ["hatch", "estate", "hatch", "van", "hatch"][self.random.integers(5)]
                self.cars.append(shapely.Point(x, z).buffer(2.8))
                self.put(x, z, heading + self.random.normal(0, 1.5), lambda spot, k=kind: vehicles.car(spot, k), False)
        for x, z, heading in places.CARAVANS:
            self.put(x, z, heading, vehicles.caravan, False)
        for x, z, heading in places.TRAILERS:
            self.put(x, z, heading, vehicles.boat_trailer, False)
        for rows, draw, small in ((places.BENCHES, street.bench, True), (places.LAMPS, street.lamp, False), (places.BINS, street.bin, True), (places.SIGNPOSTS, street.signpost, True),
                                  (places.FLAGPOLES, street.flagpole, False)):
            for x, z, heading in rows:
                self.put(x, z, heading, draw, small)
        for x, z, cloth in places.PARASOLS:
            self.put(x, z, self.random.uniform(0, 90), lambda spot, c=cloth: (garden.parasol(spot, c), garden.table(spot)), False)
        for line in kitchen.BEDS:
            for middle, way, length in kitchen.lengths(line):
                self.put(*middle, turned(way), lambda spot, n=length: garden.dug_bed(spot, n, kitchen.BROAD))
        for kind, line in places.FENCES:
            self.run(line, garden.FENCES[kind], small=False)

    def gardens(self):
        """A plot around each house, enclosed, with what its people keep in it."""
        taken = shapely.union_all([self.streets, *self.cars, *[shapely.LineString(f).buffer(1) for _, f in places.FENCES],
                                  *[shapely.LineString(b).buffer(kitchen.BROAD) for b in kitchen.BEDS]])
        self.grown = self.standing()
        for number, foot in self.houses.items():
            x, z = foot.centroid.coords[0]
            random = np.random.default_rng(number)
            around = [self.height(x + 45 * np.sin(t), z + 45 * np.cos(t)) for t in np.arange(0, 6.3, 0.4)]
            if foot.area < 45 or (min(around) > 0.3 and random.random() < 0.6):
                continue
            plot = foot.buffer(random.uniform(4.5, 7), join_style="mitre").simplify(0.5)
            plot = plot.difference(taken).difference(self.solid.difference(foot).buffer(1.2))
            plot = max((p for p in shapely.get_parts(plot) if p.geom_type == "Polygon"), key=lambda p: p.area, default=None)
            if plot is None or plot.area - foot.area < 40:
                continue
            taken = taken.union(plot.buffer(0.4))
            self.enclose(plot, foot, random)
            self.furnish(number, plot.difference(foot.buffer(0.9)).buffer(-0.7), foot, random)

    def standing(self):
        """The ground under hedges, trunks and shrubs, where nothing else can stand."""
        found = json.loads(GROWN.read_text())
        rows = [shapely.LineString(row["line"]).buffer(row["wide"] / 2 + 0.2) for row in found["hedges"]]
        rows += [shapely.Point(tree["place"]).buffer(0.6) for tree in found["trees"]]
        return shapely.union_all(rows + [shapely.Point(bush["place"]).buffer(bush["radius"]) for bush in found["shrubs"]])

    def enclose(self, plot, foot, random):
        """A fence where no hedge stands. Many gardens have neither."""
        kind = random.choice(["picket", "rail", "wire", ""], p=[0.24, 0.16, 0.12, 0.48])
        if not kind:
            return
        ring = np.array(plot.exterior.coords)
        gate = shapely.Point(ring[random.integers(len(ring) - 1)]).buffer(1.6)
        for a, b in zip(ring[:-1], ring[1:]):
            side = shapely.LineString([a, b]).difference(foot.buffer(1.0)).difference(gate).difference(self.grown)
            for part in shapely.get_parts(side):
                if part.length > 1.2:
                    self.run(np.array(part.coords), garden.FENCES[kind])

    def furnish(self, number, free, foot, random):
        for chance, room, draw in ((0.45, 1.7, garden.dryer), (0.45, 1.6, lambda s: (garden.parasol(s), garden.table(s))), (0.4, 0.5, None)):
            open_ = free.difference(self.grown).buffer(-room)
            if open_.is_empty or random.random() > chance:
                continue
            west, north, east, south = open_.bounds
            for _ in range(40):
                p = np.array([random.uniform(west, east), random.uniform(north, south)])
                slope = max(abs(self.height(*(p + d)) - self.height(*p)) for d in ([1.5, 0], [0, 1.5], [-1.5, 0], [0, -1.5]))
                if open_.contains(shapely.Point(p)) and self.dry(*p) and slope < 0.35:
                    line = max(zip(foot.convex_hull.exterior.coords[:-1], foot.convex_hull.exterior.coords[1:]), key=lambda k: np.hypot(k[1][0] - k[0][0], k[1][1] - k[0][1]))
                    self.put(*p, turned(np.subtract(line[1], line[0])), draw or (lambda s: garden.flower_bed(s, 2.4)))
                    free = free.difference(shapely.Point(p).buffer(room + 0.3))
                    break
        self.against_walls(self.buildings[number], random)

    def against_walls(self, building, random):
        """Firewood under the eaves, a bench beside the door."""
        for wall in sorted(building.walls, key=lambda w: -w.shape.area)[1:4]:
            a, _, b, _ = wall.shape.bounds
            if b - a < 4 or random.random() < 0.35:
                continue
            spot = wall.at([[a + 0.5, 0]])[0] + wall.n * 0.06 + building.centre
            size = random.uniform(1.8, min(4.5, b - a - 1))
            y = min(self.height(*(spot + wall.u * k + wall.n * 0.3)[[0, 2]]) for k in (0, size))
            if y < 0.8 or y > building.centre[1] + building.low[1] + 4:
                continue
            draw = lambda s, n=size, w=wall: ornament.firewood(s.mesh, s.at, w.u, w.n, n, 1.2, s.near)  # noqa: E731
            self.put(spot[0], spot[2], 0, draw, True, y)

    def stoves(self):
        """Tops of the chimneys that smoke on a cool morning, for the game's vapours."""
        tops = []
        for number, building in self.buildings.items():
            style = style_of(building, (120, 100, 90))
            flue = House(building, self.ground, style, False).flue(0) if style.chimneys and number % 12 == 0 else None
            if flue is not None:
                tops += (flue[1] + UP * (flue[2] + 0.4) + building.centre).round(2).tolist()
        (ROOT / "Assets/FarShore/Chimneys.json").write_text(json.dumps(tops))
        print("smoking chimneys", len(tops) // 3)

    def write(self):
        cells = defaultdict(list)
        points = np.array([thing[:3] for thing in self.things])
        away = Water(self.ground).distances(points[:, [0, 2]], points[:, 1])
        for thing, distance in zip(self.things, away):
            cells[int(thing[0] // CELL), int(thing[2] // CELL)].append((*thing, distance < CLOSE))
        out = []
        for k, ((i, j), things) in enumerate(sorted(cells.items())):
            middle = np.array([(i + 0.5) * CELL, 0, (j + 0.5) * CELL])
            close = any(t[-1] for t in things)
            row = place(f"Dressing{k}", middle, farOnly=not close)
            for near in (True, False) if close else (False,):
                mesh = Mesh(k)
                for x, y, z, heading, draw, small, accessible in things:
                    fine = near and accessible
                    if small and not fine:
                        continue
                    if heading is None:
                        draw(mesh, middle, fine)
                    else:
                        draw(Spot(mesh, np.array([x, y, z]) - middle, heading, fine))
                if near and mesh.blocks:
                    # Small items vanish from the far mesh. Its bounds may miss an entire row of fencing.
                    points = np.concatenate([b[0] for parts in mesh.blocks.values() for b in parts])
                    row["bounds"] = dict(low=points.min(0).tolist(), high=points.max(0).tolist())
                if not set(mesh.blocks) - {"Built_Leaf"}:
                    # Every place needs a distant version, even one that shows nothing, and something to bake shade from.
                    mesh.box("Built_Paint", [0, -5, 0], np.eye(3), (0, 0, 0), (0.01, 0.01, 0.01))
                mesh.shade(min(t[1] for t in things) - 0.05)
                save(mesh, f"Dressing{k}" + ("" if near else "Far"))
            out.append(row)
        return out


def main():
    for old in MODELS.glob("Dressing[0-9]*.model"):
        old.unlink()
    village = Village(surveyed.load(), surveyed.Ground())
    village.streetscape()
    village.fixed()
    village.gardens()
    village.stoves()
    rows = village.write()
    for near in (True, False):
        save(terrace.build(near), "HotelTerrace" + ("" if near else "Far"))
    (ROOT / "Assets/Solids").mkdir(exist_ok=True)
    (ROOT / "Assets/Solids/HotelTerrace.json").write_text(json.dumps(terrace.solids()))
    publish("Dressing", [*rows, place("HotelTerrace", terrace.CENTRE)])


if __name__ == "__main__":
    main()
