"""Write where the waterfront stands (waterfront.json) and what floats at its moorings (afloat.json).

python Art/Waterfront/place.py

Plan positions are read off SWISSIMAGE 10 cm (© swisstopo) in the world frame: X east, Z south, metres from
LV95 2641000 / 1174100. Heights come from the baked survey, so run this after Art/Lake/bake.py.
"""

import json
import struct
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent


class Survey:
    def __init__(self):
        self.grids = [self.read(name) for name in ("Shore", "Basin")]

    @staticmethod
    def read(name):
        data = (ROOT / f"Assets/Lake/{name}.height").read_bytes()
        size, spacing, low, span = struct.unpack("<I3f", data[4:20])
        return np.frombuffer(data, "<u2", offset=20).reshape(size, size), size, spacing, low, span

    def height(self, x, z):
        fine, size, spacing = self.grids[0][:3]
        inside = max(abs(x), abs(z)) < size * spacing / 2 - 2 * spacing
        grid, size, spacing, low, span = self.grids[0 if inside else 1]
        u, v = x / spacing + size / 2 - 0.5, z / spacing + size / 2 - 0.5
        i, j = int(u), int(v)
        s, t = u - i, v - j
        square = grid[j : j + 2, i : i + 2].astype(float)
        return low + np.array([1 - t, t]) @ square @ np.array([1 - s, s]) / 65535 * span


def heading(x, z):
    """Degrees clockwise from north of a direction."""
    return float(np.degrees(np.arctan2(x, -z)) % 360)


ground = Survey().height

# Model, X, Z, heading of its front, height (None: on the ground), wet line.
STANDING = [
    ("JettyIseltwald", -931.1, 610.6, 270, 0, None),
    ("JettyRental", -731.2, 498.2, 92, 0, None),
    ("JettyPontoon", -528.4, 590.6, 314, 0, None),
    # Private jetties off the gardens of the bay and of the lakeside road.
    ("JettyGarden", -746.5, 536.0, 80, 0, None), ("JettyGarden", -748.0, 552.5, 78, 0, None), ("JettyGarden", -697.0, 622.0, 20, 0, None),
    ("JettyGarden", -664.0, 634.0, 12, 0, None), ("JettyGarden", -591.0, 641.0, 340, 0, None), ("JettyGarden", -462.5, 491.5, 285, 0, None),
    ("JettyGarden", -933.5, 657.0, 290, 0, None), ("JettyGarden", -387.0, 471.0, 2, 0, None),
    ("LandingIseltwald", -941.3, 563.7, 303.4, 0, None),
    # Closes the bank between the landing and the promenade wall.
    ("QuayWall", -940.35, 576.8, 191.4, 0, None),
    ("LandingGiessbach", 3389.0, -2028.5, 320.2, 0, None),
    ("LandingGiessbachWall", 3364.0, -2006.9, 318.9, 0, None),
    ("BoathouseVillage", -878.0, 531.0, 300.7, 0, None),
    ("BoathouseSlip", -730.6, 513.2, 95, 0, None),
    ("BoathouseBank", -199.0, 417.0, 270, 0, None),
    ("StormLight", -927.5, 553.8, 300, None, None),
    ("Signpost", -925.6, 598.5, 0, None, None),
    ("Flagpole", -922.4, 591.5, 0, None, None),
    ("FirePit", -217.5, 429.0, 20, None, None),
    ("Swing", -412.2, 457.0, 350, None, None),
    ("CanoeRack", -205.5, 430.2, 96, None, None),
    ("BathingNotice", -230.0, 429.5, 180, None, None),
    ("PicnicTable", -224.0, 433.5, 70, None, None),
    ("PicnicTable", -347.0, 468.2, 5, None, None),
    ("NoPassage", -178.0, 389.0, 20, 0, None),
    # Benches along the promenade and in the park.
    ("Bench", -927.4, 581.5, 268, None, None), ("Bench", -926.6, 586.2, 268, None, None),
    ("Bench", -339.5, 466.7, 4, None, None), ("Bench", -325.6, 465.9, 3, None, None),
    ("Bench", -303.0, 465.0, 2, None, None), ("Bench", -453.5, 487.8, 318, None, None),
    ("Bench", -449.0, 484.4, 318, None, None),
    # Rowing boats drawn up on the slip at Iseltwald, bows to the lake.
    ("RowLakeCovered", -859.2, 523.5, 296, "keel", None), ("RowClassic", -861.3, 526.8, 299, "keel", None),
    ("RowLake", -863.3, 530.0, 297, "keel", None), ("RowLakeCovered", -864.9, 532.6, 301, "keel", None),
]
# Shore walls as lines to follow, with the land on the right, and which modules are steps.
WALLS = [
    ([(-931.6, 615.0), (-932.2, 598.0), (-934.0, 577.8)], {1}),
    ([(-442.0, 479.6), (-460.5, 492.5), (-475.5, 506.0), (-492.0, 533.0), (-507.0, 555.5), (-516.0, 569.0),
      (-524.5, 583.5)], {4, 12}),
    # The garden walls around the bay, each with its steps.
    ([(-741.0, 526.0), (-749.0, 541.0), (-749.5, 560.0), (-744.0, 577.0), (-755.0, 588.0)], {3}),
    ([(-733.0, 598.5), (-717.0, 608.0), (-701.0, 619.5)], {2}),
    ([(-690.0, 625.5), (-672.0, 632.0), (-652.0, 637.0), (-630.0, 640.0), (-606.0, 643.0), (-588.0, 641.0), (-572.0, 628.0),
      (-556.0, 613.5), (-543.0, 602.0)], {3, 10, 16}),
]


