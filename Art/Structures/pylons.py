"""The 220 kV line Innertkirchen to Wimmis along the south shore: lattice towers at their real places and heights, and the wires between.

python Art/Structures/pylons.py    Places and heights: Swiss Federal Office of Energy, electrical installations over 36 kV.
"""

import json
import urllib.request

import numpy as np

import surveyed
from build import place, publish, save
from mesh import Mesh, unit
from surveyed import UP

AREA = "2636000,1171500,2646500,1178000"
API = ("https://api3.geo.admin.ch/rest/services/api/MapServer/identify?geometryType=esriGeometryEnvelope&layers=all:ch.bfe.elektrische-anlagen_ueber_36"
       f"&imageDisplay=1000,1000,96&tolerance=0&sr=2056&returnGeometry=true&geometryFormat=geojson&limit=50&geometry={AREA}&mapExtent={AREA}")
STEEL, WIRE = (0.42, 0.45, 0.44), (0.3, 0.31, 0.32)
# Cross arms: height below the tip, half length.
ARMS = [(6.5, 5.2), (12.5, 7.4), (18.5, 5.8)]


def fetch(ground):
    """World place of each tower's foot and its height, from west to east."""
    file = surveyed.CACHE / "pylons.json"
    if not file.exists():
        with urllib.request.urlopen(API, timeout=60) as reply:
            file.write_bytes(reply.read())
    towers = []
    for row in json.loads(file.read_text())["results"]:
        if row["properties"].get("masttyp"):
            east, north = row["geometry"]["coordinates"][0]
            x, z = east - surveyed.ORIGIN[0], surveyed.ORIGIN[2] - north
            towers.append((np.array([x, float(ground.height(x, z)), z]), row["properties"]["hoehe"]))
    return sorted(towers, key=lambda t: t[0][0])


def strut(mesh, a, b, thick):
    way = unit(b - a)
    side = unit(np.cross(way, UP if abs(way[1]) < 0.9 else [1, 0, 0]))
    mesh.box("Built_Metal", a, np.stack([way, np.cross(side, way), side]), (0, -thick / 2, -thick / 2), (np.linalg.norm(b - a), thick / 2, thick / 2), "-u+u", tint=STEEL)


def tower(mesh, high, along, near):
    """Four legs that draw together, braced crosswise, with three pairs of arms."""
    out = np.cross(along, UP)
    half = lambda y: np.interp(y, [0, high - 22, high - 2, high], [high * 0.075, 1.1, 0.7, 0.1])  # noqa: E731
    levels, y = [0.0], 0.0
    while y < high - 2:
        y = min(high - 2, y + max(2.2, half(y) * (2.1 if near else 3.6)))
        levels.append(y)
    corner = lambda y, k: UP * y + half(y) * (along * (1, 1, -1, -1)[k] + out * (1, -1, -1, 1)[k])  # noqa: E731
    for low, top in zip(levels, levels[1:]):
        for k in range(4):
            n = (k + 1) % 4
            strut(mesh, corner(low, k) - UP * (3 if low == 0 else 0), corner(top, k), 0.2)
            strut(mesh, corner(low, k), corner(top, n), 0.1)
            strut(mesh, corner(low, n), corner(top, k), 0.1)
            if near:
                strut(mesh, corner(top, k), corner(top, n), 0.09)
    for k in range(4):
        strut(mesh, corner(levels[-1], k), UP * high, 0.15)
    for below, long in ARMS:
        y = high - below
        for s in (-1, 1):
            tip = UP * y + out * s * long
            for k in (0, 3) if s > 0 else (1, 2):
                strut(mesh, corner(y, k), tip, 0.13)
                strut(mesh, corner(y + 1.7, k), tip, 0.1)
            mesh.tube("Built_Gloss", [tip, tip - UP * 2.3], 0.13, 6, tint=(0.2, 0.09, 0.05))


def hangers(high, along):
    out = np.cross(along, UP)
    return [UP * (high - below - 2.3) + out * s * long for below, long in ARMS for s in (-1, 1)] + [UP * high]


def span(mesh, a, b, near):
    """One wire, hanging between two towers."""
    t = np.linspace(0, 1, 19 if near else 10)[:, None]
    size = np.linalg.norm(b - a)
    path = a + (b - a) * t - UP * (size**2 / 9000) * 4 * t * (1 - t)
    mesh.tube("Built_Metal", path, 0.035, 3, caps=False, tint=WIRE)


def main():
    towers = fetch(surveyed.Ground())
    spots = np.array([t[0] for t in towers])
    ways = unit(np.gradient(spots, axis=0) * [1, 0, 1])
    places = []
    for k, ((at, high), way) in enumerate(zip(towers, ways)):
        for near in (True, False):
            mesh = Mesh(k)
            tower(mesh, high, way, near)
            if k + 1 < len(towers):
                for a, b in zip(hangers(high, way), hangers(towers[k + 1][1], ways[k + 1])):
                    span(mesh, a, b + spots[k + 1] - at, near)
            save(mesh, f"Pylon{k}" + ("" if near else "Far"))
        places.append(place(f"Pylon{k}", at))
    publish("Pylons", places)


if __name__ == "__main__":
    main()
