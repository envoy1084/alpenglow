"""Put people on decks, benches, quays and in the water. Heights of decks come from the models themselves.

python Art/People/place.py    reads Assets/Structures and Assets/Models, writes Art/People/crowd.json and Assets/People/crowd.json
"""

import json
import struct
import sys
from pathlib import Path

import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Art/Structures"))
import terrace  # noqa: E402
import village_places  # noqa: E402

WALKS = ("JettyIseltwald", "JettyRental", "JettyPontoon", "LandingIseltwald", "LandingGiessbach", "QuayWall", "HotelTerrace")
# When people of each kind come and when they go, in hours. Each picks a moment in both spans.
HOURS = {"terrace": ((8.0, 12.5), (20.5, 23.6)), "landing": ((5.6, 10.0), (18.5, 23.5)), "bench": ((7.5, 11.0), (19.0, 22.8)),
         "shore": ((6.0, 10.5), (18.5, 22.5)), "bathing": ((8.5, 10.5), (18.5, 20.5)), "angler": ((4.5, 4.6), (21.4, 21.5)),
         "steamer": ((6.0, 9.5), (20.0, 23.9)), "crew": ((0, 0), (24, 24))}
ADULTS = ["tourist", "walker", "dress", "elder", "stout"]


def triangles(name):
    data = (ROOT / f"Assets/Models/{name}.model").read_bytes()
    length = struct.unpack("<I", data[4:8])[0]
    head = json.loads(data[8 : 8 + length])
    body = 8 + length
    count, faces = head["vertices"], head["indices"]
    place = np.frombuffer(data, np.dtype([("p", "<f4", 3), ("rest", "V12")]), count, body)["p"]
    return place, np.frombuffer(data, "<u4", faces, body + count * 24).reshape(-1, 3)


def structures(name):
    return json.loads((ROOT / f"Assets/Structures/{name}.json").read_text())


def turned(place, position, heading):
    a = np.radians(-heading)
    c, s = np.cos(a), np.sin(a)
    return np.stack([place[:, 0] * c + place[:, 2] * s, place[:, 1], place[:, 2] * c - place[:, 0] * s], 1) + position


class Decks:
    def __init__(self):
        self.scene = EmbreeScene()
        for item in structures("waterfront") + structures("Dressing"):
            if item["model"] in WALKS:
                place, faces = triangles(item["model"])
                TriangleMesh(self.scene, turned(place, item["position"], item["heading"])[faces].astype(np.float32))

    def height(self, x, z, above=6):
        hit = self.scene.run(np.array([[x, above, z]], np.float32), np.array([[0, -1, 0]], np.float32), query="DISTANCE")[0]
        return None if hit > 10 else round(float(above - hit), 3)

    def chairs(self, x, z):
        """Seats around the terrace table at x, z: place, height and the heading that faces the table."""
        turn = np.radians(np.arange(0, 360, 3))
        seat = terrace.DECK + 0.455
        found = [abs((self.height(x + 0.78 * np.sin(a), z - 0.78 * np.cos(a), seat + 0.2) or 0) - seat) < 0.01 for a in turn]
        edges = [k for k in range(len(turn)) if found[k] and not found[k - 1]]
        for k in edges:
            wide = next(n for n in range(1, len(turn)) if not found[(k + n) % len(turn)])
            a = turn[k] + np.radians(3) * (wide - 1) / 2
            yield x + 0.80 * np.sin(a), z - 0.80 * np.cos(a), seat, np.degrees(a) + 180


def lamps():
    """Lamps ashore that people stand under: the landing stage, the streets and the hotel's lit front over its terrace."""
    stage = next(i for i in structures("waterfront") if i["model"] == "LandingIseltwald")
    out = [*turned(np.array([[-5.4, 6.1, 4.0], [9.6, 6.1, 3.9]]), stage["position"], stage["heading"])]
    out += [np.array([x, 6.0, z]) for x, z, _ in village_places.LAMPS]
    return out + [np.array([x, 7.0, 546.0]) for x in (-920, -908, -896)]


def lamp_near(x, y, z, on, ashore=lamps()):
    """The lamp that lights a person after dark, on whatever carries them. Aboard it is the saloon behind them."""
    if on == "steamer":
        return [round(float(x) * 0.4, 2), round(y + 2.0, 2), round(float(z), 2)]
    if on not in ("ground", "deck", "seat"):
        return None
    near = min(ashore, key=lambda p: np.hypot(p[0] - x, p[2] - z))
    return [round(float(v), 2) for v in near] if np.hypot(near[0] - x, near[2] - z) < 22 else None


