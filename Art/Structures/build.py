"""Build every structure on the shore: models into Assets/Models, and lists of where they stand.

Usage: build.py [landmarks] [boathouses] [works] [villages]. Run Art/Structures/surveyed.py and skins.py first.
"""

import json
import shutil
import sys
from collections import defaultdict
from copy import copy
from dataclasses import replace
from multiprocessing import Pool
from pathlib import Path

import numpy as np
import shapely
from scipy.ndimage import distance_transform_edt

import boathouses
import landmarks
import surveyed
import works
from access import CLOSE, MIDDLE, Water
from house import House, style_of
from massing import Massing, Speck
from mesh import Mesh

ROOT = Path(__file__).resolve().parents[2]
MODELS = ROOT / "Assets/Models"
SKIPPED = {"Gebaeude unsichtbar", "Unterirdisches Gebaeude", "Mauer gross", "Bruecke gedeckt"}
PLAIN = {"Lagertank", "Treibhaus", "Hochkamin", "Sakraler Turm", "Turm"}
SEEN = 700
CELL = 200
# Middle of the lake from end to end, as in Art/FarShore/houses.py.
LAKE_AXIS = (-7600, 2700), (6200, -3500)
# Survey numbers of boathouses that the waterfront models itself.
WATERFRONT = {5536}


def publish(name, places):
    source = ROOT / f"Art/Structures/{name}.json"
    source.write_text(json.dumps(places, indent=1) + "\n")
    (ROOT / "Assets/Structures").mkdir(exist_ok=True)
    shutil.copy(source, ROOT / f"Assets/Structures/{name}.json")


def place(model, at, **more):
    return dict(model=model, position=[round(float(k), 3) for k in at], heading=0, **more)


def save(mesh, name):
    triangles, vertices = mesh.write(MODELS / f"{name}.model")
    print(f"{name}: {triangles} triangles, {vertices} vertices", flush=True)


def shaded(house):
    mesh = house.build()
    mesh.shade(house.low, fine=house.near)
    return mesh


def levels(name, kind, building, ground, style, away):
    """Only the models that can be seen from the water. A middle model retains the reveals and balcony profile."""
    if away < CLOSE:
        save(shaded(kind(building, ground, style, True)), name)
    if away < MIDDLE:
        modest = replace(style, roof=copy(style.roof))
        modest.roof.fine = False
        save(shaded(kind(building, ground, modest, True)), name + "Mid")
    # The same light shell stands alone, then joins the other roofs in its hamlet.
    if kind is House:
        far = Massing(building, ground, style, False).build()
    else:
        far = shaded(kind(building, ground, style, False))
    save(far, name + "Far")
    return far, place(name, building.centre, farOnly=bool(away >= CLOSE), medium=bool(away < MIDDLE))


def build_landmarks(found, ground, water):
    places = []
    for number, name, kind in landmarks.LANDMARKS:
        building = found[number]
        _, row = levels(name, kind, building, ground, kind.dress, water.building(building, ground))
        places.append(row)
    publish("Landmarks", places)


def build_boathouses(found, ground, water):
    places = []
    (ROOT / "Assets/Solids").mkdir(exist_ok=True)
    for number in boathouses.NUMBERS:
        name = f"Boathouse{number}"
        building = found[number]
        _, row = levels(name, boathouses.Boathouse, building, ground, boathouses.Boathouse.dress, water.building(building, ground))
        (ROOT / f"Assets/Solids/{name}.json").write_text(json.dumps(boathouses.solids(building)))
        places.append(row)
    publish("Boathouses", places)
    thin_far_shore(set(), np.array([found[k].centre[[0, 2]] for k in boathouses.NUMBERS]))


def build_works(ground, water):
    places = []
    for name, make in (("Funicular", works.funicular), ("RoadWall", works.road_wall)):
        for k, (far, at) in enumerate(make(ground, False)):
            model = f"{name}{k + 1}"
            away = water.mesh(far, at)
            if away < CLOSE:
                near, _ = next(make(ground, True, only=k))
                save(near, model)
            save(far, model + "Far")
            places.append(place(model, at, farOnly=bool(away >= CLOSE)))
    for k, (car, at) in enumerate(works.cars(), 1):
        model = f"FunicularCar{k}"
        far = car.outline()
        medium = bool(water.mesh(far, at) < MIDDLE)
        if medium:
            save(car.build(), model + "Mid")
        save(far, model + "Far")
        places.append(place(model, at, farOnly=True, medium=medium))
    bridge, at = next(works.footbridge(ground, False))
    save(bridge, "GiessbachBridge1Far")
    places.append(place("GiessbachBridge1", at, farOnly=True))
    publish("Works", places)


def from_water(ground):
    """Distance to the lake, by world X and Z."""
    step = 10.0
    x, z = np.arange(-7990, 7990, step), np.arange(-5990, 5990, step)
    away = distance_transform_edt(ground.height(*np.meshgrid(x, z)) > 0.05) * step
    return lambda at: float(away[np.abs(z - at[2]).argmin(), np.abs(x - at[0]).argmin()])