def walls(line, stairs):
    line = np.array(line, float)
    lengths = np.linalg.norm(np.diff(line, axis=0), axis=1)
    along = np.r_[0, np.cumsum(lengths)]
    count = int(round(along[-1] / 7.9))
    marks = np.linspace(0, along[-1], count + 1)
    points = np.stack([np.interp(marks, along, line[:, k]) for k in (0, 1)], 1)
    way = np.gradient(points, axis=0)
    water = np.stack([way[:, 1], -way[:, 0]], 1) / np.linalg.norm(way, axis=1, keepdims=True)
    if ground(*(points[1] + water[1] * 4)) > ground(*(points[1] - water[1] * 4)):
        water = -water
    reach = np.arange(-4, 4, 0.1)
    # Every metre or so, since a boulder in the bank can lie between two corners.
    fine = np.linspace(0, count, 8 * count + 1)
    spots, faces = (np.stack([np.interp(fine, np.arange(count + 1), v[:, k]) for k in (0, 1)], 1) for v in (points, water))
    dry = [next((s for s in reach if ground(*(p + w * s)) < 0.1), 0.0) for p, w in zip(spots, faces)]
    # Neighbours share their corners, set out as far as the shore bulges between them.
    shore = [max(dry[max(0, 8 * i - 8) : 8 * i + 9]) for i in range(count + 1)]
    points = points + water * (np.array(shore) + 0.4)[:, None]
    out = []
    end = None
    for i, (a, b) in enumerate(zip(points, points[1:])):
        front = water[i] + water[i + 1]
        front = front - (b - a) * (front @ (b - a)) / ((b - a) @ (b - a))
        front /= np.linalg.norm(front)
        # The survey follows the bends of the bank. Some spans leave daylight between eight-metre sections.
        along = (b - a) / np.linalg.norm(b - a)
        start = (a + b) / 2 - 4 * along
        if end is not None and (start - end) @ along > 0:
            out.append(("QuayPier", *((start + end) / 2), heading(*water[i]), 0, None))
        end = start + 8 * along
        # A stair head stands out into the lake.
        place = (a + b) / 2 + front * (3.0 if i in stairs else 0)
        out.append(("QuaySteps" if i in stairs else "QuayWall", *place, heading(*front), 0, None))
        if i in stairs:
            out.append(("QuayWall", *((a + b) / 2), heading(*front), 0, None))
    return out