def main():
    decks, rng, day, crowd = Decks(), np.random.default_rng(5), np.random.default_rng(8), []

    def add(who, pose, x, z, heading, y=None, on="ground", shy=None, hours="shore"):
        comes, goes = (round(float(day.uniform(*span)), 2) for span in HOURS[hours])
        crowd.append(dict(who=who, pose=pose, at=[round(float(x), 2), y, round(float(z), 2)], heading=round(float(heading) % 360, 1), on=on,
                          shy=round(float(rng.uniform(0.1, 1) if shy is None else shy), 2),
                          hours=[comes, goes], lamp=lamp_near(x, y, z, on)))

    # Along the walks: a point on the plank, moved until there is deck under both feet.
    waterfront = structures("waterfront")
    for name, count in (("JettyIseltwald", 3), ("JettyRental", 3), ("JettyPontoon", 2), ("LandingIseltwald", 6), ("LandingGiessbach", 5)):
        item = next(i for i in waterfront if i["model"] == name)
        place, _ = triangles(name)
        low, high = place.min(0), place.max(0)
        found = []
        for _ in range(4000):
            local = np.array([[rng.uniform(low[0], high[0]), 0, rng.uniform(low[2], high[2])]])
            x, _, z = turned(local, item["position"], item["heading"])[0]
            near = [decks.height(x + a * 0.35, z + b * 0.35) for a, b in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1))]
            if None in near or np.ptp(near) > 0.05 or not 0.3 < near[0] < 2.2:
                continue
            if any(np.hypot(x - a, z - b) < 0.8 for a, b in found):
                continue
            found.append((x, z))
            who = rng.choice([*ADULTS, "boy", "girl"])
            add(who, "stand", x, z, rng.uniform(0, 360), near[0], "deck", hours="landing")
            if len(found) == count:
                break
        print(name, len(found), [c["at"][1] for c in crowd[-len(found):]])
    for item in waterfront:
        if item["model"] == "Bench":
            for side in (-0.42, 0.38):
                if rng.random() < 0.75:
                    x, y, z = turned(np.array([[side, 0, 0.0]]), item["position"], item["heading"])[0]
                    add(rng.choice(ADULTS), "sit", x, z, item["heading"], round(item["position"][1] + 0.45, 3), "seat", hours="bench")
        if item["model"] == "QuayWall" and rng.random() < 0.6:
            x, _, z = turned(np.array([[rng.uniform(-2, 2), 0, 1.6]]), item["position"], item["heading"])[0]
            add(rng.choice([*ADULTS, "boy", "girl"]), "stand", x, z, item["heading"] + rng.uniform(-50, 50))
    for x, z in terrace.TABLES:
        chairs = list(decks.chairs(x, z))
        for x, z, y, heading in rng.permutation(chairs)[: rng.choice([0, 1, 2, 2, 3, 4])]:
            add(rng.choice(ADULTS), "sit", x, z, heading, round(y, 3), "seat", hours="terrace")
    # Swimmers off the bathing place and people on the raft.
    for x, z, h in ((-262, 398, 80), (-251, 411, 30), (-236, 396, 200), (-287, 421, 300), (-880, 560, 120)):
        add(rng.choice(["swimmer", "bather"]), "swim", x, z, h, -0.02, "water", 0.5, "bathing")
    add("bather", "sit", 0.9, -1.62, 0, 0.50, "BathingRaft", 0.5, "bathing")
    add("swimmer", "stand", -0.7, 0.5, 60, 0.48, "BathingRaft", 0.6, "bathing")
    add("bather", "stand", 0.2, 1.0, 330, 0.48, "BathingRaft", 0.8, "bathing")
    # An angler in the boat on the outer buoy.
    add("angler", "angle", 0, 0.35, 0, 0.30, "RowLake", 0.2, "angler")

    # Aboard the steamer: her axes, X to starboard, -Z to the stem.
    def deck(z):
        return float(np.interp(z, [-28, -22, -14, 0, 14, 28], [3.05, 2.35, 1.85, 1.62, 1.72, 2.15])) + 0.03

    def edge(z):
        return float(np.interp(z, [-27.9, -26, -22, -17, -11, -7, -4, 6], [0.06, 0.85, 2.25, 3.45, 4.35, 5.6, 6.35, 6.4]))

    for z in np.arange(-21.5, -11, 0.95):
        for side in (-1, 1):
            if rng.random() < 0.55:
                add(rng.choice([*ADULTS, "boy", "girl"]), "rail", side * (edge(z) - 0.62), z, side * 90 + rng.uniform(-15, 15), round(deck(z), 3), "steamer", hours="steamer")
    upper = 4.77
    for z in np.arange(17.6, 22.4, 1.5):
        for x in (-1.6, -1.0, 0.9, 1.5):
            if rng.random() < 0.6:
                add(rng.choice(ADULTS), "sit", x, z - 0.2, 0, upper + 0.05 + 0.43, "steamer", hours="steamer")
    for z in np.arange(-13.5, -7.0, 1.5):
        for x in (-1.9, -1.2, 1.1, 1.8):
            if rng.random() < 0.6:
                add(rng.choice(ADULTS), "sit", x, z - 0.2, 0, upper + 0.05 + 0.43, "steamer", hours="steamer")
    add("captain", "stand", 2.6, -2.2, 20, upper, "steamer", 0, "crew")
    add("captain", "stand", -3.4, 3.4, 250, upper, "steamer", 0, "crew")
    text = "[\n" + ",\n".join("  " + json.dumps(c) for c in crowd) + "\n]\n"
    for out in (ROOT / "Art/People/crowd.json", ROOT / "Assets/People/crowd.json"):
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(text)
    print("PEOPLE", len(crowd))


if __name__ == "__main__":
    main()
