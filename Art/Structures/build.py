"""Build every structure on the shore: models into Assets/Models, and lists of where they stand.

Usage: build.py [landmarks] [boathouses] [works] [villages]. Run Art/Structures/surveyed.py and skins.py first.
"""

import json
import shutil
import sys
from collections import defaultdict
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
from house import House, style_of
from massing import Massing, Speck
from mesh import Mesh

ROOT = Path(__file__).resolve().parents[2]
MODELS = ROOT / "Assets/Models"
SKIPPED = {"Gebaeude unsichtbar", "Unterirdisches Gebaeude", "Mauer gross", "Bruecke gedeckt"}
PLAIN = {"Lagertank", "Treibhaus", "Hochkamin", "Sakraler Turm", "Turm"}
# Metres from the water: laid tiles, full joinery, a detailed far model, any model at all.
TILED, JOINED, DETAILED, SEEN = 55, 200, 60, 700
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


def build_landmarks(found, ground):
    places = []
    for number, name, kind in landmarks.LANDMARKS:
        for near in (True, False):
            save(shaded(kind(found[number], ground, kind.dress, near)), name if near else name + "Far")
        places.append(place(name, found[number].centre))
    publish("Landmarks", places)


def build_boathouses(found, ground):
    places = []
    (ROOT / "Assets/Solids").mkdir(exist_ok=True)
    for number in boathouses.NUMBERS:
        name = f"Boathouse{number}"
        for near in (True, False):
            save(shaded(boathouses.Boathouse(found[number], ground, boathouses.Boathouse.dress, near)), name if near else name + "Far")
        (ROOT / f"Assets/Solids/{name}.json").write_text(json.dumps(boathouses.solids(found[number])))
        places.append(place(name, found[number].centre))
    publish("Boathouses", places)
    thin_far_shore(set(), np.array([found[k].centre[[0, 2]] for k in boathouses.NUMBERS]))


def build_works(ground):
    places = []
    for name, make in (("Funicular", works.funicular), ("RoadWall", works.road_wall), ("GiessbachBridge", works.footbridge),
                       ("FunicularCar", works.cars)):
        for k, ((near, at), (far, _)) in enumerate(zip(make(ground, True), make(ground, False))):
            save(near, f"{name}{k + 1}")
            save(far, f"{name}{k + 1}Far")
            places.append(place(f"{name}{k + 1}", at))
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
    """One house at the detail its distance from the water deserves. Returns its far mesh, whether it has models of its own, and a mesh for kilometres away."""
    ground = GROUND
    spots = np.concatenate([r.at(np.array(r.shape.representative_point().coords)) for r in building.roofs]) + building.centre
    style = style_of(building, np.median(ground.colour(spots[:, 0], spots[:, 2]).reshape(-1, 3), 0))
    if building.kind in PLAIN:
        style = replace(style, windows=False, balconies=False, chimneys=0, lower=("Built_Plaster", (1.3, 1.3, 1.3)), lower_floors=9)
    speck = Speck(building, ground, style, False).build()
    home = max(abs(building.centre[0]), abs(building.centre[2])) < 1024
    if not building.walls or building.kind in PLAIN or water > (JOINED if home else DETAILED):
        return building, Massing(building, ground, style, False).build(), False, speck
    if home:
        style.roof.fine = water < TILED
        save(shaded(House(building, ground, style, True)), f"House{building.number}")
    far = shaded(House(building, ground, style, False))
    if home:
        save(far, f"House{building.number}Far")
    return building, far, home, speck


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


def build_villages(found, ground):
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
            jobs.append((building, away))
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
        members = [place(f"House{b.number}", b.centre) for b, _, own, _ in houses if own]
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
    if "landmarks" in wanted:
        build_landmarks(found, ground)
    if "boathouses" in wanted:
        build_boathouses(found, ground)
    if "works" in wanted:
        build_works(ground)
    if "villages" in wanted:
        build_villages(found, ground)


if __name__ == "__main__":
    main()
