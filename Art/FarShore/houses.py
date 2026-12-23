"""Fit one simple house to every real building across the lake, from its surveyed roof.

Run fetch.py first. Keeps the fits in the survey cache for bake.py.
"""

import pickle
import sys
import xml.etree.ElementTree as xml
import zipfile
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Lake"))
import survey

FITS = survey.CACHE / "houses.pickle"
GML, BLDG, GEN = (
    "{http://www.opengis.net/gml}",
    "{http://www.opengis.net/citygml/building/2.0}",
    "{http://www.opengis.net/citygml/generics/2.0}",
)
# The guided route along the south shore, X and Z in the game's frame. Its houses are modelled one by one.
ROUTE = np.array([(-5600, 3100), (-3600, 2300), (-1700, 1500), (-700, 600), (0, 0), (1500, -200), (3300, -500)], float)
LAKE_AXIS = np.array([(-7600, 2700), (6200, -3500)], float)


def distance_to(line, points):
    best = np.full(len(points), np.inf)
    for a, b in zip(line[:-1], line[1:]):
        t = np.clip(((points - a) @ (b - a)) / ((b - a) @ (b - a)), 0, 1)
        best = np.minimum(best, np.hypot(*(points - a - t[:, None] * (b - a)).T))
    return best


def ours(points):
    """North of the middle of the lake, or well away from the route."""
    a, b = LAKE_AXIS
    side = (b[0] - a[0]) * (points[:, 1] - a[1]) - (b[1] - a[1]) * (points[:, 0] - a[0])
    return (side < 0) | (distance_to(ROUTE, points) > 1500)


def rings(node):
    for ring in node.iter(GML + "posList"):
        p = np.array(ring.text.split(), float).reshape(-1, 3)
        yield np.stack([p[:, 0] - survey.EAST, p[:, 2] - survey.LEVEL, survey.NORTH - p[:, 1]], 1)


def face(p):
    """Normal of a ring, as long as its area."""
    p = p - p[0]
    return 0.5 * np.cross(p[:-1], p[1:]).sum(0)


def snuggest(outline):
    """Turn of the smallest box around some points."""
    angles = np.linspace(0, np.pi / 2, 46)[:-1]
    turned = np.exp(-1j * angles)[:, None] * (outline[:, 0] + 1j * outline[:, 1])
    return angles[np.argmin(np.ptp(turned.real, axis=1) * np.ptp(turned.imag, axis=1))]


def fit(building):
    sort = building.find(f"{GEN}stringAttribute[@name='OBJEKTART']/{GEN}value")
    roofs = [p for part in building.iter(BLDG + "RoofSurface") for p in rings(part)]
    grounds = [p for part in building.iter(BLDG + "GroundSurface") for p in rings(part)]
    if not roofs:
        return None
    normals = np.array([face(p) for p in roofs])
    normals *= np.where(normals[:, 1:2] < 0, -1, 1)
    flat = np.hypot(normals[:, 0], normals[:, 2])
    # Upright slivers of eaves and parapets say nothing about the shape.
    keep = normals[:, 1] > 0.2 * np.maximum(flat, 1e-9)
    normals, flat = normals[keep], flat[keep]
    area = normals[:, 1].sum()
    if area < 14:
        return None
    roof = np.concatenate([p for p, k in zip(roofs, keep) if k])
    # Opposite slopes agree once the angle is doubled.
    way = np.arctan2(normals[:, 2], normals[:, 0])
    double = (flat * np.exp(2j * way)).sum()
    pitched = flat.sum() > 0.12 * area
    if pitched and abs(double) > 0.15 * flat.sum():
        fall = np.angle(double) / 2
    else:
        fall = snuggest((np.concatenate(grounds) if grounds else roof)[:, [0, 2]])
    across, along = np.array([np.cos(fall), np.sin(fall)]), np.array([-np.sin(fall), np.cos(fall)])
    box = roof[:, [0, 2]] @ np.stack([across, along], 1)
    low, high = box.min(0), box.max(0)
    # Wings make the box larger than the house. Shrink it to the true roof area.
    size = (high - low) * np.sqrt(np.clip(area / np.prod(high - low), 0.45, 1))
    foot = min(p[:, 1].min() for p in grounds) if grounds else roof[:, 1].min() - 3.0
    eaves, ridge = np.percentile(roof[:, 1], [8, 97]) - foot
    hip = (flat * np.abs(np.sin(way - fall))).sum() / flat.sum() * 1.6 if pitched else 0.0
    return dict(
        centre=(low + high) / 2 @ np.stack([across, along]),
        foot=foot,
        turn=np.arctan2(along[1], along[0]),
        width=size[0],
        length=size[1],
        eaves=max(2.0, eaves),
        ridge=max(2.2, ridge, eaves + 0.2),
        hip=min(1.0, hip),
        sort=sort.text if sort is not None else "",
        outline=grounds or roofs,
    )


def read(sheet):
    found = []
    with zipfile.ZipFile(sheet) as pack, pack.open(pack.namelist()[0]) as source:
        root = None
        for event, node in xml.iterparse(source, events=("start", "end")):
            root = node if root is None else root
            if event == "end" and node.tag == BLDG + "Building":
                house = fit(node)
                if house and np.abs(house["centre"]).max() < 11000 and ours(house["centre"][None])[0]:
                    found.append(house)
                root.clear()
    print(sheet.name, len(found), flush=True)
    return found


if __name__ == "__main__":
    sheets = sorted((survey.CACHE / "buildings").glob("*.citygml.zip"))
    FITS.write_bytes(pickle.dumps([house for sheet in sheets for house in read(sheet)]))