def afloat(building, ground):
    """Boathouses stand over the lake, and belong to the waterfront."""
    west, north, east, south = building.foot.bounds
    x, z = np.meshgrid(np.linspace(west, east, 7), np.linspace(north, south, 7))
    inside = shapely.contains_xy(building.foot, x, z)
    return inside.any() and np.mean(ground.height(x[inside] + building.centre[0], z[inside] + building.centre[2]) < 0.2) > 0.4


def start():
    """Each worker reads the survey once."""
    global GROUND
    GROUND = surveyed.Ground()


def ordinary(building, water):
    """A row for streaming, plus the same house in two village-wide meshes."""
    ground = GROUND
    spots = np.concatenate([r.at(np.array(r.shape.representative_point().coords)) for r in building.roofs]) + building.centre
    style = style_of(building, np.median(ground.colour(spots[:, 0], spots[:, 2]).reshape(-1, 3), 0))
    if building.kind in PLAIN:
        style = replace(style, windows=False, balconies=False, chimneys=0, lower=("Built_Plaster", (1.3, 1.3, 1.3)), lower_floors=9)
    speck = Speck(building, ground, style, False).build()
    if not building.walls or building.kind in PLAIN or water >= MIDDLE:
        return building, Massing(building, ground, style, False).build(), None, speck
    far, row = levels(f"House{building.number}", House, building, ground, style, water)
    return building, far, row, speck


def across(x, z):
    """On the north side of the lake, whose houses Art/FarShore draws."""
    (left, top), (right, bottom) = LAKE_AXIS
    return (right - left) * (z - top) - (bottom - top) * (x - left) < 0


def thin_far_shore(cells, stands):
    """Take the houses that stand here in full out of what Art/FarShore/bake.py wrote."""
    file = ROOT / "Assets/FarShore/Houses.bin"
    records = np.fromfile(file, "<f4").reshape(-1, 12)
    kept = np.array([across(x, z) or (int(x // CELL), int(z // CELL)) not in cells for x, z in records[:, [0, 2]]])
    kept &= np.hypot(*(records[:, None, [0, 2]] - stands[None]).transpose(2, 0, 1)).min(1) > 3
    records[kept].tofile(file)
    print("Houses.bin", len(records), "to", kept.sum())


def build_villages(found, ground, lake):
    for old in [*MODELS.glob("House[0-9]*.model"), *MODELS.glob("Hamlet*.model")]:
        old.unlink()
    known = {number for number, _, _ in landmarks.LANDMARKS}
    water = from_water(ground)
    jobs, unbuilt = [], []
    for building in found:
        x, _, z = building.centre
        if building.number in known | WATERFRONT | set(boathouses.NUMBERS) or building.kind in SKIPPED or max(abs(x) - 7900, abs(z) - 5900) > 0 or across(x, z) or not (building.foot.area and building.roofs):
            continue
        away = water(building.centre)
        if away < 30 and afloat(building, ground):
            unbuilt.append((building.number, round(x), round(z)))
        elif away < SEEN:
            jobs.append((building, lake.building(building, ground)))
    print("left out, over the water:", unbuilt)
    with Pool(initializer=start) as pool:
        built = pool.starmap(ordinary, jobs, chunksize=4)
    cells = defaultdict(list)
    for item in built:
        cells[tuple((item[0].centre[[0, 2]] // CELL).astype(int))].append(item)
    places = []
    for k, ((i, j), houses) in enumerate(sorted(cells.items())):
        middle = np.array([(i + 0.5) * CELL, 0, (j + 0.5) * CELL])
        whole, rest, specks = Mesh(), Mesh(), Mesh()
        for building, mesh, own, speck in houses:
            specks.join(speck, building.centre - middle)
            for target in (whole,) if own else (whole, rest):
                target.join(mesh, building.centre - middle)
        members = [row for _, _, row, _ in houses if row]
        if members and rest.blocks:
            save(rest, f"Hamlet{k}RestFar")
            members.append(place(f"Hamlet{k}Rest", middle, farOnly=True))
        if members:
            save(whole, f"Hamlet{k}Far")
            places.append(place(f"Hamlet{k}", middle, members=members))
        else:
            save(whole, f"Hamlet{k}")
            save(specks, f"Hamlet{k}Far")
            places.append(place(f"Hamlet{k}", middle))
    publish("Villages", places)
    thin_far_shore(set(cells), np.array([found[k].centre[[0, 2]] for k in known]))


def main():
    wanted = sys.argv[1:] or ["landmarks", "boathouses", "works", "villages"]
    MODELS.mkdir(parents=True, exist_ok=True)
    found, ground = surveyed.load(), surveyed.Ground()
    water = Water(ground)
    if "landmarks" in wanted:
        build_landmarks(found, ground, water)
    if "boathouses" in wanted:
        build_boathouses(found, ground, water)
    if "works" in wanted:
        build_works(ground, water)
    if "villages" in wanted:
        build_villages(found, ground, water)


if __name__ == "__main__":
    main()
