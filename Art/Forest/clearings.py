"""Where nothing may grow: stream beds, everything that is built, and views that stand open to the lake."""

import json
import struct

import numpy as np
from scipy.spatial import cKDTree

from grow import KINDS, OUT

ASSETS = OUT.parent
# Metres kept free around walls, decks and tracks.
MARGIN = 1.5
# Metres beside the funicular that photographs show open.
STRIP = 3.5
# Views from the lake that photographs show open: where they are seen from, and what must show.
CASTLE = {"from": [(-640, 330), (-690, 300), (-620, 250), (-720, 200)], "model": "Seeburg", "low": 0.15}


def radii(plants, wide):
    """Crown radius in metres. `wide` gives it over height by kind."""
    share = np.array([next((v for name, v in wide.items() if kind.startswith(name)), 0.4) for kind in KINDS])
    return plants["height"] * share[plants["kind"]]


def streams(plants):
    keep = np.ones(len(plants), bool)
    for stream in json.loads((ASSETS / "Lake/Streams.json").read_text()):
        line = np.array(stream["line"])[:, [0, 2]]
        keep &= cKDTree(line).query(plants["place"][:, [0, 2]], distance_upper_bound=20)[0] > stream["width"] / 2 + 2
    return plants[keep]


def model(name):
    """Corners of the triangles of a model, n x 3 x 3. The distant version of a hamlet holds all its houses."""
    far = ASSETS / f"Models/{name}Far.model"
    data = (far if far.exists() else ASSETS / f"Models/{name}.model").read_bytes()
    start = 8 + struct.unpack("<I", data[4:8])[0]
    head = json.loads(data[8:start])
    middle = start + head["vertices"] * 24
    points = np.frombuffer(data, np.uint8, head["vertices"] * 24, start).reshape(-1, 24)[:, :12].copy().view("<f4")
    faces = np.frombuffer(data, "<u4", head["indices"], middle)
    shift = np.zeros((head["indices"], 3), np.float32)
    for part in head["parts"]:
        shift[part["start"] : part["start"] + part["count"]] = part["origin"]
    return (points[faces] + shift).reshape(-1, 3, 3)


def placed(place):
    corners, a = model(place["model"]).astype(float), np.radians(place["heading"])
    x, z = corners[..., 0] * np.cos(a) - corners[..., 2] * np.sin(a), corners[..., 0] * np.sin(a) + corners[..., 2] * np.cos(a)
    return np.stack([x, corners[..., 1], z], -1) + place["position"]


def filled(corners, gap=0.5):
    """Points over the triangles, no farther apart than `gap`."""
    points = [corners.reshape(-1, 3)]
    sides = np.linalg.norm((corners - np.roll(corners, 1, 1))[..., [0, 2]], axis=2).max(1)
    steps = np.ceil(sides / gap).astype(int)
    for n in np.unique(steps[steps > 1]):
        i, j = np.meshgrid(np.arange(n + 1), np.arange(n + 1))
        inside = i + j <= n
        u, v = i[inside] / n, j[inside] / n
        weights = np.stack([1 - u - v, u, v], 1)
        points.append(np.einsum("kc,ncd->nkd", weights, corners[steps == n]).reshape(-1, 3))
    return np.concatenate(points)


def built(reach, named=""):
    """Points over all that stands within `reach` of the origin and whose name starts with `named`."""
    parts = []
    for file in sorted((ASSETS / "Structures").glob("*.json")):
        for place in json.loads(file.read_text()):
            if place["model"].startswith(named) and np.hypot(place["position"][0], place["position"][2]) < reach:
                points = filled(placed(place))
                parts.append(points[np.unique(np.floor(points[:, [0, 2]] / 0.4).astype(int), axis=0, return_index=True)[1]])
    return np.concatenate(parts)


def station(plants):
    """Overhanging branches from the ravine reach inside the upper boarding hall."""
    x, _, z = plants["place"].T
    along = np.maximum(0, np.abs(x - 3674) - 7)
    across = z + 1992.5 + (x - 3363) * (46.8 / 305)
    return plants[np.hypot(along, across) > 3.5 + 0.34 * plants["height"]]