def standing():
    rows = []
    for model, x, z, turn, level, wet in STANDING + [w for line in WALLS for w in walls(*line)]:
        row = dict(model=model, position=[round(float(x), 2), 0, round(float(z), 2)], heading=round(turn, 1))
        if level is None:
            row["position"][1] = round(float(ground(x, z)) - 0.02, 2)
        elif level == "keel":
            ahead = np.array([np.sin(np.radians(turn)), -np.cos(np.radians(turn))]) * 1.6
            bow, stern = ground(x + ahead[0], z + ahead[1]), ground(x - ahead[0], z - ahead[1])
            row["position"][1] = round(float(bow + stern) / 2 + 0.17, 2)
            row["pitch"] = round(float(np.degrees(np.arctan2(bow - stern, 3.2))), 1)
        if wet is not None:
            row["wetLine"] = wet
        rows.append(row)
    return rows


# Model, X, Z, heading, and either a buoy ahead of the bow or lines to the shore as (local point, world point).
AFLOAT = [
    dict(model="BathingRaft", at=[-245.3, 403.7], heading=70, chain=True),
    dict(model="RowLake", at=[-711.0, 521.0], heading=8, buoy=True),
    dict(model="RowLakeCovered", at=[-700.0, 523.5], heading=338, buoy=True),
    dict(model="RowClassic", at=[-737.0, 520.9], heading=40, buoy=True),
    dict(model="MotorBoat", at=[-692.0, 494.7], heading=328, buoy=True),
    dict(model="MotorBoat", at=[-685.0, 507.0], heading=60, buoy=True),
    dict(model="MotorBoat", at=[-714.0, 535.5], heading=292, buoy=True),
    dict(model="SailingDinghy", at=[-587.0, 614.0], heading=295, buoy=True),
    dict(model="SailingDinghy", at=[-668.0, 528.0], heading=300, buoy=True),
    dict(model="FishingBoat", at=[-437.0, 465.5], heading=40, buoy=True),
    # At the hire jetty: bows in, stern lines out to the posts.
    *[dict(model=("RowLake", "RowClassic")[i % 3 == 1], at=[-729.2 + 2.1 * i, 503.0 + 0.07 * i], heading=2, pier=[0.0, -1.0])
      for i in range(1, 7)],
    dict(model="MotorBoat", at=[-716.5, 493.6], heading=92, alongside=True),
    # On the pontoon's fingers.
    dict(model="MotorBoat", at=[-541.2, 571.9], heading=44, alongside=True),
    dict(model="RowLakeCovered", at=[-531.0, 583.0], heading=44, alongside=True),
    dict(model="SailingDinghy", at=[-539.2, 582.2], heading=224, alongside=True),
    dict(model="BuoyYellow", at=[-262.0, 392.0], heading=0, chain=True),
    dict(model="BuoyYellow", at=[-228.0, 386.0], heading=40, chain=True),
    dict(model="BuoyYellow", at=[-196.0, 380.0], heading=80, chain=True),
    dict(model="BuoyYellow", at=[-300.0, 402.0], heading=120, chain=True),
    dict(model="BuoyMooring", at=[-701.0, 544.0], heading=0, chain=True),
    dict(model="BuoyMooring", at=[-654.0, 506.0], heading=0, chain=True),
]


if __name__ == "__main__":
    lists = {"waterfront": (standing(), "Structures"), "afloat": (AFLOAT, "Moorings")}
    for name, (rows, folder) in lists.items():
        text = "[\n" + ",\n".join("  " + json.dumps(row) for row in rows) + "\n]\n"
        (HERE / f"{name}.json").write_text(text)
        (ROOT / "Assets" / folder).mkdir(parents=True, exist_ok=True)
        (ROOT / "Assets" / folder / f"{name}.json").write_text(text)
        print(name, len(rows))