def structures(plants, wide, reach):
    points = built(reach)
    gap = cKDTree(points[:, [0, 2]]).query(plants["place"][:, [0, 2]], distance_upper_bound=12)[0]
    # A trunk may stand near a wall, but half its crown may not stand in the roof.
    keep = gap > MARGIN + np.clip(radii(plants, wide) * 0.6 - 0.8, 0, 4)
    line = cKDTree(built(reach, "Funicular")[:, [0, 2]])
    keep &= line.query(plants["place"][:, [0, 2]], distance_upper_bound=12)[0] > STRIP + radii(plants, wide) * 0.6
    print("built over", int((~keep).sum()), flush=True)
    return station(plants[keep])


def shows(foot, eye, goal):
    """Whether the slopes let `goal` be seen. `foot` finds the plants near a place, whose feet tell the ground."""
    tree, height = foot
    t = np.linspace(0.1, 0.92, 40)[:, None]
    line = eye + t * (goal - eye)
    gap, at = tree.query(line[:, [0, 2]], distance_upper_bound=14)
    return not (np.isfinite(gap) & (height[np.minimum(at, len(height) - 1)] > line[:, 1] + 3)).any()


def open_view(plants, wide, eyes, goals):
    """Take out what stands between an eye and a goal that the ground does not hide. Under a line that passes high
    enough, small trees and shrubs stay."""
    foot = cKDTree(plants["place"][:, [0, 2]]), plants["place"][:, 1]
    spot, width = plants["place"], radii(plants, wide)
    allowed = np.full(len(plants), np.inf)
    for eye in np.asarray(eyes, float):
        for goal in np.asarray(goals, float):
            if not shows(foot, eye, goal):
                continue
            way = goal - eye
            flat = way[[0, 2]]
            t = ((spot[:, [0, 2]] - eye[[0, 2]]) @ flat) / (flat @ flat)
            aside = np.linalg.norm(spot[:, [0, 2]] - eye[[0, 2]] - t[:, None] * flat, axis=1)
            across = (t > 0) & (t < 1) & (aside < width * 0.8)
            allowed[across] = np.minimum(allowed[across], (eye[1] + t * way[1] - spot[:, 1])[across])
    keep = (plants["height"] <= allowed) | (allowed > 1.5)
    low = keep & (plants["height"] > allowed)
    plants = plants.copy()
    plants["height"][low] = np.minimum(allowed[low], 9)
    names = list(KINDS)
    plants["kind"][low] = np.where(plants["height"][low] > 4.5, names.index("BeechYoung"), names.index("HazelB"))
    print("in the way", int((~keep).sum()), "made low", int(low.sum()), flush=True)
    return plants[keep]


def giessbach(plants, wide):
    """The falls come down in the open. The view follows them from the landing out onto the lake."""
    line = np.array(json.loads((ASSETS / "Lake/Streams.json").read_text())[0]["line"])
    mouth, back = line[-1], line[-1] - line[len(line) // 3]
    back = back[[0, 2]] / np.linalg.norm(back[[0, 2]])
    eyes = [(3440, 1.2, -2100)] + [(x, 1.2, z) for x, z in (mouth[[0, 2]] + back * out for out in (120, 300))]
    return open_view(plants, wide, eyes, line[line[:, 1] > 2][::6] + [0, 1.0, 0])


def castle(plants, wide):
    place = next(p for p in json.loads((ASSETS / "Structures/Landmarks.json").read_text()) if p["model"] == CASTLE["model"])
    corners = placed(place).reshape(-1, 3)
    low, high = corners.min(0), corners.max(0)
    middle = (low + high) / 2
    goals = [(x, low[1] + (high[1] - low[1]) * h, middle[2])
             for x in np.linspace(low[0], high[0], 7) for h in (CASTLE["low"], 0.5, 1.0)]
    return open_view(plants, wide, [(x, 1.4, z) for x, z in CASTLE["from"]], goals)


def clear(plants, wide, reach):
    return castle(giessbach(structures(streams(plants), wide, reach), wide), wide)
